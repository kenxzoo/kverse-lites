#!/usr/bin/env bash
# Installer KVERSE Lite (tanpa Docker), Ubuntu 22.04/24.04 x86_64
set -euo pipefail
C=$'\e[1;36m'; G=$'\e[1;32m'; R=$'\e[1;31m'; Y=$'\e[1;33m'; N=$'\e[0m'
LOG=/var/log/kverse-install.log
STEP=0
die(){ echo "${R}[GAGAL]${N} $*" >&2; exit 1; }
say(){ STEP=$((STEP+1)); printf '\n%s━━━ [%d/8] %s ━━━%s\n' "$C" "$STEP" "$*" "$N"; }
ok(){ echo "${G}  ✔ $*${N}"; }
ask(){ printf '\n%s▶ %s%s\n  %s\n' "$Y" "$1" "$N" "$2"; }
banner(){
  printf '%s' "$C"
  cat <<'A'
 _  ____     _______ ____  ____  _____
| |/ /\ \   / / ____|  _ \/ ___|| ____|
| ' /  \ \ / /|  _| | |_) \___ \|  _|
| . \   \ V / | |___|  _ < ___) | |___
|_|\_\   \_/  |_____|_| \_\____/|_____|   LITE INSTALLER
A
  printf '%s' "$N"
}
[[ $EUID -eq 0 ]] || die "jalankan sebagai root"
[[ $(uname -m) == x86_64 ]] || die "hanya x86_64"

REPO_RAW=https://raw.githubusercontent.com/kenxzoo/kverse-lites/main
DIR=/opt/kverse
ENVF=$DIR/.env
SYSTEMD=0; [[ -d /run/systemd/system ]] && SYSTEMD=1

