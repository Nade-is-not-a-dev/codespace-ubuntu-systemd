# AGENTS.md — Workspace Sementara

> **Baca ini dulu sebelum mulai kerja di sini.**

## Workspace ini

Folder ini adalah workspace utama untuk kerja di dalam container:

- Di dalam container: `/root/workspace`
- Di host Codespace: `/tmp/ubuntu-workspace`

**Gunakan workspace ini untuk semua pekerjaan utama** — build, download
besar, file hasil kerja, dan lain-lain. Ukurannya lebih besar dari
workspace lain, jadi workspace ini yang direkomendasikan untuk dipakai.

## SIFATNYA SEMENTARA

Workspace ini **SEMENTARA, bukan tempat penyimpanan permanen**.

- Isinya bisa hilang saat Codespace dihapus, atau saat folder
  `/tmp/ubuntu-workspace` di host dibersihkan.
- Jangan jadikan folder ini satu-satunya tempat untuk file penting.

**Jika pekerjaan sudah selesai, mohon pindahkan file penting ke
workspace lain yang bersifat permanen** — misalnya folder repo Codespace
yang tersimpan di Git, atau workspace permanen lainnya — sebelum
Codespace ini dihapus atau dibersihkan.

## Aturan singkat

- Kerja di sini, simpan hasil akhirnya di tempat permanen.
- Jangan taruh API key, password, atau kredensial lain di sini.
  Kredensial disimpan di tempat aman, bukan di file kerja.
- File `AGENTS.md` ini dibuat otomatis saat container pertama kali
  dibuat. Kalau file ini dihapus, file ini akan dibuat ulang dari
  template saat Codespace di-start berikutnya — tapi isi folder lainnya
  tidak ikut dibuat ulang.
