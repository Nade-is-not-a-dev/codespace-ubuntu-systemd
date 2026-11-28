# codespace-ubuntu-systemd

Template GitHub Codespace: begitu Codespace dibuat (atau di-start ulang),
otomatis ada container Docker **Ubuntu (`ubuntu:latest`) + systemd** yang
jalan di dalamnya, dengan `/dev/kvm` dari host dan `systemctl` yang bisa
dipakai.

Pakai repo ini sebagai template: **Use this template → Create a codespace**,
atau buka repo ini di Codespaces.

## Yang terjadi otomatis

1. **Codespace start** → `.devcontainer/devcontainer.json` menjalankan
   `scripts/start-container.sh` sebagai `postStartCommand`, **di background**
   (log-nya di `/tmp/start-container.log`). Codespace langsung bisa dibuka,
   tidak menunggu build container selesai. Cek progress-nya di terminal:
   `tail -f /tmp/start-container.log`
2. Script menunggu Docker daemon siap (kadang belum siap di awal start).
3. Script membuat folder workspace sementara `/tmp/ubuntu-workspace`
   (di-mount sebagai `/root/workspace` di container) dan memastikan
   isinya ada `AGENTS.md` — lihat [Workspace sementara](#workspace-sementara).
4. Script mengecek container `ubuntu-dev`:
   - **Sudah jalan** → dibiarkan, cuma dicek statusnya.
   - **Sudah ada tapi stop** (misal Codespace tadi di-stop) → `docker start`,
     **tanpa rebuild dan tanpa mengulang setup**.
   - **Belum ada** → build image `ubuntu-systemd` dari `docker/Dockerfile`,
     lalu `docker run` dengan `--privileged`, `--cgroupns=host`,
     `/sys/fs/cgroup:/sys/fs/cgroup:rw`, dan `--device=/dev/kvm` kalau
     `/dev/kvm` ada di host.
5. Script menunggu `systemctl is-system-running` sampai `running`
   (atau `degraded` kalau ada unit yang gagal — lihat Troubleshooting),
   lalu menampilkan statusnya.

## Workspace sementara

| | |
| --- | --- |
| Di dalam container | `/root/workspace` |
| Di host Codespace | `/tmp/ubuntu-workspace` |

Workspace ini **lebih besar dari workspace lain dan direkomendasikan
untuk dipakai** — gunakan untuk semua pekerjaan utama: build, download
besar, dan file hasil kerja.

Tapi **sifatnya SEMENTARA**. Isinya bisa hilang saat Codespace dihapus
atau saat folder `/tmp/ubuntu-workspace` di host dibersihkan. Jadi
**kalau pekerjaan sudah selesai, pindahkan file penting ke workspace
lain yang bersifat permanen** (misalnya folder repo Codespace yang
tersimpan di Git).

`AGENTS.md` di dalam workspace ini menjelaskan hal yang sama — file itu
dibuat otomatis dari `workspace-template/AGENTS.md` saat Codespace
di-start, kalau belum ada. Kalau kamu mengeditnya, editanmu tidak akan
tertimpa di start berikutnya.

Catatan: container lama yang dibuat sebelum fitur ini ada tidak punya
mount `/root/workspace` (mount tidak bisa ditambah ke container yang
sudah ada). `start-container.sh` mendeteksi itu dan membuat ulang
container-nya secara otomatis — isi `/root` dan isi workspace tetap
aman, karena folder host-nya tidak dihapus.

## Isi repo

```
.devcontainer/devcontainer.json   # Codespace: image + postStartCommand
docker/Dockerfile                 # ubuntu:latest + systemd + paket inti
scripts/start-container.sh        # buat / start-ulang container (idempotent)
scripts/rebuild-container.sh      # rebuild dari Dockerfile terbaru
scripts/first-setup.sh            # contoh setup sekali-jalan DI DALAM container
workspace-template/AGENTS.md      # template AGENTS.md untuk /tmp/ubuntu-workspace
```

### `docker/Dockerfile`

`FROM ubuntu:latest`, lalu `apt update` + `apt upgrade`, lalu install
paket inti: `systemd`, `systemd-sysv`, `dbus`, `curl`, `ca-certificates`,
`wget`, `git`, `sudo`, `procps`, `iproute2`, `iputils-ping`, `python3`,
`python3-pip`, `vim`, `nano`, `htop`, `unzip`.

Unit yang tidak ada artinya di container di-mask, termasuk
`getty@tty1.service` dan `console-getty.service`. `systemd` jadi PID 1
(`CMD ["/lib/systemd/systemd"]`).

### `scripts/start-container.sh`

Variabel env (opsional):

| Variabel | Default | Arti |
| --- | --- | --- |
| `CONTAINER_NAME` | `ubuntu-dev` | Nama container |
| `IMAGE_NAME` | `ubuntu-systemd` | Nama image hasil build |
| `HOST_ROOT` | `/tmp/ubuntu-root` | Folder host untuk `/root` container |
| `HOST_WORKSPACE` | `/tmp/ubuntu-workspace` | Folder host untuk `/root/workspace` container |
| `FORCE_REBUILD=1` | — | Hapus container lama, buat baru dari Dockerfile |
| `CLEAN_ROOT=1` | — | Saat `FORCE_REBUILD`, hapus juga isi `HOST_ROOT` |

## Lihat progress

Karena `postStartCommand` jalan di background, creation log bisa terlihat
kosong — itu normal. Progress sebenarnya ada di:

```bash
# Log lengkap start-container.sh (live)
tail -f /tmp/start-container.log

# Atau cek langsung container-nya
docker ps
docker exec ubuntu-dev systemctl is-system-running
```

Di VS Code, `Codespaces: View Creation Log` hanya menampilkan log
pembuatan devcontainer-nya, bukan log script background di atas.

## Pakai manual

```bash
# Start / buat container (sama seperti yang dijalankan otomatis)
bash scripts/start-container.sh

# Masuk ke container
docker exec -it ubuntu-dev bash

# Cek dari dalam container
systemctl is-system-running
systemctl status --no-pager | head -20
ls -l /dev/kvm

# Rebuild setelah edit docker/Dockerfile (isi /root tetap aman)
bash scripts/rebuild-container.sh

# Rebuild + hapus isi /root juga
CLEAN_ROOT=1 bash scripts/rebuild-container.sh

# Setup sekali-jalan di dalam container (edit dulu file-nya!)
docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
docker exec -it ubuntu-dev bash /opt/first-setup.sh
```

## Troubleshooting

- **Status kiri bawah stuck di "Membuka koneksi jarak jauh..." / "Building codespace...", creation log kosong**
  Kemungkinan besar Codespace masih pull image `universal:2-linux`
  (besar, pertama kali bisa beberapa menit) atau `postStartCommand`
  masih build image Ubuntu + `apt upgrade`. Di versi lama repo ini
  script jalan di foreground, jadi VS Code menunggu sampai selesai.
  Di versi sekarang script sudah jalan di background — Codespace
  langsung terbuka dan progress-nya di `tail -f /tmp/start-container.log`.
  Kalau sudah lebih dari ~20 menit dan status di
  `github.com/codespaces` masih `Building` / `Failed`, hapus Codespace
  itu dan buat baru dari repo terbaru. Kalau statusnya sudah
  `Available` tapi VS Code desktop stuck, coba buka di browser
  (`Open in browser`) atau `gh codespace ssh` dari terminal lokal.

- **`systemctl is-system-running` = `degraded`, 1 unit failed (`getty@tty1`)**
  Normal di container tanpa tty — unit itu sudah di-mask di Dockerfile
  terbaru. Kalau container lama masih mengalaminya:
  `docker exec ubuntu-dev systemctl mask getty@tty1.service`,
  lalu `systemctl reset-failed`, atau rebuild dengan
  `bash scripts/rebuild-container.sh`.

- **Container mati langsung, `exit 255`, log kosong**
  Hampir pasti cgroup di-mount read-only. Script ini sudah pakai
  `--cgroupns=host` + `-v /sys/fs/cgroup:/sys/fs/cgroup:rw`
  (bukan `:ro`). Di cgroup v2 systemd butuh `:rw`.

- **`/dev/kvm` tidak ada**
  Script tetap jalan, container tetap dibuat — cuma tanpa KVM.
  QEMU di dalam container akan jatuh ke TCG (lambat). Itu batas host
  Codespace, bukan salah container. Cek di host: `ls -l /dev/kvm`.

- **File yang di-`COPY` ke `/root` di Dockerfile hilang**
  Itu bind-mount trap: `-v /tmp/ubuntu-root:/root` menutupi semua isi
  `/root` dari image. Taruh file/tool di `/opt` atau `/usr/local/bin`,
  atau install sekali di dalam container (lihat `first-setup.sh`).

- **Docker daemon belum siap saat Codespace baru start**
  Script menunggu sampai 60 detik. Kalau tetap gagal, jalankan manual:
  `bash scripts/start-container.sh`.
