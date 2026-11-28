# Ubuntu (latest) + systemd, untuk dijalankan sebagai container Docker
# di dalam GitHub Codespace. Image ubuntu bawaan TIDAK punya systemd,
# jadi systemctl tidak akan jalan tanpa build ini.
FROM ubuntu:latest

SHELL ["/bin/bash", "-c"]
ENV container=docker

# Setup awalan: apt update + upgrade, lalu paket inti.
# Tambah / hapus paket di daftar ini sesuai kebutuhan.
RUN apt-get update \
    && apt-get upgrade -y \
    && apt-get install -y \
        systemd systemd-sysv dbus dbus-user-session \
        curl ca-certificates wget git sudo \
        procps iproute2 iputils-ping \
        python3 python3-pip \
        vim nano htop unzip \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Mask unit yang pasti gagal / tidak ada artinya di dalam container.
# Tanpa ini systemd bisa lama boot, atau `systemctl is-system-running`
# stuck di `degraded` (paling sering: getty@tty1, karena container
# tidak punya tty1 — aksesnya lewat `docker exec`, bukan console).
RUN systemctl mask \
    dev-hugepages.mount \
    sys-fs-fuse-connections.mount \
    sys-kernel-config.mount \
    sys-kernel-debug.mount \
    sys-kernel-trace.mount \
    systemd-udevd.service \
    systemd-udevd-kernel.socket \
    systemd-udevd-control.socket \
    systemd-modules-load.service \
    systemd-remount-fs.service \
    getty@tty1.service \
    console-getty.service

# systemd harus jadi PID 1, dan harus mati dengan signal yang benar.
STOPSIGNAL SIGRTMIN+3
CMD ["/lib/systemd/systemd"]
