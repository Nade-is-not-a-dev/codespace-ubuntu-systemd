# codespace-ubuntu-systemd

Template GitHub Codespace untuk container Docker **Ubuntu
(`ubuntu:latest`) + systemd** dengan `/dev/kvm` dari host dan `systemctl`
yang bisa dipakai.

Pakai repo ini sebagai template: **Use this template → Create a codespace**,
atau buka repo ini di Codespaces.

**Repo ini tidak punya devcontainer** (tidak ada folder `.devcontainer`).
Codespace-nya pakai image default Codespaces, sama seperti
`codespaces-blank` yang kemarin — jadi tidak ada proses build
devcontainer yang bisa bikin status stuck di "Membuka koneksi jarak
jauh...".

**Container TIDAK dibuat otomatis.** Sengaja manual — script-nya bisa
lama di pembuatan pertama (pull image + `apt upgrade`), dan kalau
dijalankan otomatis, VS Code menunggu sampai selesai dan status kiri
bawah stuck di "Membuka koneksi jarak jauh..." dengan creation log yang
terlihat kosong.

## Cara pakai (manual)

Di terminal Codespace, dari folder repo ini:

```bash
bash scripts/start-container.sh
```

Script itu:

1. Menunggu Docker daemon siap (kadang belum siap di awal start).
2. Membuat folder workspace sementara `/tmp/ubuntu-workspace`
   (di-mount sebagai `/root/workspace` di container) dan memastikan
   isinya ada `AGENTS.md` — lihat [Workspace sementara](#workspace-sementara).
3. Mengecek container `ubuntu-dev`:
   - **Sudah jalan** → dibiarkan, cuma dicek statusnya.
   - **Sudah ada tapi stop** (misal Codespace tadi di-stop) → `docker start`,
     **tanpa rebuild dan tanpa mengulang setup**.
   - **Belum ada** → build image `ubuntu-systemd` dari `docker/Dockerfile`,
     lalu `docker run` dengan `--privileged`, `--cgroupns=host`,
     `/sys/fs/cgroup:/sys/fs/cgroup:rw`, dan `--device=/dev/kvm` kalau
     `/dev/kvm` ada di host.
4. Menunggu `systemctl is-system-running` sampai `running`
   (atau `degraded` kalau ada unit yang gagal — lihat Troubleshooting),
   lalu menampilkan statusnya.
5. **Hanya saat container baru dibuat**, menjalankan setup pertama di
   dalam container secara otomatis — lihat
   [Setup otomatis pertama](#setup-otomatis-pertama). Saat container
   lama di-start ulang, langkah ini dilewati (hasilnya sudah ada di
   `/root` dan bertahan).
6. **Otomatis masuk ke shell container** (`docker exec -it -w /root
   ubuntu-dev bash`), kalau script dijalankan di terminal interaktif.
   Shell-nya langsung dibuka di `~` container (`/root`, user root),
   bukan di `/`. Keluar dari shell container dengan `exit` / Ctrl+D,
   langsung kembali ke prompt terminal Codespace. Lewati langkah ini
   kalau cuma mau cek status:
   ```bash
   NO_SHELL=1 bash scripts/start-container.sh
   ```
   Kalau script dijalankan non-interaktif (di-pipe / di-redirect),
   langkah ini juga dilewati otomatis — `docker exec -it` butuh TTY.

Progress-nya kelihatan langsung di terminal, karena script dijalankan
manual di foreground.

## Setup otomatis pertama

Saat container pertama kali dibuat, `start-container.sh` otomatis
menjalankan `scripts/first-setup.sh` di dalam container:

1. Install **nvm** (v0.41.0) ke `~/.nvm`.
2. Install **Node.js terbaru** via nvm (`nvm install node`,
   dijadikan default).
3. Install **opencode CLI** secara global:
   ```bash
   npm install --loglevel verbose -g npm@latest @opencode/cli --allow-scripts=@opencode/cli
   ```
   Jangan pakai `-v` di `npm install` — di npm `-v` artinya `--version`,
   bukan verbose. `npm install -v ...` cuma print versi npm lalu exit 0
   tanpa menginstall apa-apa (pernah kejadian: `opencode` jadi
   "command not found"). Verbose yang benar: `--loglevel verbose`.
   Flag `--allow-scripts` diperlukan di npm 11/12 agar postinstall
   opencode (yang download binary platform-nya) diizinkan jalan, dan
   disimpan juga di config npm user (`npm config set
   allow-scripts=@opencode/cli`) supaya opencode tetap bisa update
   dari dalam aplikasi (`/update`) nanti.

Setup ini sengaja **tidak** ada di Dockerfile: nvm install ke
`$HOME/.nvm` (= `/root`), dan isi `/root` dari image tertutup bind
mount `-v /tmp/ubuntu-root:/root` saat `docker run`. Hasil setup
mendarat di `/root` (bind mount ke `/tmp/ubuntu-root` di host), jadi
bertahan saat container di-recreate.

Lewati setup otomatis (container tetap dibuat, setup bisa dijalankan
manual nanti):

```bash
SKIP_FIRST_SETUP=1 bash scripts/start-container.sh
```

Jalankan setup manual kapan saja (idempotent — nvm/Node/opencode yang
sudah ada dilewati / di-install ulang dengan aman):

```bash
docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
docker exec ubuntu-dev bash /opt/first-setup.sh
```

Terakhir, cek di dalam container: `node -v && npm -v && opencode --version`

## Port container bisa diakses dari host

Bisa. Secara default `start-container.sh` meneruskan port **8000**
container ke host Codespace (`-p 8000:8000` di `docker run`), jadi
service yang jalan di dalam container di port 8000 langsung bisa
diakses dari host Codespace di `http://localhost:8000` — **tanpa
socat lagi**. Cek dari terminal host Codespace:

```bash
curl http://localhost:8000
docker port ubuntu-dev
```

Dari luar Codespace (browser / laptopmu), port itu juga bisa
diteruskan lewat tab **Ports** di VS Code / di github.com/codespaces,
atau:

```bash
gh codespace ports forward 8000:8000
```

Dua hal yang perlu diperhatikan:

1. **Service di dalam container harus listen di `0.0.0.0`, bukan
   `127.0.0.1`.** Docker meneruskan koneksi ke IP container, bukan
   ke loopback-nya — service yang cuma bind `127.0.0.1:8000` tetap
   tidak bisa diakses dari host, walaupun port-nya sudah diteruskan.
   Contoh yang benar: `python3 -m http.server 8000 --bind 0.0.0.0`.
2. **Port tidak bisa ditambah ke container yang sudah ada** — cuma
   bisa di `docker run`. Jadi kalau `PORTS` diubah, atau container
   lama dibuat sebelum fitur ini ada, `start-container.sh` mendeteksi
   itu dan membuat ulang container-nya otomatis (isi `/root` dan
   workspace tetap aman, karena folder host-nya tidak dihapus).

Tambah port lain, ganti host port, atau matikan semuanya:

```bash
# Tambah port, misal 3000 juga diteruskan
PORTS="8000:8000 3000:3000" bash scripts/start-container.sh

# Host port beda, container port tetap 8000 (kalau 8000 di host sudah dipakai)
PORTS="8001:8000" bash scripts/start-container.sh

# Matikan semua port
PORTS="" bash scripts/start-container.sh
```

Kalau `docker run` gagal dengan `port is already allocated`, berarti
host port-nya sudah dipakai service lain di host Codespace — ganti
host port-nya seperti contoh di atas.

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
docker/Dockerfile                 # ubuntu:latest + systemd + paket inti
scripts/start-container.sh        # buat / start-ulang container (idempotent)
scripts/stop-container.sh         # stop container secara bersih (sebelum Codespace di-stop)
scripts/rebuild-container.sh      # rebuild dari Dockerfile terbaru
scripts/first-setup.sh            # setup pertama DI DALAM container: nvm + Node + opencode
workspace-template/AGENTS.md      # template AGENTS.md untuk /tmp/ubuntu-workspace
```

## Stop container secara bersih

**Selalu jalankan ini sebelum Codespace di-stop** (dari
github.com/codespaces, `gh codespace stop`, atau biarin timeout idle):

```bash
bash scripts/stop-container.sh
```

Script itu:

1. Kalau container tidak ada / sudah stop → tidak ngapa-ngapain, exit 0.
2. Kalau jalan → `docker exec ubuntu-dev systemctl poweroff`,
   tunggu sampai container berhenti (default 30 detik).
3. Kalau belum berhenti → fallback `docker stop -t 60` (SIGTERM ke
   systemd, shutdown tertib juga, cuma lebih lambat).
4. Kalau masih jalan juga → script **tidak** auto-`docker kill`,
   karena SIGKILL justru yang bikin layer corrupt. Cek manual apa
   yang menahan shutdown:
   ```bash
   docker exec ubuntu-dev systemctl list-jobs
   docker exec ubuntu-dev journalctl -b -p err --no-pager | tail -30
   ```

Kenapa ini penting: stop mendadak sudah pernah merusak container
dan image store (2026-11-28) — `docker start` gagal dengan
`RWLayer ... is unexpectedly nil`, dan `docker build` gagal dengan
`content digest ...: not found`. Stop bersih menghindari itu.
Data di `/root` dan workspace tetap aman di bind mount host, tapi
data di luar kedua folder itu (writable layer container) hilang
kalau container harus dihapus dan dibuat ulang.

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
| `PORTS` | `8000:8000` | Port container yang diteruskan ke host, dipisah spasi (`host:container`); `PORTS=""` mematikan semua |
| `FORCE_REBUILD=1` | — | Hapus container lama, buat baru dari Dockerfile |
| `CLEAN_ROOT=1` | — | Saat `FORCE_REBUILD`, hapus juga isi `HOST_ROOT` |

## Lihat progress

Script dijalankan manual di foreground, jadi progress-nya kelihatan
langsung di terminal tempat kamu menjalankannya. Kalau mau cek lagi
setelah script selesai:

```bash
docker ps
docker exec ubuntu-dev systemctl is-system-running
```

## Pakai manual

```bash
# Start / buat container — otomatis masuk ke shell container di akhir
bash scripts/start-container.sh

# Start / buat container tanpa masuk ke shell (cuma cek status)
NO_SHELL=1 bash scripts/start-container.sh

# Masuk ke container (kalau tadi dilewati dengan NO_SHELL=1)
docker exec -it -w /root ubuntu-dev bash

# Cek dari dalam container
systemctl is-system-running
systemctl status --no-pager | head -20
ls -l /dev/kvm

# Stop container secara bersih (SEBELUM Codespace di-stop)
bash scripts/stop-container.sh

# Rebuild setelah edit docker/Dockerfile (isi /root tetap aman)
bash scripts/rebuild-container.sh

# Rebuild + hapus isi /root juga
CLEAN_ROOT=1 bash scripts/rebuild-container.sh

# Setup pertama di dalam container (jalan otomatis saat container baru
# dibuat, atau manual seperti ini kalau dilewati dengan SKIP_FIRST_SETUP=1)
docker cp scripts/first-setup.sh ubuntu-dev:/opt/first-setup.sh
docker exec ubuntu-dev bash /opt/first-setup.sh
```

## Troubleshooting

- **Status kiri bawah stuck di "Membuka koneksi jarak jauh..." / "Building codespace...", creation log kosong**
  Repo ini sudah tidak punya devcontainer, jadi Codespace pakai image
  default Codespaces — kalau status stuck, kemungkinan besar masih
  pull image default itu (pertama kali bisa beberapa menit). Bukan
  karena `start-container.sh`, karena script itu tidak jalan otomatis.
  Kalau sudah lebih dari ~20 menit dan status di
  `github.com/codespaces` masih `Building` / `Failed`, hapus Codespace
  itu dan buat baru. Kalau statusnya sudah `Available` tapi VS Code
  desktop stuck, coba buka di browser (`Open in browser`) atau
  `gh codespace ssh` dari terminal lokal.

- **`systemctl is-system-running` = `degraded`, 1 unit failed (`getty@tty1`)**
  Normal di container tanpa tty — unit itu sudah di-mask di Dockerfile
  terbaru. Kalau container lama masih mengalaminya:
  `docker exec ubuntu-dev systemctl mask getty@tty1.service`,
  lalu `systemctl reset-failed`, atau rebuild dengan
  `bash scripts/rebuild-container.sh`.

- **`docker start` gagal: `RWLayer of container ... is unexpectedly nil`**
  Writable layer container-nya (overlay2) corrupt — hampir selalu
  efek samping Codespace di-stop mendadak. Container itu sendiri
  bagian sekali pakai; yang penting (image + isi `/root` di
  `/tmp/ubuntu-root` + workspace di `/tmp/ubuntu-workspace`) tidak
  ada di layer itu, jadi aman dihapus dan dibuat ulang. Jangan coba
  `docker start` berulang, tidak akan sembuh.
  Perbaikan manual (di Codespace):
  ```bash
  docker rm -f ubuntu-dev
  bash scripts/start-container.sh
  ```
  Cek dulu datanya masih ada sebelum hapus:
  `ls /tmp/ubuntu-root/.nvm` dan `ls /tmp/ubuntu-workspace`.
  `start-container.sh` terbaru juga sudah menangani ini otomatis:
  kalau `docker start` gagal, script hapus container rusak itu lalu
  buat ulang (setup pertama jalan lagi, tapi idempotent — nvm/Node/
  opencode yang sudah ada di `/root` dilewati/di-install ulang cepat).

- **`docker build` gagal di export: `failed to extract layer ...: content digest sha256:...: not found`**
  Bukan Dockerfile-nya yang salah. Image store Docker ikut corrupt
  saat Codespace di-stop mendadak — layer base `ubuntu:latest`
  tercatat ada, tapi isinya hilang dari content store. Build yang
  pakai cache (`CACHED`) tetap gagal di tahap export karena layer
  itu yang hilang.
  Perbaikan manual (di Codespace):
  ```bash
  docker rmi -f ubuntu-systemd ubuntu:latest
  bash scripts/start-container.sh
  ```
  `start-container.sh` terbaru juga sudah menangani ini otomatis:
  kalau build pertama gagal, script hapus image rusak itu lalu
  build ulang dengan `--no-cache` (pull ulang base image).

- **Container mati langsung, `exit 255`, log kosong**
  Hampir pasti cgroup di-mount read-only. Script ini sudah pakai
  `--cgroupns=host` + `-v /sys/fs/cgroup:/sys/fs/cgroup:rw`
  (bukan `:ro`). Di cgroup v2 systemd butuh `:rw`.

- **`opencode` crash: `Failed to initialize OpenTUI render library: Failed to open library "/tmp/.bun-...so": failed to map segment from shared object`**
  Bukan opencode-nya yang rusak. OpenCode (Bun/OpenTUI) mengekstrak
  `libopentui.so` ke `/tmp` lalu me-load-nya — tapi `/tmp` di container
  lama di-mount sebagai tmpfs dengan opsi default Docker, yaitu
  `rw,noexec,nosuid,nodev`, dan `noexec` menolak file `.so` itu
  di-map sebagai executable. Cek di dalam container:
  `grep ' /tmp ' /proc/mounts` — kalau ada `noexec`, itu dia.
  Perbaikan di repo ini (dua lapis):
  1. `start-container.sh` sekarang memakai
     `--tmpfs /tmp:rw,exec,mode=1777`, dan container lama yang `/tmp`-nya
     masih `noexec` dideteksi lalu dibuat ulang otomatis saat kamu
     menjalankan `bash scripts/start-container.sh` lagi (isi `/root`
     dan workspace tetap aman).
  2. `first-setup.sh` mengarahkan `TMPDIR` dan `BUN_TMPDIR` ke `/var/tmp`
     (ada di overlay, exec diizinkan) sebagai pengaman.
  Workaround cepat tanpa rebuild (di dalam container, coba dulu):
  ```bash
  export TMPDIR=/var/tmp BUN_TMPDIR=/var/tmp
  opencode
  ```
  Kalau itu masih gagal — OpenTUI di beberapa versi mengabaikan
  `TMPDIR` — rebuild adalah perbaikan yang pasti:
  ```bash
  bash scripts/rebuild-container.sh
  ```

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