banner
# ── Data dari pemakai ──
ask "1. Domain panel" "Contoh: panel.domainmu.com (tanpa https://)"
read -rp "  > " DOMAIN
DOMAIN=${DOMAIN// /}; DOMAIN=${DOMAIN,,}
[[ $DOMAIN =~ ^([a-z0-9-]+\.)+[a-z]{2,}$ ]] || die "domain tidak valid"
ask "2. Email admin" "Dipakai untuk login"
read -rp "  > " EMAIL
EMAIL=${EMAIL,,}
[[ $EMAIL =~ ^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$ ]] || die "email tidak valid"
ask "3. Username admin" "3-32 karakter: huruf, angka, _ . -"
read -rp "  > " ADMIN
[[ $ADMIN =~ ^[A-Za-z0-9_.-]{3,32}$ ]] || die "username tidak valid"
ask "4. Password admin" "Minimal 12 karakter. Ketikan tidak ditampilkan."
read -rsp "  > " PASS; echo
[[ ${#PASS} -ge 12 ]] || die "password minimal 12 karakter"
ask "5. Token Cloudflare Tunnel" "Cloudflare > Networking > Tunnels > buat tunnel. Tempel token/perintahnya. Disembunyikan."
read -rsp "  > " TOKEN; echo
TOKEN=${TOKEN%"${TOKEN##*[![:space:]]}"}; TOKEN=${TOKEN##* }
[[ $TOKEN =~ ^eyJ[A-Za-z0-9+/=_-]{20,}$ ]] || die "token tunnel tidak valid (diawali eyJ)"
ok "token diterima (${#TOKEN} karakter)"
exec > >(tee -a "$LOG") 2>&1

# ── Kebutuhan ──
say "Memasang kebutuhan sistem"
export DEBIAN_FRONTEND=noninteractive PRISMA_HIDE_UPDATE_MESSAGE=1
apt-get update
apt-get install -y apt-utils
apt-get install -y curl ca-certificates openssl argon2 postgresql redis-server caddy psmisc git jq unzip xz-utils
say "Memasang Node.js dan cloudflared"
if ! command -v node >/dev/null || (( $(node -p 'process.versions.node.split(".")[0]') < 20 )); then
  curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
  apt-get install -y nodejs
fi
ok "Node $(node -v)"
if ! command -v cloudflared >/dev/null; then
  curl -fL --progress-bar https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64.deb -o /tmp/cloudflared.deb
  dpkg -i /tmp/cloudflared.deb
fi
ok "$(cloudflared --version)"

# Node.js untuk server milik user (dipakai daemon dari /opt/nodeNN)
for v in 20 22 24; do
  [[ -x /opt/node$v/bin/node ]] && continue
  f=$(curl -fsSL https://nodejs.org/dist/latest-v$v.x/SHASUMS256.txt | grep -o "node-v[0-9.]*-linux-x64.tar.gz")
  mkdir -p /opt/node$v
  curl -fL --progress-bar https://nodejs.org/dist/latest-v$v.x/$f | tar xz -C /opt/node$v --strip-components=1
  ok "Node $v untuk server user"
done

# ── Paket panel ──
say "Mengunduh paket panel"
mkdir -p $DIR/app $DIR/db
curl -fL --progress-bar "$REPO_RAW/prebuilt/kverse.tar.gz?t=$(date +%s)" -o $DIR/kverse.tar.gz
rm -rf $DIR/app && mkdir -p $DIR/app
tar -xzf $DIR/kverse.tar.gz -C $DIR/app
ok "$(find $DIR/app -type f | wc -l) file diekstrak"

# Perbaikan tombol bahasa/tema tertutup form di HP (nama CSS diganti agar cache ikut baru)
NEXT=$(dirname "$(find $DIR/app/apps/web -type d -path '*/.next/static' | head -1)")
for css in "$NEXT"/static/css/*.css; do
  [[ -f $css ]] || continue
  old=$(basename "$css" .css)
  echo '.absolute.right-4.top-4.z-10{z-index:50}' >> "$css"
  mv "$css" "${css%.css}-kv1.css"
  grep -rlF "$old.css" "$NEXT" | xargs -r sed -i "s/$old\.css/$old-kv1.css/g"
done
ok "tombol bahasa & tema diperbaiki"

# ── Secret (dipakai ulang kalau sudah ada) ──
if [[ ! -f $ENVF ]]; then
  ( umask 077; cat > $ENVF <<E
DB_PASSWORD=$(openssl rand -hex 24)
AUTH_SECRET=$(openssl rand -hex 32)
ENCRYPTION_KEY=$(openssl rand -hex 32)
WS_JWT_SECRET=$(openssl rand -hex 32)
E
  )
fi
grep -q '^REDIS_PASSWORD=' $ENVF || echo "REDIS_PASSWORD=$(openssl rand -hex 24)" >> $ENVF
get(){ grep "^$1=" $ENVF | cut -d= -f2-; }
DBPW=$(get DB_PASSWORD)

# ── Database ──
say "Menyiapkan database"
if (( SYSTEMD )); then
  systemctl enable --now postgresql redis-server >/dev/null
else
  service postgresql start >/dev/null; service redis-server start >/dev/null
fi
RPW=$(grep '^REDIS_PASSWORD=' $ENVF | cut -d= -f2)
sed -i '/^requirepass /d' /etc/redis/redis.conf
echo "requirepass $RPW" >> /etc/redis/redis.conf
if (( SYSTEMD )); then systemctl restart redis-server; else service redis-server restart >/dev/null; fi
pg(){ (cd /tmp && runuser -u postgres -- psql -v ON_ERROR_STOP=1 -qtA "$@"); }
for _ in {1..30}; do pg -c 'select 1' >/dev/null 2>&1 && break; sleep 1; done
[[ -n $(pg -c "select 1 from pg_roles where rolname='kverse'") ]] || pg -c "create role kverse login"
pg <<< "alter role kverse password '$DBPW'"
[[ -n $(pg -c "select 1 from pg_database where datname='kverse'") ]] || pg -c "create database kverse owner kverse"
export DATABASE_URL=postgresql://kverse:$DBPW@127.0.0.1:5432/kverse

SCHEMA=$(find $DIR/app/apps/web/.next/standalone -path '*/.prisma/client/schema.prisma' | head -1)
[[ -n $SCHEMA ]] || die "schema.prisma tidak ada di paket"
cp "$SCHEMA" $DIR/db/schema.prisma
(cd $DIR/db && npm install --no-save --no-audit --no-fund --loglevel=error prisma@5.22.0 @prisma/client@5.22.0 >/dev/null \
  && ./node_modules/.bin/prisma db push --schema schema.prisma --skip-generate >/dev/null)
# Engine query tidak ikut di paket, salin dari Prisma CLI
LIB=$(find $DIR/db/node_modules -name 'libquery_engine-debian-openssl-3*.so.node' | head -1)
[[ -n $LIB ]] || die "engine Prisma gagal diunduh"
cp "$LIB" "$(dirname "$SCHEMA")/"

# ── Admin ──
ok "tabel database siap"
say "Membuat akun admin"
HASH=$(printf '%s' "$PASS" | argon2 "$(openssl rand -hex 16)" -id -t 3 -m 16 -p 1 -l 32 -e)
pg -d kverse -v e="$EMAIL" -v u="$ADMIN" <<'SQL'
update "User" set email=:'e' where username=:'u' and not exists (select 1 from "User" where email=:'e');
SQL
pg -d kverse -v e="$EMAIL" -v u="$ADMIN" -v h="$HASH" <<'SQL'
insert into "User"(id,email,username,"passwordHash",role,"updatedAt")
values (gen_random_uuid(), :'e', :'u', :'h', 'ADMIN', now())
on conflict (email) do update set "passwordHash"=excluded."passwordHash", role='ADMIN', "updatedAt"=now();
SQL
unset PASS HASH

sed -i '/^\(APP_URL\|DATABASE_URL\|REDIS_URL\|NODE_ENV\|TRUST_PROXY_HOPS\|TUNNEL_TOKEN\|DAEMON_BIN_DIR\)=/d' $ENVF
cat >> $ENVF <<E
APP_URL=https://$DOMAIN
DATABASE_URL=$DATABASE_URL
REDIS_URL=redis://:$RPW@127.0.0.1:6379
NODE_ENV=production
TRUST_PROXY_HOPS=1
TUNNEL_TOKEN=$TOKEN
DAEMON_BIN_DIR=$DIR/daemon-bin
E

# ── Proxy ──
cat > $DIR/Caddyfile <<C
:8080 {
  bind 127.0.0.1
  handle /ws/* {
    reverse_proxy 127.0.0.1:4000
  }
  handle {
    reverse_proxy 127.0.0.1:3000
  }
}
C

WEB=$(dirname "$(find $DIR/app/apps/web/.next/standalone -name server.js -not -path '*/node_modules/*' | head -1)")
NODE=$(command -v node)
cat > $DIR/run-web.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
export PORT=3000 HOSTNAME=127.0.0.1
cd $WEB && exec $NODE server.js
R
cat > $DIR/run-gateway.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
export PORT=4000
exec $NODE $DIR/app/apps/gateway/dist/index.mjs
R
cat > $DIR/run-daemon.sh <<R
#!/bin/sh
exec /usr/local/bin/kenverse-daemon
R
cat > $DIR/run-tunnel.sh <<R
#!/bin/sh
set -a; . $ENVF; set +a
exec $(command -v cloudflared) tunnel --no-autoupdate run
R
chmod 700 $DIR/run-*.sh

# ── Jalankan ──
ok "admin $ADMIN siap"
say "Menyiapkan egg, node lokal, dan daemon"
install -m 755 $DIR/app/bin/kenverse-daemon /usr/local/bin/kenverse-daemon
install -D -m 755 $DIR/app/bin/kenverse-daemon $DIR/daemon-bin/kenverse-daemon-linux-amd64
(cd $DIR/db && ./node_modules/.bin/prisma generate --schema schema.prisma >/dev/null)
cat > $DIR/db/seed.mjs <<'KVSEED'
// Mengisi lokasi default dan egg bawaan. Idempoten: yang sudah ada tidak diubah.
import { PrismaClient } from "@prisma/client";

const prisma = new PrismaClient();

const eggs = [
  {
    name: "Node.js (Bot WhatsApp)",
    description: "Bot WhatsApp / aplikasi Node.js. Unggah file lewat tab File atau isi GIT_REPO.",
    dockerImage: "node:22",
    startup: "if [ \"$AUTO_UPDATE\" = \"1\" ] && [ -d .git ]; then if command -v git >/dev/null 2>&1; then git pull; else echo 'AUTO_UPDATE dilewati: image ini tidak punya git'; fi; fi; if [ -n \"$NODE_PACKAGES\" ]; then npm install $NODE_PACKAGES; fi; if [ -n \"$UNNODE_PACKAGES\" ]; then npm uninstall $UNNODE_PACKAGES; fi; if [ -f package.json ]; then npm install --no-audit --no-fund; fi; if [ -n \"$CUSTOM_ENVIRONMENT_VARIABLES\" ]; then IFS=';'; set -f; for line in $CUSTOM_ENVIRONMENT_VARIABLES; do line=$(printf '%s' \"$line\" | sed 's/^ *//;s/ *$//'); if [ -n \"$line\" ]; then export \"$line\"; fi; done; set +f; unset IFS; fi; exec ${CMD_RUN:-npm start}",
    stopType: "SIGNAL",
    stopValue: "SIGTERM",
    startupDoneRegex: null,
    installImage: "alpine:3.20",
    installScript: [
      "set -e",
      "cd /mnt/server",
      "if [ -n \"$GIT_REPO\" ] && [ ! -d .git ]; then",
      "  apk add --no-cache git >/dev/null",
      "  if [ -n \"$GIT_BRANCH\" ]; then git clone --depth 1 --branch \"$GIT_BRANCH\" -- \"$GIT_REPO\" /tmp/repo; else git clone --depth 1 -- \"$GIT_REPO\" /tmp/repo; fi",
      "  cp -a /tmp/repo/. /mnt/server/",
      "fi",
      "if [ ! -f package.json ] && [ -z \"$GIT_REPO\" ]; then",
      "  echo '{\"name\":\"kenverse-bot\",\"version\":\"1.0.0\",\"private\":true,\"main\":\"index.js\",\"scripts\":{\"start\":\"node index.js\"}}' > package.json",
      "  if [ ! -f index.js ]; then echo \"console.log('Halo dari kenverse! Unggah bot kamu lewat tab File.'); setInterval(() => {}, 1 << 30);\" > index.js; fi",
      "fi",
      "echo 'Instalasi selesai.'",
    ].join("\n"),
    fileDenylist: [],
    variables: [
      { name: "Perintah start", description: "Sama seperti CMD_RUN di Pterodactyl. Default npm start (menjalankan script start di package.json).", envKey: "CMD_RUN", defaultValue: "npm start", rules: { type: "string", required: true, regex: "^[A-Za-z0-9 _./:=@-]{1,200}$" }, userViewable: true, userEditable: true },
      { name: "Auto update (git pull)", description: "1 = git pull setiap start. Butuh folder .git dan git; image ini tidak punya git, jadi hanya menampilkan pesan.", envKey: "AUTO_UPDATE", defaultValue: "0", rules: { type: "enum", required: true, options: ["0", "1"] }, userViewable: true, userEditable: true },
      { name: "Paket npm tambahan", description: "Dipasang (npm install) setiap start. Contoh: axios discord.js", envKey: "NODE_PACKAGES", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9@._/ :=^~+-]{1,500}$" }, userViewable: true, userEditable: true },
      { name: "Paket npm dihapus", description: "Dihapus (npm uninstall) setiap start. Contoh: axios", envKey: "UNNODE_PACKAGES", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9@._/ :=^~+-]{1,500}$" }, userViewable: true, userEditable: true },
      { name: "Variabel environment", description: "Format KEY=nilai dipisah titik koma, contoh: BOT_TOKEN=abc;OWNER_ID=123", envKey: "CUSTOM_ENVIRONMENT_VARIABLES", defaultValue: "", rules: { type: "string", required: false, regex: "^[\\x20-\\x7E]{1,4000}$" }, userViewable: true, userEditable: true },
      { name: "Repo Git (opsional)", description: "URL https untuk di-clone saat instalasi", envKey: "GIT_REPO", defaultValue: "", rules: { type: "string", required: false, regex: "^https://[A-Za-z0-9._/@:-]{3,200}$" }, userViewable: true, userEditable: false },
      { name: "Branch Git (opsional)", description: null, envKey: "GIT_BRANCH", defaultValue: "", rules: { type: "string", required: false, regex: "^[A-Za-z0-9._/-]{1,64}$" }, userViewable: true, userEditable: false },
    ],
  },
  {
    name: "Minecraft Java (Vanilla)",
    description: "Server Minecraft Java resmi dari Mojang. Versi bisa diatur lewat MC_VERSION.",
    dockerImage: "eclipse-temurin:21-jre",
    startup: "java -Xms128M -Xmx$((SERVER_MEMORY * 85 / 100))M -jar {{JARFILE}} --nogui --port {{SERVER_PORT}}",
    stopType: "COMMAND",
    stopValue: "stop",
    startupDoneRegex: "\\]: Done \\(",
    installImage: "alpine:3.20",
    installScript: [
      "set -e",
      "apk add --no-cache curl jq >/dev/null",
      "cd /mnt/server",
      "if [ \"$EULA\" != \"TRUE\" ]; then echo 'EULA harus TRUE untuk melanjutkan.'; exit 1; fi",
      "M=$(curl -fsSL https://piston-meta.mojang.com/mc/game/version_manifest_v2.json)",
      "V=\"$MC_VERSION\"",
      "if [ \"$V\" = \"latest\" ]; then V=$(echo \"$M\" | jq -r '.latest.release'); fi",
      "U=$(echo \"$M\" | jq -r --arg v \"$V\" '.versions[] | select(.id==$v) | .url')",
      "if [ -z \"$U\" ]; then echo \"Versi $V tidak ditemukan\"; exit 1; fi",
      "J=$(curl -fsSL \"$U\" | jq -r '.downloads.server.url')",
      "echo \"Mengunduh server Minecraft $V ...\"",
      "curl -fsSL -o \"$JARFILE\" \"$J\"",
      "echo 'eula=true' > eula.txt",
      "echo 'Instalasi selesai.'",
    ].join("\n"),
    fileDenylist: [],
    variables: [
      { name: "Versi Minecraft", description: "latest atau nomor versi, mis. 1.21.4", envKey: "MC_VERSION", defaultValue: "latest", rules: { type: "string", required: true, regex: "^(latest|[0-9]+\\.[0-9]+(\\.[0-9]+)?)$" }, userViewable: true, userEditable: false },
      { name: "File server", description: null, envKey: "JARFILE", defaultValue: "server.jar", rules: { type: "string", required: true, regex: "^[a-zA-Z0-9_.-]{1,64}$" }, userViewable: true, userEditable: false },
      { name: "Setujui EULA Minecraft", description: "TRUE berarti kamu menyetujui EULA Mojang", envKey: "EULA", defaultValue: "TRUE", rules: { type: "enum", required: true, options: ["TRUE", "FALSE"] }, userViewable: true, userEditable: false },
    ],
  },
];

try {
  if ((await prisma.location.count()) === 0) {
    await prisma.location.create({ data: { short: "id-1", description: "Indonesia (default)" } });
    console.log("[seed] lokasi default id-1 dibuat");
  }
  const nestFor = async (name) => {
    const nest = await prisma.nest.upsert({
      where: { name },
      update: {},
      create: { name, description: name === "Minecraft" ? "Server Minecraft" : "Bot dan aplikasi Node.js", author: "kenverse" },
    });
    return nest.id;
  };
  for (const { variables, ...egg } of eggs) {
    const nestId = await nestFor(egg.name.includes("Minecraft") ? "Minecraft" : "Bot WhatsApp");
    if (await prisma.egg.findUnique({ where: { name: egg.name } })) {
      await prisma.egg.updateMany({ where: { name: egg.name, nestId: null }, data: { nestId } });
      console.log(`[seed] egg "${egg.name}" sudah ada, dilewati`);
      continue;
    }
    await prisma.egg.create({ data: { ...egg, nestId, author: "kenverse", variables: { create: variables } } });
    console.log(`[seed] egg "${egg.name}" dibuat`);
  }
} finally {
  await prisma.$disconnect();
}
KVSEED
cat > $DIR/db/local-node.mjs <<'KVNODE'
import { PrismaClient } from "@prisma/client";
import { randomBytes, createHash } from "node:crypto";
import { writeFileSync } from "node:fs";
import os from "node:os";
const db = new PrismaClient();
const id = randomBytes(16).toString("hex"), secret = randomBytes(32).toString("base64url");
const auth = { tokenId: id, tokenHash: createHash("sha256").update(secret).digest("hex") };
const loc = await db.location.findFirst();
const node = await db.node.upsert({ where: { name: "lokal" }, update: auth,
  create: { name: "lokal", locationId: loc.id, memoryMb: Math.floor(os.totalmem() / 1048576), diskMb: 10240, ...auth } });
await db.allocation.createMany({ skipDuplicates: true,
  data: Array.from({ length: 10 }, (_, i) => ({ nodeId: node.id, ip: "0.0.0.0", port: 25565 + i })) });
writeFileSync("/etc/kenverse/daemon.json", JSON.stringify({ panelUrl: "http://127.0.0.1:4000", token: `${id}.${secret}`, dataDir: "/var/lib/kenverse" }), { mode: 0o600 });
await db.$disconnect();
KVNODE
mkdir -p /etc/kenverse /var/lib/kenverse; chmod 700 /etc/kenverse; chmod 755 /var/lib/kenverse
(cd $DIR/db && node seed.mjs && node local-node.mjs)
ok "egg dan node 'lokal' siap"

say "Menjalankan panel"
# Matikan proses lama (Next.js mengganti nama prosesnya, jadi dicari lewat port)
stop_old(){
  (( SYSTEMD )) && systemctl stop kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy 2>/dev/null || true
  pkill -f $DIR/loop.sh || true
  pkill -f 'cloudflared tunnel --no-autoupdate run' || true
  pkill -x caddy || true
  pkill -x kenverse-daemon || true
  fuser -k 3000/tcp 4000/tcp 8080/tcp >/dev/null 2>&1 || true
  sleep 2
}
stop_old
: > $DIR/tunnel.log; : > $DIR/daemon.log
if (( SYSTEMD )); then
  for s in web gateway daemon tunnel; do
    cat > /etc/systemd/system/kverse-$s.service <<U
[Unit]
After=network.target postgresql.service redis-server.service
[Service]
ExecStart=$DIR/run-$s.sh
Restart=always
[Install]
WantedBy=multi-user.target
U
  done
  cp $DIR/Caddyfile /etc/caddy/Caddyfile
  systemctl daemon-reload
  systemctl enable kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy >/dev/null 2>&1
  systemctl restart kverse-web kverse-gateway kverse-daemon kverse-tunnel caddy
else
  cat > $DIR/start.sh <<S
#!/bin/bash
# Jalankan ulang panel (server tanpa systemd)
service postgresql start; service redis-server start
pkill -f $DIR/loop.sh; pkill -f 'cloudflared tunnel --no-autoupdate run'; pkill -x caddy; pkill -x kenverse-daemon
fuser -k 3000/tcp 4000/tcp 8080/tcp >/dev/null 2>&1; sleep 2
for s in web gateway daemon tunnel; do setsid nohup $DIR/loop.sh \$s >>$DIR/\$s.log 2>&1 </dev/null & done
setsid nohup caddy run --adapter caddyfile --config $DIR/Caddyfile >>$DIR/caddy.log 2>&1 </dev/null &
S
  cat > $DIR/loop.sh <<L
#!/bin/sh
while true; do $DIR/run-\$1.sh; sleep 3; done
L
  chmod 700 $DIR/start.sh $DIR/loop.sh
  $DIR/start.sh
  ln -sf $DIR/start.sh /usr/local/bin/kverse-restart
fi

# ── Verifikasi ──
say "Mengecek hasil"
for i in {1..60}; do curl -fs -o /dev/null http://127.0.0.1:8080/login && break; printf '.'; sleep 1; done; echo
curl -fs -o /dev/null http://127.0.0.1:8080/login || die "web belum jalan. Cek $DIR/web.log"
ok "web jalan"
RES=$(curl -s -X POST http://127.0.0.1:8080/api/auth/login -H "Origin: https://$DOMAIN" -H 'Content-Type: application/json' -d '{}')
[[ $RES != *bad_origin* ]] || die "web masih memakai domain lama. Restart server lalu ulangi installer."
ok "domain panel cocok"
TUN=0
for i in {1..30}; do
  if (( SYSTEMD )); then LINES=$(journalctl -u kverse-tunnel -n 50 --no-pager); else LINES=$(cat $DIR/tunnel.log); fi
  [[ $LINES == *"Registered tunnel connection"* ]] && { TUN=1; break; }
  sleep 1
done
(( TUN )) && ok "tunnel tersambung" || echo "${R}  ✘ tunnel belum tersambung, cek token. Log: $DIR/tunnel.log${N}"

sleep 5
if (( SYSTEMD )); then systemctl is-active -q kverse-daemon; else pgrep -x kenverse-daemon >/dev/null; fi \
  && ok "daemon jalan (cek status node di panel)" || echo "${R}  ✘ daemon mati. Log: $DIR/daemon.log${N}"

printf '\n%s══════════════ INSTALASI SELESAI ══════════════%s\n' "$G" "$N"
cat <<E

LANGKAH TERAKHIR (sekali saja, di Cloudflare):
  Networking > Tunnels > tunnel kamu > Routes > Add route > Published application
    Hostname : $DOMAIN
    Service  : http://localhost:8080

LOGIN
  Alamat   : https://$DOMAIN
  Username : $ADMIN  (atau $EMAIL)
  Password : ******** (SENSORED)

PERINTAH BERGUNA
E
if (( SYSTEMD )); then
  echo "  Restart : systemctl restart kverse-web kverse-gateway kverse-daemon kverse-tunnel"
  echo "  Log     : journalctl -u kverse-web -f"
else
  echo "  Restart : kverse-restart   (wajib setelah server di-restart)"
  echo "  Log     : tail -f $DIR/web.log $DIR/tunnel.log"
fi
echo "  Log instalasi : $LOG"
