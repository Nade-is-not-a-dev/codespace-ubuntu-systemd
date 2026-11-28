#!/usr/bin/env bash
# Setup sekali-jalan DI DALAM container.
#
# Dijalankan OTOMATIS oleh scripts/start-container.sh saat container
# pertama kali dibuat (bukan saat container lama di-start ulang).
# Bisa juga dijalankan manual kapan saja — script ini idempotent:
#   docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
#   docker exec ubuntu-dev bash /opt/first-setup.sh
# Lewati setup otomatis dengan:
#   SKIP_FIRST_SETUP=1 bash scripts/start-container.sh
#
# Semua yang di-install di sini mendarat di /root, yang di-bind-mount ke
# /tmp/ubuntu-root di host — jadi bertahan saat container di-recreate.
# JANGAN taruh API key / password di sini.
set -euo pipefail

export NVM_DIR="$HOME/.nvm"

# 1. nvm (kalau belum ada)
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    echo "[first-setup] install nvm..."
    curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash
else
    echo "[first-setup] nvm sudah ada di $NVM_DIR, dilewati."
fi
# shellcheck disable=SC1091
. "$NVM_DIR/nvm.sh"

# 2. Node.js terbaru via nvm
echo "[first-setup] install Node.js terbaru via nvm..."
nvm install node
nvm alias default node
nvm use default
node -v
npm -v

# 3. opencode CLI (global)
#    npm 11/12 butuh --allow-scripts agar postinstall opencode (yang
#    download binary platform-nya) diizinkan jalan. Tanpa flag itu
#    install "berhasil" tapi binary-nya cuma placeholder.
#    -v = verbose, sesuai perintah yang diminta.
#    allow-scripts juga disimpan di config npm user, supaya opencode
#    tetap bisa update dari dalam aplikasinya (/update) nanti.
echo "[first-setup] install opencode..."
npm install -v -g npm@latest @opencode/cli --allow-scripts=@opencode/cli
npm config set allow-scripts=@opencode/cli --location=user
opencode --version

echo "[first-setup] selesai. Cek: node -v && npm -v && opencode --version"
