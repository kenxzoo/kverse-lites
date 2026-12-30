#!/usr/bin/env bash
# Jalankan (ulang) semua layanan, mis. setelah VPS restart.
cd "$(dirname "$(readlink -f "$0")")"; R=$PWD
set -a; . ./.env; set +a
RP=${REDIS_URL#redis://:}; RP=${RP%@*}
service postgresql start
if redis-cli ping 2>/dev/null | grep -q PONG; then redis-cli config set requirepass "$RP" >/dev/null
elif ! REDISCLI_AUTH=$RP redis-cli ping 2>/dev/null | grep -q PONG; then
  echo "requirepass $RP" | redis-server - --daemonize yes --bind 127.0.0.1
fi
for s in kv-web kv-gateway kv-daemon kv-proxy kv-tunnel tunnel; do tmux kill-session -t $s 2>/dev/null; done
E="set -a; . $R/.env; set +a; export HOSTNAME=127.0.0.1"
N=/opt/node22/bin/node
tmux new -d -s kv-web "bash -c '$E; PORT=3000 $N $R/apps/web/.next/standalone/apps/web/server.js 2>&1 | tee $R/web.log'"
tmux new -d -s kv-gateway "bash -c '$E; PORT=4000 $N $R/apps/gateway/dist/index.mjs 2>&1 | tee $R/gateway.log'"
tmux new -d -s kv-proxy "$N $R/proxy.js"
sleep 5
tmux new -d -s kv-daemon "bash -c 'kenverse-daemon 2>&1 | tee $R/daemon.log'"
tmux new -d -s kv-tunnel "bash -c 'set -a; . /etc/kenverse/tunnel.env; exec cloudflared tunnel --no-autoupdate run 2>&1 | tee $R/tunnel.log'"
sleep 5
echo "Status web: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8088/login)"
tail -n 3 daemon.log
