<div align="center">

# KVERSE Lite

**Panel server bot & game, ringan, tanpa Docker.**

![Dashboard](docs/dashboard.jpg)

</div>

## Fitur

- Node, server, lokasi, egg, pengguna, API key, dan log audit dari satu panel
- Console live, file manager, serta pemantauan CPU, RAM, disk, dan network
- Egg bawaan: Node.js (Bot WhatsApp) dan Minecraft Java (Vanilla)
- Login dengan 2FA, bahasa Indonesia/Inggris, tema gelap/terang
- Akses lewat Cloudflare Tunnel, tanpa perlu membuka port

## Kebutuhan

| Kebutuhan | Keterangan |
|---|---|
| OS | Ubuntu 24.04, x86_64 |
| Akses | root |
| RAM | minimal 1 GB (disarankan lebih, sesuai jumlah server) |
| Domain | sudah dikelola di Cloudflare |
| Token | Cloudflare Tunnel |

## Instalasi

### 1. Buat tunnel
Di Cloudflare: **Networking > Tunnels > Create tunnel**, lalu salin tokennya.

### 2. Jalankan installer di VPS

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kenxzoo/kverse-lites/main/install.sh)
```

Installer akan meminta:

1. Domain panel, contoh `panel.domainmu.com`
2. Email admin
3. Username admin
4. Password admin (minimal 12 karakter, tidak ditampilkan)
5. Token tunnel (tidak ditampilkan)

Semua kebutuhan lain dipasang otomatis.

![Proses instalasi](docs/instalasi.jpg)

### 3. Tambahkan route di tunnel
**Routes > Add route > Published application**

| Kolom | Isi |
|---|---|
| Hostname | domain panel kamu |
| Service | `http://localhost:8080` |

Buka `https://domain-panel-kamu`, lalu login. Node **lokal** sudah dibuat otomatis.

## Tampilan

| Login | Console server |
|---|---|
| ![Login](docs/login.jpg) | ![Console](docs/console.jpg) |

<div align="center">

**Tampilan di HP**

<img src="docs/mobile.jpg" alt="Tampilan di HP" width="420">

</div>

## Perintah berguna

| Fungsi | Perintah |
|---|---|
| Restart semua layanan (server tanpa systemd) | `kverse-restart` |
| Restart (server dengan systemd) | `systemctl restart kverse-web kverse-gateway kverse-daemon kverse-tunnel` |
| Log web & gateway | `tail -n 50 /opt/kverse/web.log /opt/kverse/gateway.log` |
| Log daemon & tunnel | `tail -n 50 /opt/kverse/daemon.log /opt/kverse/tunnel.log` |
| Log instalasi | `cat /var/log/kverse-install.log` |

Di server dengan systemd, log layanan dibaca dengan `journalctl -u kverse-web -n 50` (ganti nama layanannya).

**Update panel:** jalankan ulang perintah instalasi. Data database dan file server tetap ada.

## Troubleshooting

| Masalah | Solusi |
|---|---|
| Panel mati setelah VPS/container restart | Jalankan `kverse-restart` |
| `Origin permintaan tidak valid` | Alamat yang dibuka beda dengan domain saat instalasi. Jalankan ulang installer dengan domain yang benar |
| `token tunnel tidak valid` | Salin ulang token dari Cloudflare (diawali `eyJ`) |
| Tunnel tidak tersambung | Cek `tunnel.log`, pastikan token masih aktif |
| Domain menampilkan error 502/503 | Pastikan route mengarah ke `http://localhost:8080` dan web jalan |
| Node Offline | Cek `daemon.log`, lalu restart. Gunakan node **lokal** bawaan |
| `sudo: command not found` | Kamu sudah root, hapus `sudo` dari perintah |
| Lupa password admin | Jalankan ulang installer dengan email admin yang sama dan password baru |
| Tampilan belum berubah setelah update | Refresh paksa browser atau hapus cache |

## Batasan

- Server berjalan sebagai proses biasa, jadi isolasinya lebih lemah daripada Docker. **Jangan menyewakan ke orang yang tidak dikenal.**
- Batas CPU tidak diterapkan.
- Di platform container (misalnya Railway), pasang volume agar data tidak hilang saat redeploy.

## Developer

**KENXZOCLOUD**

| | |
|---|---|
| Website | [kenxzocloud.web.id](https://kenxzocloud.web.id) |
| Cloud | [cloud.kenxzo.my.id](https://cloud.kenxzo.my.id) |
| Upload | [upload.kenxzo.biz.id](https://upload.kenxzo.biz.id) |
| Channel | [t.me/kenzoinftesti](https://t.me/kenzoinftesti) |
| Kontak | [t.me/kenzoffcid](https://t.me/kenzoffcid) |
