#!/usr/bin/env bash
# Installation du plugin SASL OAuth2/OIDC sur un serveur Cyrus IMAP (Debian 12 ou 13).
# Plugin : https://github.com/stefb69/cyrus-sasl-oauth2-oidc (MIT, Stéphane Benoit)
# Il ajoute à Cyrus les mécanismes XOAUTH2 et OAUTHBEARER : Cyrus accepte alors
# un jeton d'accès Keycloak à la place d'un mot de passe.
set -euo pipefail

SRC_DIR=/root/cyrus-sasl-oauth2-oidc
SASL_DIR=/usr/lib/x86_64-linux-gnu/sasl2   # dossier où Cyrus SASL cherche ses plugins

# Prérequis : Debian 12 minimum (liboauth2 absent des dépôts Debian 11)
. /etc/os-release
if [ "${VERSION_ID%%.*}" -lt 12 ]; then
    echo "Debian ${VERSION_ID} : mettre à jour en Debian 12 ou 13 avant de continuer" >&2
    exit 1
fi

# 1. Dépendances de compilation
apt-get install -y build-essential autotools-dev autoconf automake libtool \
    libsasl2-dev liboauth2-dev libcjose-dev libjansson-dev \
    libcurl4-openssl-dev libssl-dev

# 2. Sources
[ -d "$SRC_DIR" ] || git clone https://github.com/stefb69/cyrus-sasl-oauth2-oidc "$SRC_DIR"
cd "$SRC_DIR"

# 3. Compilation et installation (par défaut dans /usr/local/lib/sasl2)
./autogen.sh
./configure
make
make install

# 4. Copie des bibliothèques là où Cyrus les charge
cp -a /usr/local/lib/sasl2/liboauth2.so*      "$SASL_DIR"/
cp -a /usr/local/lib/sasl2/libxoauth2.so*     "$SASL_DIR"/
cp -a /usr/local/lib/sasl2/liboauthbearer.so* "$SASL_DIR"/

# 5. Vérification : les mécanismes doivent apparaître
ls -la "$SASL_DIR"/lib*oauth*.so
saslpluginviewer | grep -i oauth || true
