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
#    Image ubuntu minimal tidak punya ~/.bashrc, jadi installer nvm
#    akan mengeluh "Profile not found" dan tidak menambahkan baris
#    load nvm ke mana-mana. Buat ~/.bashrc dulu supaya installer bisa
#    menulis ke sana, dan pastikan barisnya ada (supaya `node` /
#    `opencode` tetap ketemu di shell interaktif berikutnya, bukan
#    cuma di shell script ini).
touch "$HOME/.bashrc"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    echo "[first-setup] install nvm..."
    curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.41.0/install.sh | bash
else
    echo "[first-setup] nvm sudah ada di $NVM_DIR, dilewati."
fi
if ! grep -qs 'NVM_DIR' "$HOME/.bashrc"; then
    printf '\nexport NVM_DIR="$HOME/.nvm"\n[ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"  # This loads nvm\n' >> "$HOME/.bashrc"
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
#    allow-scripts juga disimpan di config npm user, supaya opencode
#    tetap bisa update dari dalam aplikasinya (/update) nanti.
#
#    PERHATIAN: jangan pakai `-v` di `npm install` — di npm, `-v`
#    artinya `--version`, BUKAN verbose. `npm install -v ...` cuma
#    print versi npm (misal "11.20.0"), exit 0, dan TIDAK menginstall
#    apa-apa — makanya `opencode` sesudahnya jadi "command not found".
#    Kalau mau verbose, pakai `--loglevel verbose`.
# Temp dir cadangan untuk Bun/opencode (pengaman kalau /tmp noexec).
# Bun/OpenTUI mengekstrak libopentui.so ke temp dir lalu me-load-nya;
# kalau temp dir itu noexec, opencode crash dengan
# "failed to map segment from shared object". /tmp container sekarang
# sudah di-mount dengan exec, tapi tetap arahkan TMPDIR/BUN_TMPDIR ke
# /var/tmp (ada di overlay, exec diizinkan) sebagai pengaman — dan
# simpan di ~/.bashrc supaya shell interaktif berikutnya juga pakai.
mkdir -p /var/tmp
export TMPDIR=/var/tmp BUN_TMPDIR=/var/tmp
if ! grep -qs 'BUN_TMPDIR' "$HOME/.bashrc"; then
    printf '\nexport TMPDIR=/var/tmp BUN_TMPDIR=/var/tmp\n' >> "$HOME/.bashrc"
fi

echo "[first-setup] install opencode..."
npm install --loglevel verbose -g npm@latest @opencode/cli --allow-scripts=@opencode/cli
npm config set allow-scripts=@opencode/cli --location=user
opencode --version

# 4. Folder config opencode
#    Hanya membuat foldernya. Langkah download file AGENTS.md dari
#    link paste yang diminta TIDAK ditambahkan di sini: saat link itu
#    dicek, hasil fetch-nya gagal pemeriksaan keamanan, dan cek
#    header saja tidak mengubah hasil itu — jadi file itu tidak
#    ditulis ke repo / config oleh script ini.
echo "[first-setup] membuat ~/.config/opencode..."
mkdir -p "$HOME/.config/opencode"

echo "[first-setup] selesai. Cek: node -v && npm -v && opencode --version"
