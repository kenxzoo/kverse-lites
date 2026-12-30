#!/usr/bin/env bash
# Installer kverse tanpa Docker/systemd (Ubuntu 24.04, x86_64).  Pakai: bash install.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
step(){ echo; echo "==> [$1] $2"; }
die(){ echo "GAGAL: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "jalankan sebagai root"
[ "$(uname -m)" = x86_64 ] || die "hanya mendukung x86_64"

step 1/7 "Konfigurasi"
OLD_DOMAIN=$(sed -n 's|^APP_URL=https://||p' .env 2>/dev/null || true)
read -rp "Domain panel (mis. panel.contoh.com) [${OLD_DOMAIN}]: " DOMAIN
DOMAIN=${DOMAIN:-$OLD_DOMAIN}
[[ $DOMAIN =~ ^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die "domain tidak valid (tanpa https://)"
mkdir -p /etc/kenverse; chmod 700 /etc/kenverse
if [ -s /etc/kenverse/tunnel.env ]; then
  echo "Token tunnel tersimpan dipakai lagi (hapus /etc/kenverse/tunnel.env untuk mengganti)."
else
  read -rsp "Token Cloudflare Tunnel (eyJ..., tidak tampil): " TOKEN; echo
  TOKEN=${TOKEN##* }
  [[ $TOKEN =~ ^eyJ[A-Za-z0-9_=-]{50,}$ ]] || die "token tidak valid"
  (umask 077; echo "TUNNEL_TOKEN=$TOKEN" > /etc/kenverse/tunnel.env)
fi

step 2/7 "Paket sistem"
apt-get update -q
apt-get install -yq postgresql redis-server tmux git curl jq openssl ca-certificates

step 3/7 "Node.js 20/22/24 dan cloudflared"
for v in 20 22 24; do
  [ -x /opt/node$v/bin/node ] && continue
  f=$(curl -fsS https://nodejs.org/dist/latest-v$v.x/SHASUMS256.txt | grep -o "node-v[0-9.]*-linux-x64.tar.gz")
  mkdir -p /opt/node$v; curl -fsS https://nodejs.org/dist/latest-v$v.x/$f | tar xz -C /opt/node$v --strip-components=1
done
export PATH=/opt/node22/bin:$PATH
if [ ! -x /usr/local/bin/cloudflared ]; then
  curl -fsSL -o /tmp/cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
  install -m 755 /tmp/cloudflared /usr/local/bin/cloudflared
fi

step 4/7 "Database"
[ -f .env ] || (umask 077; cat > .env <<E
NODE_ENV=production
APP_URL=https://$DOMAIN
DATABASE_URL=postgresql://kenverse:$(openssl rand -hex 16)@127.0.0.1:5432/kenverse
REDIS_URL=redis://127.0.0.1:6379
AUTH_SECRET=$(openssl rand -hex 32)
ENCRYPTION_KEY=$(openssl rand -hex 32)
WS_JWT_SECRET=$(openssl rand -hex 32)
TRUST_PROXY_HOPS=1
E
)
sed -i "s|^APP_URL=.*|APP_URL=https://$DOMAIN|" .env
# Redis wajib berpassword: proses server pelanggan bisa mengakses localhost
grep -q '^REDIS_URL=redis://:' .env || sed -i "s|^REDIS_URL=.*|REDIS_URL=redis://:$(openssl rand -hex 24)@127.0.0.1:6379|" .env
chmod 600 .env; set -a; . ./.env; set +a
service postgresql start
P=${DATABASE_URL#*kenverse:}; P=${P%@*}
su postgres -c "psql -tAc \"select 1 from pg_roles where rolname='kenverse'\"" | grep -q 1 || su postgres -c "psql -qc \"create user kenverse\""
echo "alter user kenverse password '$P';" | su postgres -c "psql -q"
su postgres -c "psql -tAc \"select 1 from pg_database where datname='kenverse'\"" | grep -q 1 || su postgres -c "createdb -O kenverse kenverse"

step 5/7 "Dependensi dan hasil build"
NODE_ENV=development npm install --no-audit --no-fund
npx prisma generate --schema packages/db/prisma/schema.prisma
npx prisma db push --schema packages/db/prisma/schema.prisma --skip-generate
tar xzf prebuilt/kverse.tar.gz
M=apps/web/.next/standalone/node_modules
rm -rf $M/.prisma $M/@prisma/client; mkdir -p $M/@prisma
cp -r node_modules/.prisma $M/; cp -r node_modules/@prisma/client $M/@prisma/
install -m 755 bin/kenverse-daemon /usr/local/bin/kenverse-daemon

step 6/7 "Akun admin, egg, dan agen lokal"
cp apps/web/scripts/*.mjs packages/db/
while true; do
  read -rp "Email admin: " KENVERSE_ADMIN_EMAIL
  read -rp "Username admin: " KENVERSE_ADMIN_USER
  read -rsp "Password admin (min 12 karakter): " KENVERSE_ADMIN_PASSWORD; echo
  export KENVERSE_ADMIN_EMAIL KENVERSE_ADMIN_USER KENVERSE_ADMIN_PASSWORD
  rc=0; node packages/db/create-admin.mjs || rc=$?
  case $rc in 0|10) break;; 2) echo "Coba lagi.";; *) die "gagal membuat admin";; esac
done
unset KENVERSE_ADMIN_PASSWORD
node packages/db/seed.mjs
cat > packages/db/local-node.mjs <<'J'
import { PrismaClient } from "@prisma/client";
import { randomBytes, createHash } from "node:crypto";
import { writeFileSync } from "node:fs";
const db = new PrismaClient();
const id = randomBytes(16).toString("hex"), secret = randomBytes(32).toString("base64url");
const auth = { tokenId: id, tokenHash: createHash("sha256").update(secret).digest("hex") };
const loc = await db.location.findFirst();
const node = await db.node.upsert({ where: { name: "lokal" }, update: auth,
  create: { name: "lokal", locationId: loc.id, memoryMb: 4096, diskMb: 10240, ...auth } });
await db.allocation.createMany({ skipDuplicates: true,
  data: Array.from({ length: 10 }, (_, i) => ({ nodeId: node.id, ip: "0.0.0.0", port: 25565 + i })) });
writeFileSync("/etc/kenverse/daemon.json", JSON.stringify({ panelUrl: "http://127.0.0.1:4000", token: `${id}.${secret}`, dataDir: "/var/lib/kenverse" }), { mode: 0o600 });
await db.$disconnect();
J
node packages/db/local-node.mjs
mkdir -p /var/lib/kenverse; chmod 755 /var/lib/kenverse

step 7/7 "Menjalankan layanan"
bash jalankan.sh
echo
echo "Di Cloudflare buat SATU route: $DOMAIN (path kosong) -> http://localhost:8088"
echo "Lalu buka https://$DOMAIN"
