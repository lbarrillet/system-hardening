# CAS-Durssisement config apache
## Masquage
Masquer les informations : Version apache et OS
dans /etc/apache2/apache2.conf
```bash
# Disable the server signatures
ServerSignature Off
# Apache directive to provide minimal information
ServerTokens Prod
```
## Redirection pour le vhost 80
```bash
RewriteRule ^ https://exemple.com%{REQUEST_URI} [R=301,L]
```
## Module autoindex
Désactivation du module
## Module auth_basic
Désactivation du module
## Option dans apache2.conf
```bash
<Directory />
        Options FollowSymLinks
        AllowOverride None
        Require all denied
</Directory>
<Directory /usr/share>
        AllowOverride None
        Require all granted
</Directory>
<Directory /var/www/>
        Options Indexes FollowSymLinks
        AllowOverride None
        Require all granted
</Directory>
```
**Options None** = désactive tout (pas d’index, pas de symlinks, pas de CGI, etc.).
**Options FollowSymLinks** = autorise Apache à suivre les liens symboliques qui se trouvent dans ce répertoire.
### Risque de FollowSymlinks
Si un site (ou un utilisateur, ou un process de déploiement) peut créer des fichiers dans /var/www/... et y déposer un symlink pointant vers un fichier sensible (ex: /etc/passwd, un .env, une clé privée…), alors avec FollowSymLinks, Apache peut servir la cible si les permissions OS le permettent.
FollowSymLinks peut rendre plus difficile l’audit de ce qui est réellement exposé sous /var/www (car un chemin web peut mener ailleurs).
## Désactivation de la méthode HTTP Trace
dans /etc/apache2/apache2.conf
```bash
# Disable HTTP TRACE method
TraceEnable off
```
## Voir si c'est utile de bloquer les vieilles requêtes http (version 1)
<https://www.webmasterworld.com/apache/4907971.htm>
## White liste des requêtes http avec un host égal à
dans /etc/apache/sites-avaibles/ma-conf
```bash
RewriteEngine On
        RewriteCond %{HTTP_HOST} !^(www\.exemple\.com)$ [NC]
        RewriteRule ^ - [F,L]
```
## Autoriser uniquement les requêtes POST GET et HEAD
dans /etc/apache/sites-avaibles/ma-conf
```bash
<Location "/cas/login">
        # Limit HTTP methods
        <LimitExcept POST GET HEAD>
        Require all denied
        </LimitExcept>
</Location>
```
## Limiter le clickjacking
<https://geekflare.com/cybersecurity/secure-apache-from-clickjacking-with-x-frame-options/> <https://geekflare.com/cybersecurity/csp-frame-ancestors-configuration/>
dans /etc/apache2/apache2.conf
Activer le module headers
```bash
a2enmod headers
```
```bash
# Restrict browser framing
Header always set X-Frame-Options SAMEORIGIN
Header always set Content-Security-Policy "frame-ancestors 'self';"
```
## Utiliser uniquement https entre le client et serveur
<https://www.scworld.com/resource/how-http-security-headers-can-help-harden-web-applications>
dans /etc/apache2/apache2.conf
```bash
# Enable HTTP Strict Transport Security
Header always set Strict-Transport-Security "max-age=600"
```
valeur en secondes à adapter (max-age=31536000 (entre 6 mois et 1 an))
## Activer la protection des types MIME
<https://www.keycdn.com/support/x-content-type-options>
dans /etc/apache2/apache2.conf
```bash
# Enable X-Content-Type-Options protection
Header always set X-Content-Type-Options "nosniff"
```
## Nombre de champs dans une requête http
dans /etc/apache2/apache2.conf
```bash
# Limit nb of fields in an http request
LimitRequestFields 150
```
**à valider (prod), puis réduire**
## Taille d'un en-tete http
Dans /etc/apache2/apache2.conf
```bash
# Limit the size of fields in an http request
LimitRequestFieldsize 4096
```
**à valider (prod), et observer**
## Taille du corps d'une requête http
dans /etc/apache2/apache2.conf
```bash
LimitRequestBody 262144
```
**à valider (prod), et observer**
## Sécurisation SSL
Désactivation des version TLS obsolètes (déjà le cas sur les version récente apache).
<https://www.ssl.com/fr/guide/d%C3%A9sactiver-tls-1-0-et-1-1-apache-nginx/>
SSL Configuration générator (pour base d'exemple)
<https://ssl-config.mozilla.org>
Dans le contexte global (en dehors des vhosts)
```bash
# intermediate configuration
SSLProtocol             -all +TLSv1.2 +TLSv1.3
SSLOpenSSLConfCmd       Curves X25519:prime256v1:secp384r1
SSLCipherSuite          ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384:DHE-RSA-CHACHA20-POLY1305
SSLHonorCipherOrder     on
SSLSessionTickets       off
```
La directive SSLHonorCipherOrder permet de s'assurer que ce sont les préférences de chiffrement du serveur qui seront suivies, et non celles du client. : **être attentif pour cette option**
## Agrafage OCSP
<https://httpd.apache.org/docs/trunk/fr/ssl/ssl_howto.html>
Dans le contexte global (en dehors des vhosts)
```bash
SSLUseStapling On
SSLStaplingCache "shmcb:ssl_stapling(32768)"
```
## SSL renégociation
**Déjà le cas pour les versions récente apache**
dans /etc/apache2/apache2.conf
```bash
# Disable SSL renegotiation
SSLInsecureRenegotiation off
```
# Doc
Intéressant pour le ddos : <https://httpd.apache.org/docs/2.4/misc/security_tips.html>