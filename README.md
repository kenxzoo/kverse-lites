# kverse (tanpa Docker)

Panel server bot dan game. Server berjalan sebagai proses biasa di VPS yang sama.

## Pasang
Ubuntu 24.04 x86_64, akses root, RAM minimal 1 GB, dan token Cloudflare Tunnel.

```bash
apt update && apt install -y git
git clone https://github.com/kenxzoo/kverse-lites.git && cd kverse-lites
bash install.sh
```

Setelah selesai, buat satu route di tunnel: `domainmu` (path kosong) ke `http://localhost:8088`.

## Setelah VPS restart
`bash jalankan.sh`

## Batasan
- Batas CPU tidak diterapkan, dan isolasi lebih lemah dari Docker. Jangan menyewakan ke orang tak dikenal.
- `prebuilt/kverse.tar.gz` adalah hasil build. Jika kode web, gateway, atau daemon diubah, arsip ini harus dibuild ulang.
