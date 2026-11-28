#!/usr/bin/env bash
# Stop container Ubuntu + systemd secara BERSIH.
#
# Dijalankan MANUAL di terminal Codespace, SEBELUM Codespace di-stop:
#   bash scripts/stop-container.sh
#
# Kenapa perlu script ini? Kalau Codespace di-stop mendadak (dari
# github.com/codespaces, atau timeout idle), Docker daemon ikut mati
# mendadak dan writable layer container bisa corrupt — gejalanya yang
# sudah pernah kejadian 2026-11-28:
#   "RWLayer of container ... is unexpectedly nil" (docker start gagal)
#   "content digest sha256:...: not found" (docker build gagal di export)
# Stop bersih di sini menghindari itu: systemd dimatikan dengan tertib
# (unit-unit di-stop berurutan, filesystem di-sync/unmount), baru
# container berhenti.
#
# Idempotent — aman dijalankan berkali-kali:
#   - kalau container tidak ada        -> tidak ada yang di-stop, exit 0
#   - kalau container sudah stop       -> tidak ada yang di-stop, exit 0
#   - kalau container jalan            -> dimatikan bersih, lalu dicek
#
# Variabel yang bisa diubah (env):
#   CONTAINER_NAME  nama container            (default: ubuntu-dev)
#   STOP_TIMEOUT    detik menunggu setelah systemctl poweroff
#                   sebelum fallback ke docker stop (default: 30)
# Nama container juga bisa dikasih sebagai argumen pertama:
#   bash scripts/stop-container.sh nama-container-lain
set -euo pipefail

CONTAINER_NAME="${1:-${CONTAINER_NAME:-ubuntu-dev}}"
STOP_TIMEOUT="${STOP_TIMEOUT:-30}"

is_running() {
    docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"
}

# --- 1. Container tidak ada / sudah stop? --------------------------------
if ! docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    echo "[stop-container] container '$CONTAINER_NAME' tidak ada, tidak ada yang di-stop."
    exit 0
fi

if ! is_running; then
    echo "[stop-container] container '$CONTAINER_NAME' sudah stop."
    exit 0
fi

# --- 2. Matikan systemd dengan tertib -------------------------------------
# systemctl poweroff di dalam container: systemd (PID 1) me-stop semua
# unit berurutan, sync filesystem, lalu container exit. Ini jauh lebih
# bersih daripada langsung docker kill / docker stop yang memotong.
echo "[stop-container] mematikan systemd di dalam container secara bersih (systemctl poweroff)..."
docker exec "$CONTAINER_NAME" systemctl poweroff >/dev/null 2>&1 || echo "[stop-container] WARNING: systemctl poweroff tidak bisa di-exec, lanjut ke docker stop." >&2

for _ in $(seq 1 "$STOP_TIMEOUT"); do
    if ! is_running; then
        echo "[stop-container] container '$CONTAINER_NAME' sudah berhenti dengan bersih."
        exit 0
    fi
    sleep 1
done

# --- 3. Fallback: docker stop (SIGTERM ke systemd, timeout 60 detik) -----
# docker stop mengirim SIGTERM ke PID 1 (systemd), systemd lalu shutdown
# dengan tertib juga — cuma lebih lambat daripada poweroff langsung.
# Timeout 60 detik: kalau systemd belum selesai dalam waktu itu, Docker
# akan SIGKILL — itu yang kita hindari sebisa mungkin, makanya ini
# cuma fallback, bukan cara utama.
echo "[stop-container] container belum berhenti setelah ${STOP_TIMEOUT}s, mencoba docker stop -t 60..."
if docker stop -t 60 "$CONTAINER_NAME" >/dev/null 2>&1; then
    if ! is_running; then
        echo "[stop-container] container '$CONTAINER_NAME' sudah berhenti (via docker stop)."
        exit 0
    fi
fi

# --- 4. Masih jalan: jangan auto-kill --------------------------------------
# docker kill (SIGKILL) justru yang bikin layer corrupt — jadi script
# ini TIDAK melakukannya otomatis. Kalau sampai sini, cek manual apa
# yang menahan shutdown di dalam container, misal:
#   docker exec ubuntu-dev systemctl list-jobs
#   docker exec ubuntu-dev journalctl -b -p err --no-pager | tail -30
echo "[stop-container] ERROR: container '$CONTAINER_NAME' masih jalan setelah docker stop." >&2
echo "[stop-container] Jangan pakai docker kill kecuali terpaksa — itu bisa corrupt layer lagi." >&2
exit 1
