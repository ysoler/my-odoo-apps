#!/usr/bin/env bash
# Idempotent environment bootstrap for the my-odoo-apps repository.
#
# This repository contains Odoo 8.0 addons (Python 2.7). Rather than build a
# legacy Python 2.7 + PostgreSQL 9 toolchain from scratch on Ubuntu 24.04, the
# development environment runs the official `odoo:8.0` image alongside
# `postgres:9.6` via Docker Compose. This script installs Docker and pre-pulls
# the images so they are baked into the environment snapshot; per-boot service
# startup lives in start.sh.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Installing Docker engine and Compose plugin (if missing)"
if ! command -v docker >/dev/null 2>&1; then
  sudo apt-get update -y
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    docker.io docker-compose-v2 fuse-overlayfs
fi

echo "==> Configuring Docker daemon for the nested-container VM"
sudo mkdir -p /etc/docker
# fuse-overlayfs works without a privileged host kernel overlay mount, which is
# required inside the Cloud Agent VM.
echo '{"storage-driver":"fuse-overlayfs","iptables":true}' | sudo tee /etc/docker/daemon.json >/dev/null

echo "==> Starting Docker daemon (temporary, for image pulls)"
if ! sudo docker info >/dev/null 2>&1; then
  sudo nohup dockerd >/tmp/dockerd-install.log 2>&1 &
  for i in $(seq 1 30); do
    if sudo docker info >/dev/null 2>&1; then break; fi
    sleep 1
  done
fi
sudo docker info >/dev/null

echo "==> Pre-pulling images so they are captured in the snapshot"
sudo docker pull postgres:9.6
sudo docker pull odoo:8.0

echo "==> Pre-creating named volumes"
sudo docker compose -f "$HERE/docker-compose.yml" create >/dev/null 2>&1 || true

echo "==> install.sh complete"
