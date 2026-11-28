#!/usr/bin/env bash
# Start (atau buat) container Ubuntu + systemd di dalam Codespace.
#
# Dijalankan MANUAL di terminal Codespace:
#   bash scripts/start-container.sh
# (Sengaja tidak otomatis — repo ini tidak punya devcontainer, jadi
#  tidak ada postStartCommand yang bisa menahan VS Code.)
#
# Idempotent — aman dijalankan berkali-kali:
#   - kalau container sudah jalan     -> cuma cek status, tidak diapa-apakan
#   - kalau container sudah ada tapi stop (misal Codespace di-stop
#     lalu di-start lagi)             -> `docker start`, tanpa rebuild
#     dan tanpa mengulang setup
#   - kalau `docker start` gagal karena RWLayer corrupt (sering terjadi
#     setelah Codespace di-stop mendadak) -> hapus container rusak lalu
#     buat ulang. Data aman: /root dan workspace ada di bind mount host,
#     bukan di writable layer container.
#   - kalau container belum ada       -> build image, lalu `docker run`
#   - setelah container siap (dan systemd jalan) -> otomatis masuk ke
#     shell container (`docker exec -it -w /root ubuntu-dev bash`), kalau
#     dijalankan di terminal interaktif. Lewati dengan NO_SHELL=1.
#
# Variabel yang bisa diubah (env):
#   CONTAINER_NAME  nama container            (default: ubuntu-dev)
#   IMAGE_NAME      nama image hasil build     (default: ubuntu-systemd)
#   HOST_ROOT       folder host untuk /root    (default: /tmp/ubuntu-root)
#   HOST_WORKSPACE  folder host untuk workspace sementara
#                   (default: /tmp/ubuntu-workspace, di-mount sebagai
#                    /root/workspace di container)
#   PORTS           port container yang diteruskan ke host Codespace,
#                   dipisah spasi, format host:container
#                   (default: "8000:8000" — service di container yang
#                    listen di :8000 bisa diakses dari host di
#                    http://localhost:8000, tanpa socat).
#                   Tambah port: PORTS="8000:8000 3000:3000"
#                   Matikan semua: PORTS=""
#                   Catatan: service di dalam container harus listen
#                   di 0.0.0.0, bukan 127.0.0.1 — Docker meneruskan
#                   koneksi ke IP container, bukan ke loopback-nya.
#   FORCE_REBUILD=1 hapus container lama lalu buat baru dari Dockerfile
#                   (isi /root tetap aman, karena HOST_ROOT tidak dihapus
#                    kecuali CLEAN_ROOT=1)
#   CLEAN_ROOT=1    saat FORCE_REBUILD, hapus juga isi HOST_ROOT
#   SKIP_FIRST_SETUP=1 jangan jalankan setup pertama (nvm + Node +
#                   opencode) di dalam container — container tetap
#                   dibuat, setup bisa dijalankan manual nanti:
#                   docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
#                   docker exec ubuntu-dev bash /opt/first-setup.sh
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTAINER_NAME="${CONTAINER_NAME:-ubuntu-dev}"
IMAGE_NAME="${IMAGE_NAME:-ubuntu-systemd}"
HOST_ROOT="${HOST_ROOT:-/tmp/ubuntu-root}"
HOST_WORKSPACE="${HOST_WORKSPACE:-/tmp/ubuntu-workspace}"
CONTAINER_WORKSPACE="/root/workspace"
DOCKERFILE_DIR="${DOCKERFILE_DIR:-$REPO_ROOT/docker}"

# --- 1. Tunggu Docker daemon siap ---------------------------------------
# Di Codespace, daemon kadang belum siap saat Codespace baru dibuka.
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

# --- 2. Workspace sementara (/tmp/ubuntu-workspace) -----------------------
# Dibuat di setiap start (jadi kalau foldernya sempat terhapus, dibuat
# lagi). Isinya AGENTS.md yang menjelaskan: workspace ini lebih besar
# dari workspace lain dan direkomendasikan dipakai, tapi SEMENTARA —
# kalau pekerjaan sudah selesai, file penting harus dipindah ke
# workspace lain yang bersifat permanen.
# AGENTS.md hanya dibuat kalau belum ada, supaya editanmu tidak tertimpa.
mkdir -p "$HOST_WORKSPACE"
if [ ! -f "$HOST_WORKSPACE/AGENTS.md" ]; then
    if [ -f "$REPO_ROOT/workspace-template/AGENTS.md" ]; then
        cp "$REPO_ROOT/workspace-template/AGENTS.md" "$HOST_WORKSPACE/AGENTS.md"
        echo "[start-container] membuat $HOST_WORKSPACE/AGENTS.md dari template."
    else
        echo "[start-container] WARNING: template AGENTS.md tidak ditemukan di $REPO_ROOT/workspace-template/." >&2
    fi
