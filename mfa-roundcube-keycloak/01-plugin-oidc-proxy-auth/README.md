# Solution 1 : plugin Roundcube modifié et délégation d'authentification Cyrus

> **Statut :** fonctionnel en maquette (connexion Keycloak → lecture des messages)
> **Base :** [pulsejet/roundcube-oidc](https://github.com/pulsejet/roundcube-oidc) (MIT), modifié
> **Fichiers :** [`roundcube_oidc/roundcube_oidc.php`](roundcube_oidc/roundcube_oidc.php), [différences avec l'original](patches/roundcube_oidc-cyrus-proxy-auth.diff)

[← Retour au projet](../README.md)

---

## L'idée en deux phrases

Keycloak vérifie l'identité de l'utilisateur (avec son second facteur). Roundcube ouvre ensuite la boîte aux lettres en se présentant à Cyrus avec un **compte technique** qui a le droit d'agir **au nom de** cet utilisateur, comme un assistant à qui l'on a confié une procuration.

## Le point de départ : un mot de passe codé en dur

Le plugin open source `roundcube_oidc` ajoute un bouton « Se connecter avec OIDC » à Roundcube. Après la connexion Keycloak, il ouvre la session IMAP avec un **mot de passe unique écrit dans sa configuration** (`oidc_imap_master_password`), ou avec un mot de passe que Keycloak lui transmettrait.

Dans notre architecture, aucun des deux ne fonctionne : Keycloak ne transmet pas de mot de passe, et Cyrus vérifie chaque mot de passe dans l'annuaire LDAP. Le mot de passe fixe ne correspond à celui d'aucun utilisateur, donc **la connexion IMAP échoue**.

## La solution : la « procuration » SASL de Cyrus

Le mécanisme d'authentification **SASL PLAIN** prévoit trois champs :

| Champ | Rôle | Valeur envoyée |
|---|---|---|
| `authzid` | Pour **qui** j'agis | L'utilisateur connecté via Keycloak |
| `authcid` | **Qui** je suis | Le compte technique `proxyuser` |
| `password` | Ma preuve | Le mot de passe du compte technique |

Cyrus vérifie le mot de passe du compte technique, constate que ce compte est autorisé à agir pour d'autres, puis ouvre **la boîte de l'utilisateur**. Roundcube sait déjà envoyer ce type de demande (options `imap_auth_cid` et `imap_auth_pw`) : il suffisait que le plugin les active.

```mermaid
sequenceDiagram
    actor U as Utilisateur
    participant R as Roundcube + plugin modifié
    participant K as Keycloak
    participant C as Cyrus IMAP
    participant L as LDAP

    U->>R: Clic « Se connecter »
    R->>K: Redirection (flux « code d'autorisation »)
    U->>K: Mot de passe + second facteur
    K-->>R: Code temporaire, échangé contre l'identité
    Note over R: Session marquée « ouverte via OIDC »
    R->>C: AUTHENTICATE PLAIN<br/>pour : alice / en tant que : proxyuser / mot de passe proxy
    C->>L: Mot de passe de proxyuser correct ?
    L-->>C: Oui
    Note over C: proxyuser est autorisé à agir pour les autres
    C-->>R: Boîte d'alice ouverte
```

## Les modifications du plugin, et pourquoi

Les changements sont repérés par le mot `MODIF` dans le code. Le fichier [`patches/`](patches/roundcube_oidc-cyrus-proxy-auth.diff) les montre ligne à ligne.

1. **Deux nouveaux réglages** `oidc_proxy_user` et `oidc_proxy_password`. Laissés vides, le plugin garde son comportement d'origine.
2. **Le plugin est chargé sur toutes les pages** (`$task = '.*'`) et plus seulement sur la page de connexion : Roundcube rouvre une connexion IMAP à chaque action (changer de dossier, lire un message), et chacune doit utiliser la délégation.
3. **Le mot de passe du compte technique remplace le mot de passe codé en dur** au moment de la connexion.

### Un effet de bord découvert en test, et corrigé

Dans une première version, la délégation était activée **pour toutes les requêtes**. Résultat en test : le formulaire de connexion classique de Roundcube acceptait **n'importe quel mot de passe**, puisque Roundcube présentait toujours à Cyrus le compte technique.

Correction : la délégation n'est activée **que pour les sessions ouvertes via Keycloak**. Le plugin pose un marqueur dans la session (`oidc_authenticated`) après une connexion OIDC réussie, et ne l'active qu'en présence de ce marqueur ou pendant le retour de Keycloak. Une connexion par le formulaire classique repasse par la vérification normale du mot de passe dans LDAP.

### Fermer la porte du formulaire classique

Le MFA n'a de sens que si on ne peut pas le contourner. J'ai donc ajouté deux barrières :

- le plugin **vide le formulaire** identifiant / mot de passe : seul le bouton de connexion Keycloak reste visible ;
- côté **Apache**, les requêtes `POST` vers Roundcube ne sont acceptées que depuis une adresse autorisée ([extrait](apache/roundcube-vhost.conf.extrait)).

## Configuration côté serveurs

| Serveur | Fichier | Changement |
|---|---|---|
| Roundcube | [`config.inc.php.example`](roundcube_oidc/config.inc.php.example) | URL du realm Keycloak, client, identifiant = `preferred_username`, compte proxy |
| Keycloak | Client `roundcube` | URL de retour : `https://webmail.example.lan/roundcube/*` |
| Cyrus | [`imapd.conf`](cyrus/imapd.conf.extrait) | Le compte technique est autorisé à agir pour les autres |
| LDAP | [`proxyuser.ldif.example`](ldap/proxyuser.ldif.example) | Création du compte technique (mot de passe haché avec `slappasswd`) |

Les secrets (mot de passe du compte technique, secret du client Keycloak) ne sont **jamais écrits dans le code** : ils sont lus dans l'environnement du serveur web (`getenv`), alimenté par un fichier non versionné ou un coffre-fort.

## Tester

```bash
# Cyrus répond et propose PLAIN
openssl s_client -connect imap.example.lan:143 -starttls imap -crlf -quiet

# Le compte technique est reconnu par saslauthd
testsaslauthd -u proxyuser -p "$PROXY_PASSWORD"

# Délégation : se connecter en tant que proxyuser pour ouvrir la boîte d'alice
/usr/lib/cyrus/bin/imtest -m PLAIN -a proxyuser -u alice imap.example.lan
```

## Limites et suites possibles

- **Le compte technique est sensible :** son mot de passe ouvre toutes les boîtes. Il doit être long, stocké dans un coffre-fort et changé régulièrement.
- **Droits Cyrus :** en maquette, le compte a été ajouté aux administrateurs (`admins`). En production, l'option `proxyservers` suffit et donne moins de droits.
- **Code modifié à maintenir :** chaque mise à jour du plugin d'origine impose de réappliquer le correctif. C'est l'une des raisons pour lesquelles la [solution 2](../02-xoauth2-cyrus/) a été étudiée.
- **Annuaire :** dans la maquette, les comptes Keycloak sont créés dans Keycloak lui-même ; à terme, Keycloak sera fédéré avec l'annuaire LDAP pour n'avoir qu'une seule source d'identités.

## Licence

Le plugin d'origine est distribué sous **licence MIT** (© 2019 Varun Patil) : sa [licence](roundcube_oidc/LICENSE) est conservée dans le dossier du plugin modifié, et les modifications sont signalées dans l'en-tête du fichier.
