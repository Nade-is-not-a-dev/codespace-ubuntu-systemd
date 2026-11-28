#!/usr/bin/env bash
# Contoh setup sekali-jalan DI DALAM container (bukan otomatis).
# Jalankan manual dari host Codespace setelah container pertama kali jalan:
#   docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
#   docker exec -it ubuntu-dev bash /opt/first-setup.sh
#
# Semua yang di-install di sini mendarat di /root, yang di-bind-mount ke
# /tmp/ubuntu-root di host — jadi bertahan saat container di-recreate.
# Edit file ini sesuai kebutuhanmu. JANGAN taruh API key / password di sini.
set -euo pipefail

# Contoh: nvm + Node LTS
# curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash
# . "$HOME/.nvm/nvm.sh"
# nvm install node
# node -v

# Contoh: opencode (npm 11/12 butuh --allow-scripts untuk postinstall-nya)
# npm install -g npm@latest --allow-scripts=@opencode/cli @opencode/cli
# npm config set allow-scripts=@opencode/cli --location=user

echo "first-setup.sh: edit file ini dulu, lalu jalankan. Tidak ada yang di-install otomatis."
