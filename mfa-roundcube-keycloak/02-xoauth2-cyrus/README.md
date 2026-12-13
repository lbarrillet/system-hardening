# Solution 2 : jetons OAuth2 vérifiés directement par Cyrus (XOAUTH2 / OAUTHBEARER)

> **Statut :** module installé sur les serveurs Cyrus de préproduction, mécanismes OAuth2 actifs ; raccordement de Roundcube en cours
> **Base :** [stefb69/cyrus-sasl-oauth2-oidc](https://github.com/stefb69/cyrus-sasl-oauth2-oidc) (MIT) + support OAuth2 natif de Roundcube
> **Fichiers :** [`scripts/install-sasl-oauth2.sh`](scripts/install-sasl-oauth2.sh), [`cyrus/imapd.conf.extrait`](cyrus/imapd.conf.extrait), [`roundcube/config.inc.php.extrait`](roundcube/config.inc.php.extrait)

[← Retour au projet](../README.md)

---

## L'idée en deux phrases

Au lieu d'un mot de passe, Roundcube présente à Cyrus le **jeton d'accès** que Keycloak lui a remis après la connexion (avec second facteur). Cyrus vérifie lui-même que ce jeton est **authentique, encore valable et bien destiné à la messagerie**, puis ouvre la boîte : aucun mot de passe ne circule entre Roundcube et Cyrus.

## Pourquoi chercher une deuxième solution

La [solution 1](../01-plugin-oidc-proxy-auth/) fonctionne, mais elle repose sur un **compte technique tout-puissant** et sur un **plugin modifié** qu'il faudra maintenir. Le standard prévu pour ce cas existe : les mécanismes **XOAUTH2** et **OAUTHBEARER**, déjà utilisés par Gmail ou Microsoft 365, où le serveur de messagerie accepte un jeton OAuth2. Roundcube les gère nativement depuis sa version 1.5 ; il manquait la partie **Cyrus**, qui ne sait pas vérifier un jeton Keycloak sans module supplémentaire.

```mermaid
sequenceDiagram
    actor U as Utilisateur
    participant R as Roundcube (OAuth2 natif)
    participant K as Keycloak
    participant C as Cyrus IMAP + module OAuth2

    U->>R: Clic « Se connecter avec Keycloak »
    R->>K: Redirection (flux « code d'autorisation »)
    U->>K: Mot de passe + second facteur
    K-->>R: Jeton d'accès signé (JWT)
    R->>C: AUTHENTICATE XOAUTH2 (utilisateur + jeton)
    C->>K: Clés publiques du realm (une fois, puis cache)
    Note over C: Signature valide ? Jeton expiré ?<br/>Destiné à « cyrus-imap » ?
    C-->>R: Boîte de l'utilisateur ouverte
```

## Ce qu'il y a dans un jeton, et ce que Cyrus vérifie

En analysant les jetons émis par Keycloak (sur [jwt.io](https://www.jwt.io/)), on distingue :

- le **jeton d'identité** : qui est l'utilisateur (nom, identifiant, adresse), destiné à Roundcube ;
- le **jeton d'accès** : à **quels services** il donne accès (champ `aud`), pour quel client et quelle session.

C'est le jeton d'accès que Cyrus contrôle : il doit porter l'audience `cyrus-imap`, être signé par le realm Keycloak et ne pas être expiré. Le nom de la boîte aux lettres est lu dans le champ `preferred_username`.

## Les étapes réalisées

### 1. Mettre les serveurs Cyrus à niveau
Le module s'appuie sur la bibliothèque `liboauth2`, absente des dépôts Debian 11. Les serveurs doivent êtres **mis à jour en Debian 12**.

### 2. Compiler et installer le module SASL OAuth2
Le module n'existe pas en paquet Debian officiel : il est compilé depuis ses sources. Le script [`install-sasl-oauth2.sh`](scripts/install-sasl-oauth2.sh) regroupe les étapes : dépendances, compilation, puis **copie des bibliothèques dans le dossier où Cyrus les cherche**. Par défaut, `make install` les dépose dans `/usr/local/lib/sasl2`, que Cyrus ne lit pas sur Debian : c'est le piège principal de l'installation.

### 3. Configurer Cyrus
Dans [`imapd.conf`](cyrus/imapd.conf.extrait) : adresse de découverte du realm Keycloak, audience attendue, champ contenant le nom d'utilisateur. Les mécanismes à mot de passe restent proposés pour les clients de messagerie classiques et les comptes techniques.

### 4. Vérifier
```bash
# Les bibliothèques sont au bon endroit
ls -la /usr/lib/*/sasl2/lib*oauth*.so
saslpluginviewer | grep -i oauth

# Cyrus annonce les nouveaux mécanismes
/usr/lib/cyrus/bin/imtest -m login -a <compte> localhost
# S: * OK [CAPABILITY IMAP4rev1 ... AUTH=OAUTHBEARER AUTH=XOAUTH2 AUTH=PLAIN AUTH=LOGIN ...]
```

### 5. Raccorder Roundcube
Roundcube utilise son **support OAuth2 intégré**, sans plugin : quelques lignes dans sa configuration ([extrait](roundcube/config.inc.php.extrait)) indiquent les adresses de Keycloak, le client et le champ d'identifiant. Avec `oauth_login_redirect`, l'utilisateur est envoyé directement sur Keycloak et le formulaire de mot de passe n'est plus proposé.

## Comparaison avec la solution 1

| Critère | Solution 1 (délégation) | Solution 2 (jetons) |
|---|---|---|
| Secret partagé entre Roundcube et Cyrus | Oui, mot de passe du compte technique | Non |
| Si Roundcube est compromis | L'attaquant peut ouvrir **toutes** les boîtes | Il n'a que les jetons des sessions en cours, de courte durée |
| Code à maintenir | Plugin modifié | Aucun code spécifique, uniquement de la configuration |
| Travail sur les serveurs Cyrus | Une ligne de configuration | Mise à jour Debian, compilation d'un module |
| Réutilisable par d'autres clients | Non | Oui (Thunderbird, applications mobiles compatibles OAuth2) |

## Limites et points de vigilance

- **Module compilé hors paquet officiel :** il faut le recompiler après certaines mises à jour de Cyrus SASL. Le projet amont propose une construction en paquet `.deb`, plus propre à déployer sur plusieurs serveurs.
- **Dépendance à Keycloak :** si Keycloak est indisponible, plus aucune connexion au webmail n'est possible. Sa haute disponibilité devient un prérequis.
- **Cohérence des identifiants :** le champ choisi dans le jeton (`preferred_username`) doit correspondre exactement au nom des boîtes Cyrus.

## Licence

Le module SASL est un projet tiers sous **licence MIT** (© 2025 Stéphane Benoit), utilisé tel quel : il est téléchargé depuis son dépôt d'origine par le script et n'est pas redistribué ici.
