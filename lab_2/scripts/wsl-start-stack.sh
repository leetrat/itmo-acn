#!/bin/sh
# Старт стенда ЛР 1 внутри rootless Docker в WSL2.
set -eu

UID_N=$(id -u)
HOME_DIR="$HOME"
RUNTIME_DIR="$HOME_DIR/.local/run/user/$UID_N"
DOCKER_DIR="$HOME_DIR/.local/docker"
export XDG_RUNTIME_DIR="$RUNTIME_DIR"
export PATH="$DOCKER_DIR:$HOME_DIR/.local/bin:$PATH"
export DOCKER_HOST="unix://$RUNTIME_DIR/docker.sock"

mkdir -p "$HOME_DIR/.docker/cli-plugins"
if [ ! -x "$HOME_DIR/.docker/cli-plugins/docker-compose" ]; then
  echo "[1/3] docker compose plugin"
  curl -fsSL \
    https://github.com/docker/compose/releases/download/v5.8.0/docker-compose-linux-x86_64 \
    -o "$HOME_DIR/.docker/cli-plugins/docker-compose"
  chmod +x "$HOME_DIR/.docker/cli-plugins/docker-compose"
fi

echo "[2/3] sync project files into WSL"
SRC=/mnt/c/Users/zalof/Projects/Programming/itmo-acn/lab_2
mkdir -p "$HOME_DIR/itmo-acn/lab_2"
cp "$SRC/docker-compose.yml" "$SRC/promtail_config.yml" "$SRC/template.yml" "$HOME_DIR/itmo-acn/lab_2/"
cd "$HOME_DIR/itmo-acn/lab_2"

echo "[3/3] pull & up"
docker compose pull
docker compose up -d --remove-orphans
docker compose ps
