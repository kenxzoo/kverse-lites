# kverse-lites (tanpa Docker)

Panel server bot dan game. Server berjalan sebagai proses biasa di VPS yang sama.

![Tampilan kverse-lites](Screenshot%20from%202026-12-27%2001-20-24.png)

## Pasang
Ubuntu 24.04 x86_64, akses root, RAM minimal 1 GB, dan token Cloudflare Tunnel.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kenxzoo/kverse-lites/main/get.sh)
```

Setelah selesai, buat satu route di tunnel: `domainmu` (path kosong) ke `http://localhost:8088`.

## Setelah VPS restart
`bash /opt/kverse-lites/jalankan.sh`

## Batasan
- Batas CPU tidak diterapkan, dan isolasi lebih lemah dari Docker. Jangan menyewakan ke orang tak dikenal.
- `prebuilt/kverse.tar.gz` adalah hasil build. Jika kode web, gateway, atau daemon diubah, arsip ini harus dibuild ulang.
