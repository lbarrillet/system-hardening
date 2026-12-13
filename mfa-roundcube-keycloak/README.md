# Authentification forte (MFA) sur un webmail Roundcube / Cyrus IMAP avec Keycloak

> **Environnement :** Debian, Roundcube (Apache, PHP), Cyrus IMAP (dont Cyrus Murder), Postfix, OpenLDAP, Keycloak
> **Notions :** OpenID Connect (OIDC), OAuth2, jetons JWT, Cyrus SASL (PLAIN, XOAUTH2, OAUTHBEARER), délégation d'authentification

---

## En bref

L'objectif : **ajouter une authentification forte (MFA)** en confiant la connexion à **Keycloak**, dans le but de centraliser la gestion des code TOTP

La difficulté réside dans la couche d'authentification. L'utilisateur doit s'authentifier à roundcube, mais roundcube doit déléguer une autorisation afin de permettre de lire les mails via imaps (cyrus).

J'ai étudié et maquetté **deux façons de résoudre ce problème** :

| | [1. Plugin modifié + délégation Cyrus](01-plugin-oidc-proxy-auth/) | [2. Jetons OAuth2 jusqu'à Cyrus (XOAUTH2)](02-xoauth2-cyrus/) |
|---|---|---|
| **Principe** | Roundcube se connecte à Cyrus avec un **compte technique** autorisé à agir au nom de l'utilisateur | Roundcube transmet à Cyrus le **jeton** délivré par Keycloak, que Cyrus vérifie lui-même |
| **Ce que j'ai fait** | Modification du code PHP d'un plugin open source | Compilation et installation d'un module d'authentification sur les serveurs Cyrus |
| **Côté Cyrus** | Aucune installation, une ligne de configuration | Module à compiler, Debian 12 minimum (mise à jour des serveurs) |
| **Sécurité** | Un secret partagé (mot de passe du compte technique) à protéger | Aucun mot de passe partagé : Cyrus fait confiance à Keycloak, pas à Roundcube |
| **Mise en œuvre** | Rapide, testée de bout en bout en maquette | Plus lourde, mais standard et pérenne |

---

## Le problème en une image

```mermaid
sequenceDiagram
    actor U as Utilisateur
    participant R as Roundcube (webmail)
    participant K as Keycloak
    participant C as Cyrus IMAP

    U->>R: Ouvre le webmail
    R->>K: Redirection vers la page de connexion
    U->>K: Mot de passe + second facteur
    K-->>R: « C’est bien Alice » (jeton OIDC)
    R->>C: Ouvrir la boîte d’Alice ?
    C-->>R: ❌ Mot de passe ?
    Note over R,C: Roundcube ne connaît pas le mot de passe :<br/>il faut une autre façon de prouver l'identité à Cyrus
```

Les deux sous-projets apportent chacun une réponse à la dernière flèche.

---

## L'environnement de maquette

Lab : **architecture minimale sur trois machines virtuelles**, avec une résolution DNS locale :

```mermaid
flowchart LR
    U["Navigateur"] -->|HTTPS| RC

    subgraph L2["Serveur webmail"]
        RC["Roundcube<br/>Apache + PHP + SQLite"]
    end
    subgraph L3["Serveur d'identité"]
        KC["Keycloak<br/>(realm de test)"]
    end
    subgraph L1["Serveur de messagerie"]
        PF["Postfix<br/>(SMTP)"]
        CY["Cyrus IMAP"]
        SA["saslauthd"]
    end
    LDAP[("Annuaire LDAP")]

    RC <-->|"OIDC"| KC
    RC -->|"IMAP"| CY
    RC -->|"SMTP"| PF
    PF -->|"LMTP"| CY
    CY --> SA
    PF --> SA
    SA --> LDAP
```

- **Envoi d'un message :** Roundcube → SMTP → Postfix → LMTP → Cyrus
- **Lecture :** Roundcube → IMAP → Cyrus
- **Vérification des mots de passe :** Cyrus et Postfix → saslauthd → annuaire LDAP

Postfix refuse en plus qu'un utilisateur authentifié envoie un message au nom d'un autre (`reject_authenticated_sender_login_mismatch`).

Possibilité d'ajout d'un **Cyrus Murder** : un frontal qui répartit les boîtes aux lettres sur plusieurs serveurs Cyrus, permettant un scalling horizontal.

---

## Organisation du projet

```
mfa-roundcube-keycloak/
├── README.md                          # Cette page
├── 01-plugin-oidc-proxy-auth/         # Solution 1 : plugin Roundcube modifié + délégation Cyrus
│   ├── README.md
│   ├── roundcube_oidc/                # Plugin modifié (licence MIT d'origine conservée)
│   ├── patches/                       # Différences avec le plugin d'origine
│   ├── cyrus/  ldap/  apache/         # Extraits de configuration
└── 02-xoauth2-cyrus/                  # Solution 2 : jetons OAuth2 vérifiés par Cyrus
    ├── README.md
    ├── scripts/install-sasl-oauth2.sh # Compilation du module SASL OAuth2
    ├── cyrus/  roundcube/             # Extraits de configuration
```

Toutes les valeurs (noms de serveurs, domaines, adresses, comptes, secrets) sont des exemples : `example.lan`, `192.0.2.x`, ou des variables d'environnement.

## Crédits

- [pulsejet/roundcube-oidc](https://github.com/pulsejet/roundcube-oidc) : plugin Roundcube OIDC de Varun Patil, licence MIT. La solution 1 en est une version modifiée.
- [stefb69/cyrus-sasl-oauth2-oidc](https://github.com/stefb69/cyrus-sasl-oauth2-oidc) : module SASL OAuth2/OIDC de Stéphane Benoit, licence MIT, utilisé par la solution 2.
- [Documentation OAuth2 de Roundcube](https://github.com/roundcube/roundcubemail/wiki/Configuration:-OAuth2) et [guide d'administration Keycloak](https://www.keycloak.org/docs/latest/server_admin/).
