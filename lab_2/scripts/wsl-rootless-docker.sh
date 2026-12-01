#!/bin/sh
# Rootless Docker inside WSL2 (Arch) - no sudo required.
# Downloads static binaries into $HOME/.local, starts dockerd-rootless.
set -eu

HOME_DIR="$HOME"
BIN_DIR="$HOME_DIR/.local/bin"
DOCKER_DIR="$HOME_DIR/.local/docker"
RUNTIME_DIR="$HOME_DIR/.local/run/user/$(id -u)"
DATA_DIR="$HOME_DIR/.local/share/docker"
EXEC_DIR="$HOME_DIR/.local/state/docker"
LOG="$HOME_DIR/.local/docker-rootless.log"

mkdir -p "$BIN_DIR" "$DOCKER_DIR" "$RUNTIME_DIR" "$DATA_DIR" "$EXEC_DIR"
chmod 700 "$RUNTIME_DIR"

fetch() { # url dest
  if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
  else python3 -c "import sys,urllib.request; urllib.request.urlretrieve(sys.argv[1],sys.argv[2])" "$1" "$2"
  fi
}

echo "[1/4] Docker static binaries"
TMP=$(mktemp -d)
if [ ! -x "$DOCKER_DIR/dockerd" ]; then
  fetch https://download.docker.com/linux/static/stable/x86_64/docker-29.10.0.tgz "$TMP/docker.tgz"
  tar xzf "$TMP/docker.tgz" -C "$TMP"
  cp "$TMP"/docker/* "$DOCKER_DIR"/
fi
chmod +x "$DOCKER_DIR"/*

echo "[2/4] slirp4netns + fuse-overlayfs + rootlesskit"
if [ ! -x "$BIN_DIR/slirp4netns" ]; then
  fetch https://github.com/rootless-containers/slirp4netns/releases/download/v1.3.7/slirp4netns-x86_64 "$BIN_DIR/slirp4netns"
fi
if [ ! -x "$BIN_DIR/fuse-overlayfs" ]; then
  fetch https://github.com/containers/fuse-overlayfs/releases/download/v1.18/fuse-overlayfs-x86_64 "$BIN_DIR/fuse-overlayfs"
fi
if [ ! -x "$BIN_DIR/rootlesskit" ]; then
  fetch https://github.com/rootless-containers/rootlesskit/releases/download/v3.3.0/rootlesskit-x86_64.tar.gz "$TMP/rootlesskit.tgz"
  tar xzf "$TMP/rootlesskit.tgz" -C "$TMP"
  cp "$TMP"/rootlesskit-x86_64/rootlesskit "$BIN_DIR"/ 2>/dev/null || cp "$TMP"/rootlesskit "$BIN_DIR"/
fi
chmod +x "$BIN_DIR/slirp4netns" "$BIN_DIR/fuse-overlayfs" "$BIN_DIR/rootlesskit"

echo "[3/4] rootless helpers"
if [ ! -f "$DOCKER_DIR/dockerd-rootless.sh" ]; then
  fetch https://raw.githubusercontent.com/moby/moby/master/contrib/dockerd-rootless.sh "$DOCKER_DIR/dockerd-rootless.sh"
  chmod +x "$DOCKER_DIR/dockerd-rootless.sh"
fi

echo "[4/4] start dockerd"
export XDG_RUNTIME_DIR="$RUNTIME_DIR"
export PATH="$DOCKER_DIR:$BIN_DIR:$PATH"
export DOCKER_HOST="unix://$RUNTIME_DIR/docker.sock"
if [ -S "$RUNTIME_DIR/docker.sock" ]; then
  echo "already running"
else
  nohup "$DOCKER_DIR/dockerd-rootless.sh" \
    --data-root="$DATA_DIR" --exec-root="$EXEC_DIR" \
    --storage-driver=vfs --exec-opt native.cgroupdriver=cgroupfs >"$LOG" 2>&1 &
fi

i=0
while [ $i -lt 40 ]; do
  if docker info >/dev/null 2>&1; then
    echo "DOCKER_READY"
    docker info --format 'server={{.ServerVersion}} driver={{.Driver}}'
    exit 0
  fi
  i=$((i+1))
  sleep 1
done
echo "DOCKER_FAILED - tail of log:"
tail -n 40 "$LOG" || true
exit 1