fi

# --- 3. /dev/kvm (opsional tapi penting) ---------------------------------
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

# --- 3b. Port yang diteruskan ke host --------------------------------------
# `-p host:container` di `docker run` bikin service di dalam container
# langsung bisa diakses dari host Codespace di http://localhost:<host-port>
# — tanpa socat lagi. Port tidak bisa ditambah ke container yang sudah
# ada (cuma bisa di `docker run`), jadi container lama yang belum punya
# port ini dideteksi dan dibuat ulang di langkah 5.
# ${PORTS-...} (bukan ${PORTS:-...}) supaya PORTS="" yang disengaja
# benar-benar mematikan semua port, bukan malah balik ke default.
PORTS="${PORTS-8000:8000}"
PUBLISH_ARGS=()
if [ -n "$PORTS" ]; then
    # shellcheck disable=SC2206: PORTS sengaja dipisah spasi.
    for MAPPING in $PORTS; do
        PUBLISH_ARGS+=(-p "$MAPPING")
    done
    echo "[start-container] port diteruskan ke host Codespace: $PORTS"
else
    echo "[start-container] PORTS kosong, tidak ada port yang diteruskan ke host."
fi

# --- 4. Rebuild paksa (opsional) ------------------------------------------
if [ "${FORCE_REBUILD:-0}" = "1" ] && docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    echo "[start-container] FORCE_REBUILD=1, menghapus container lama '$CONTAINER_NAME'..."
    docker rm -f "$CONTAINER_NAME" >/dev/null
    if [ "${CLEAN_ROOT:-0}" = "1" ]; then
        echo "[start-container] CLEAN_ROOT=1, menghapus isi $HOST_ROOT..."
        rm -rf "${HOST_ROOT:?}"/*
    fi
fi

# --- 5. Container lama tanpa mount workspace / tanpa exec di /tmp / tanpa port? ---
# Mount dan port tidak bisa ditambah ke container yang sudah ada — cuma
# bisa di `docker run`. Jadi kalau container lama tidak memenuhi syarat
# di bawah, hapus dan buat ulang. Isi /root tetap aman (HOST_ROOT tidak
# dihapus), dan isi workspace juga aman (HOST_WORKSPACE tidak dihapus).
#   a) Tanpa mount /root/workspace (container dari sebelum fitur itu ada).
#   b) /tmp di-mount tanpa `exec`. Docker --tmpfs tanpa opsi default-nya
#      rw,noexec,nosuid,nodev — dan opencode (Bun/OpenTUI) mengekstrak
#      libopentui.so ke /tmp lalu me-load-nya, yang `noexec` tolak
#      ("failed to map segment from shared object"). Container baru
#      memakai --tmpfs /tmp:rw,exec,mode=1777.
#   c) Tanpa port yang diteruskan (container dari sebelum fitur PORTS
#      ada, atau PORTS diubah sejak container dibuat).
if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    NEED_RECREATE=0
    if ! docker inspect -f '{{range .Mounts}}{{println .Destination}}{{end}}' "$CONTAINER_NAME" 2>/dev/null | grep -qx "$CONTAINER_WORKSPACE"; then
        echo "[start-container] container lama '$CONTAINER_NAME' belum punya mount $CONTAINER_WORKSPACE."
        NEED_RECREATE=1
    fi
    TMPFS_JSON="$(docker inspect -f '{{json .HostConfig.Tmpfs}}' "$CONTAINER_NAME" 2>/dev/null || echo '')"
    if [ -n "$TMPFS_JSON" ] && [ "$TMPFS_JSON" != "null" ] && ! echo "$TMPFS_JSON" | grep -q '"/tmp":"[^"]*exec'; then
        echo "[start-container] container lama '$CONTAINER_NAME' punya /tmp tanpa exec (noexec) — opencode tidak bisa jalan di situ."
        NEED_RECREATE=1
    fi
    if [ -n "$PORTS" ]; then
        PORT_BINDINGS="$(docker inspect -f '{{json .HostConfig.PortBindings}}' "$CONTAINER_NAME" 2>/dev/null || echo '')"
        for MAPPING in $PORTS; do
            if [[ "$MAPPING" == *:* ]]; then
                HOST_PORT="${MAPPING%%:*}"
                CONTAINER_PORT="${MAPPING##*:}"
            else
                HOST_PORT=""
                CONTAINER_PORT="$MAPPING"
            fi
            if ! echo "$PORT_BINDINGS" | grep -q "\"${CONTAINER_PORT}/tcp\""; then
                echo "[start-container] container lama '$CONTAINER_NAME' belum meneruskan port $CONTAINER_PORT ke host."
                NEED_RECREATE=1
            elif [ -n "$HOST_PORT" ] && ! echo "$PORT_BINDINGS" | grep -q "\"HostPort\":\"${HOST_PORT}\""; then
                echo "[start-container] container lama '$CONTAINER_NAME' meneruskan port $CONTAINER_PORT ke host port yang beda (bukan $HOST_PORT)."
                NEED_RECREATE=1
            fi
        done
    fi
    if [ "$NEED_RECREATE" = "1" ]; then
        echo "[start-container] membuat ulang container '$CONTAINER_NAME'..."
        docker rm -f "$CONTAINER_NAME" >/dev/null
    fi
fi

# --- 6. Container sudah ada? ---------------------------------------------
# CREATED=1 hanya kalau container benar-benar baru dibuat di bawah ini
# (termasuk saat container lama dihapus karena FORCE_REBUILD, karena
# belum punya mount workspace, atau karena `docker start` gagal).
# Hanya dalam kasus itu setup pertama (nvm + Node + opencode)
# dijalankan otomatis di langkah 8.
CREATED=0
if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
    if docker ps --format '{{.Names}}' | grep -qx "$CONTAINER_NAME"; then
        echo "[start-container] container '$CONTAINER_NAME' sudah jalan, tidak diapa-apakan."
    else
        echo "[start-container] container '$CONTAINER_NAME' sudah ada tapi stop, me-restart..."
        if docker start "$CONTAINER_NAME" >/dev/null 2>&1; then
            echo "[start-container] container '$CONTAINER_NAME' berhasil di-restart."
        else
            # `docker start` gagal — yang paling sering: "RWLayer of
            # container ... is unexpectedly nil". Artinya writable layer
            # container (overlay2) corrupt, hampir selalu efek samping
            # Codespace di-stop mendadak. Container itu sendiri bagian
            # yang sekali pakai; yang penting (image + isi /root di
            # HOST_ROOT + workspace di HOST_WORKSPACE) tidak ada di
            # layer itu, jadi aman dihapus dan dibuat ulang. Jangan
            # coba `docker start` berulang — tidak akan sembuh.
            echo "[start-container] WARNING: docker start gagal (kemungkinan RWLayer corrupt setelah Codespace di-stop mendadak)." >&2
            echo "[start-container] Menghapus container rusak dan membuat ulang. Data aman: $HOST_ROOT dan $HOST_WORKSPACE tidak dihapus." >&2
            docker rm -f "$CONTAINER_NAME" >/dev/null || true
            CREATED=1
        fi
    fi
else
    CREATED=1
fi

if [ "$CREATED" = "1" ]; then
    echo "[start-container] container belum ada, build image '$IMAGE_NAME'..."
    if ! docker build -t "$IMAGE_NAME" "$DOCKERFILE_DIR"; then
        # Build gagal di tahap export, misal:
        #   "failed to extract layer ...: failed to get reader from
        #    content store: content digest sha256:517b...: not found"
        # Artinya bukan Dockerfile-nya yang salah, tapi image store
        # Docker ikut corrupt saat Codespace di-stop mendadak — layer
        # base ubuntu:latest tercatat ada, tapi isinya hilang dari
        # content store. Cache build ("CACHED") tidak menolong, karena
        # yang hilang justru layer itu. Satu-satunya jalan: hapus image
        # rusak itu lalu build ulang dari awal (pull ulang base image).
        echo "[start-container] WARNING: docker build gagal, kemungkinan image store corrupt. Menghapus image rusak dan build ulang dari awal..." >&2
        docker rmi -f "$IMAGE_NAME" >/dev/null 2>&1 || true
        docker rmi -f ubuntu:latest >/dev/null 2>&1 || true
        docker build --no-cache -t "$IMAGE_NAME" "$DOCKERFILE_DIR"
    fi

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
        "${PUBLISH_ARGS[@]}" \
        -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
        --tmpfs /run --tmpfs /run/lock --tmpfs /tmp:rw,exec,mode=1777 \
        -v "$HOST_ROOT:/root" \
        -v "$HOST_WORKSPACE:$CONTAINER_WORKSPACE" \
        "$IMAGE_NAME" >/dev/null
fi

# --- 7. Tunggu systemd siap -----------------------------------------------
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
docker exec "$CONTAINER_NAME" ls -l "$CONTAINER_WORKSPACE/AGENTS.md" 2>/dev/null || echo "[start-container] WARNING: $CONTAINER_WORKSPACE/AGENTS.md tidak ditemukan di dalam container." >&2

# --- 8. Setup pertama (hanya saat container baru dibuat) -------------------
# Otomatis install nvm, Node.js terbaru via nvm, lalu opencode CLI.
# Tidak dijalankan saat container lama di-start ulang — hasilnya sudah
# ada di /root (bind mount ke HOST_ROOT) dan bertahan antar start.
# Sengaja TIDAK di Dockerfile: nvm install ke $HOME/.nvm (= /root),
# dan isi /root dari image tertutup bind mount saat `docker run`.
if [ "$CREATED" = "1" ] && [ "${SKIP_FIRST_SETUP:-0}" != "1" ]; then
    echo "[start-container] setup pertama di dalam container (nvm + Node + opencode, bisa beberapa menit)..."
    docker cp "$REPO_ROOT/scripts/first-setup.sh" "$CONTAINER_NAME:/opt/first-setup.sh"
    docker exec "$CONTAINER_NAME" bash /opt/first-setup.sh
elif [ "$CREATED" = "1" ]; then
    echo "[start-container] SKIP_FIRST_SETUP=1, setup pertama dilewati. Jalankan manual nanti:"
    echo "  docker cp scripts/first-setup.sh $CONTAINER_NAME:/opt/first-setup.sh"
    echo "  docker exec $CONTAINER_NAME bash /opt/first-setup.sh"
fi

echo
echo "[start-container] selesai."
if [ -n "$PORTS" ]; then
    echo "Port diteruskan ke host Codespace: $PORTS — cek dari host: curl http://localhost:${PORTS%%:*}"
fi
echo "Workspace sementara (lebih besar, direkomendasikan dipakai): $CONTAINER_WORKSPACE"
echo "  di host Codespace: $HOST_WORKSPACE"
echo "Sebelum Codespace di-stop, matikan container dengan bersih:"
echo "  bash scripts/stop-container.sh"

# --- 9. Masuk ke shell container otomatis ----------------------------------
# Script ini dijalankan manual di terminal Codespace, jadi setelah
# container siap langsung masuk ke shell-nya — tidak perlu ketik
# `docker exec -it -w /root ubuntu-dev bash` lagi.
#   - Hanya kalau stdin/stdout adalah terminal interaktif (TTY).
#     Kalau script dijalankan non-interaktif (di-pipe, di-redirect,
#     dari skrip lain), `docker exec -it` akan gagal dengan
#     "the input device is not a TTY", jadi dilewati.
#   - Lewati dengan NO_SHELL=1 (misal kalau cuma mau cek status):
#       NO_SHELL=1 bash scripts/start-container.sh
# `-w /root`: shell dibuka langsung di `~` container (/root, user
# root), bukan di `/` — `docker exec` tanpa `-w` default-nya `/`.
# `exec` mengganti proses script ini dengan `docker exec`, jadi saat
# keluar dari shell container (exit / Ctrl+D) langsung kembali ke
# prompt terminal Codespace.
if [ "${NO_SHELL:-0}" = "1" ]; then
    echo "[start-container] NO_SHELL=1, tidak masuk ke shell container."
    echo "Masuk manual dengan: docker exec -it -w /root $CONTAINER_NAME bash"
elif [ -t 0 ] && [ -t 1 ]; then
    echo "[start-container] masuk ke shell container..."
    echo "Keluar dari shell container dengan: exit / Ctrl+D"
    exec docker exec -it -w /root "$CONTAINER_NAME" bash
else
    echo "[start-container] bukan terminal interaktif, tidak masuk ke shell otomatis."
    echo "Masuk manual dengan: docker exec -it -w /root $CONTAINER_NAME bash"
fi
