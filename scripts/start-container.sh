#!/usr/bin/env bash
# Start (atau buat) container Ubuntu + systemd di dalam Codespace.
#
# Idempotent — aman dijalankan berkali-kali (dipakai sebagai
# postStartCommand di .devcontainer/devcontainer.json):
#   - kalau container sudah jalan     -> cuma cek status, tidak diapa-apakan
#   - kalau container sudah ada tapi stop (misal Codespace di-stop
#     lalu di-start lagi)             -> `docker start`, tanpa rebuild
#     dan tanpa mengulang setup
#   - kalau container belum ada       -> build image, lalu `docker run`
#
# Variabel yang bisa diubah (env):
#   CONTAINER_NAME  nama container            (default: ubuntu-dev)
#   IMAGE_NAME      nama image hasil build     (default: ubuntu-systemd)
#   HOST_ROOT       folder host untuk /root    (default: /tmp/ubuntu-root)
#   FORCE_REBUILD=1 hapus container lama lalu buat baru dari Dockerfile
#                   (isi /root tetap aman, karena HOST_ROOT tidak dihapus
#                    kecuali CLEAN_ROOT=1)
#   CLEAN_ROOT=1    saat FORCE_REBUILD, hapus juga isi HOST_ROOT
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINER_NAME="${CONTAINER_NAME:-ubuntu-dev}"
IMAGE_NAME="${IMAGE_NAME:-ubuntu-systemd}"
HOST_ROOT="${HOST_ROOT:-/tmp/ubuntu-root}"
DOCKERFILE_DIR="${DOCKERFILE_DIR:-$REPO_ROOT/docker}"

# --- 1. Tunggu Docker daemon siap ---------------------------------------
# Di Codespace, daemon kadang belum siap saat postStartCommand jalan.
for _ in $(seq 1 30); do
    if docker info >/dev/null 2>&1; then
        break
    fi
    echo "[start-container] menunggu docker daemon..."
    sleep 2
done
docker info >/dev/null 2>&1 || {
    echo "[start-container] ERROR: docker daemon tidak bisa dihubungi." >&2
    echo "Coba jalankan ulang: bash scripts/start-container.sh" >&2
    exit 1
}

# --- 2. /dev/kvm (opsional tapi penting) ---------------------------------
# Kalau /dev/kvm tidak ada di host Codespace, jangan pakai --device —
# docker run akan gagal total. Container tetap jalan + systemctl tetap
# jalan, cuma KVM-nya tidak ada (QEMU jatuh ke TCG, lambat).
KVM_ARGS=()
if [ -e /dev/kvm ]; then
    KVM_ARGS=(--device=/dev/kvm:/dev/kvm)
    echo "[start-container] /dev/kvm ditemukan, di-pass-through ke container."
else
    echo "[start-container] WARNING: /dev/kvm tidak ada di host ini, container jalan tanpa KVM." >&2
fi

# --- 3. Rebuild paksa (opsional) ------------------------------------------
if [ "${FORCE_REBUILD:-0}" = "1" ] && docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    echo "[start-container] FORCE_REBUILD=1, menghapus container lama '$CONTAINER_NAME'..."
    docker rm -f "$CONTAINER_NAME" >/dev/null
    if [ "${CLEAN_ROOT:-0}" = "1" ]; then
        echo "[start-container] CLEAN_ROOT=1, menghapus isi $HOST_ROOT..."
        rm -rf "${HOST_ROOT:?}"/*
    fi
fi

# --- 4. Container sudah ada? ---------------------------------------------
if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    if docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
        echo "[start-container] container '$CONTAINER_NAME' sudah jalan, tidak diapa-apakan."
    else
        echo "[start-container] container '$CONTAINER_NAME' sudah ada tapi stop, me-restart..."
        docker start "$CONTAINER_NAME" >/dev/null
    fi
else
    echo "[start-container] container belum ada, build image '$IMAGE_NAME'..."
    docker build -t "$IMAGE_NAME" "$DOCKERFILE_DIR"

    echo "[start-container] membuat container '$CONTAINER_NAME'..."
    mkdir -p "$HOST_ROOT"
    # Pelajaran dari percobaan sebelumnya:
    #  - --privileged + --cgroupns=host + cgroup :rw (BUKAN :ro).
    #    Dengan :ro systemd gagal bikin cgroup dan container mati
    #    exit 255 dengan log kosong. Di cgroup v2 systemd butuh :rw.
    #  - Jangan COPY / install apa pun ke /root di Dockerfile:
    #    bind mount -v "$HOST_ROOT:/root" menutupi semua isi /root
    #    dari image. Taruh tool di /opt atau /usr/local/bin.
    docker run -d --name "$CONTAINER_NAME" \
        --hostname "$CONTAINER_NAME" \
        --privileged \
        --cgroupns=host \
        "${KVM_ARGS[@]}" \
        -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
        --tmpfs /run --tmpfs /run/lock --tmpfs /tmp \
        -v "$HOST_ROOT:/root" \
        "$IMAGE_NAME" >/dev/null
fi

# --- 5. Tunggu systemd siap -----------------------------------------------
echo "[start-container] menunggu systemd di dalam container..."
STATE="unknown"
for _ in $(seq 1 30); do
    STATE="$(docker exec "$CONTAINER_NAME" systemctl is-system-running 2>/dev/null || true)"
    if [ "$STATE" = "running" ] || [ "$STATE" = "degraded" ]; then
        break
    fi
    sleep 2
done

echo "[start-container] systemctl is-system-running: $STATE"
docker exec "$CONTAINER_NAME" systemctl --failed --no-pager || true
docker exec "$CONTAINER_NAME" ls -l /dev/kvm 2>/dev/null || echo "[start-container] /dev/kvm tidak ada di dalam container."
echo
echo "[start-container] selesai. Masuk ke container dengan:"
echo "  docker exec -it $CONTAINER_NAME bash"
