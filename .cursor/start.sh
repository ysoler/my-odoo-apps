#!/usr/bin/env bash
# Per-boot startup for the my-odoo-apps Odoo 8.0 development stack.
#
# Brings up PostgreSQL + Odoo via Docker Compose and ensures the `odoo`
# database exists with the repository's addons installed. Safe to run on every
# boot: it detects an already-running daemon, an existing database, and already
# installed modules, and reconciles them instead of failing.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE="sudo docker compose -f $HERE/docker-compose.yml"
DB_NAME="odoo"
MODULES="zopim_live_chat"

echo "==> Ensuring Docker daemon is running"
if ! sudo docker info >/dev/null 2>&1; then
  sudo nohup dockerd >/tmp/dockerd.log 2>&1 &
  for i in $(seq 1 30); do
    if sudo docker info >/dev/null 2>&1; then break; fi
    sleep 1
  done
fi
sudo docker info >/dev/null

# On the same bridge, container-to-container packets are L2-bridged. In this
# nested VM they get dropped when passed through the iptables FORWARD/DOCKER
# chains, so let bridged traffic bypass netfilter.
echo "==> Relaxing bridge netfilter for intra-bridge traffic"
echo 0 | sudo tee /proc/sys/net/bridge/bridge-nf-call-iptables >/dev/null 2>&1 || true
echo 0 | sudo tee /proc/sys/net/bridge/bridge-nf-call-ip6tables >/dev/null 2>&1 || true

echo "==> Starting PostgreSQL"
$COMPOSE up -d db
echo "==> Waiting for PostgreSQL to become healthy"
for i in $(seq 1 60); do
  if $COMPOSE exec -T db pg_isready -U odoo >/dev/null 2>&1; then break; fi
  sleep 2
done

echo "==> Ensuring database '$DB_NAME' exists"
if ! $COMPOSE exec -T db psql -U odoo -d postgres -tAc \
      "SELECT 1 FROM pg_database WHERE datname='$DB_NAME';" | grep -q 1; then
  $COMPOSE exec -T db psql -U odoo -d postgres \
    -c "CREATE DATABASE $DB_NAME OWNER odoo ENCODING 'unicode' TEMPLATE template0;"
  MODE="-i"
else
  # Database exists: update modules to pick up any addon code changes.
  MODE="-u"
fi

echo "==> Installing/updating modules ($MODULES) with '$MODE'"
$COMPOSE run --rm odoo openerp-server -d "$DB_NAME" $MODE "$MODULES" \
  --stop-after-init --no-xmlrpc

echo "==> Starting Odoo web server"
$COMPOSE up -d odoo

echo "==> Odoo is available on http://localhost:8069 (db: $DB_NAME, login: admin / admin)"
echo "==> start.sh complete"
