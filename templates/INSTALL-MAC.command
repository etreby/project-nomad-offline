#!/bin/bash
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$BUNDLE_DIR"

echo ""
echo "========================================================================"
echo "                 PROJECT NOMAD - OFFLINE INSTALLER (macOS)"
echo "             Knowledge That Never Goes Offline (projectnomad.us)"
echo "========================================================================"
echo ""
echo "This installer works completely OFFLINE from your external hard drive."
echo ""

# Detect architecture
RAW_ARCH="$(uname -m)"
if [[ "$RAW_ARCH" == "arm64" || "$RAW_ARCH" == "aarch64" ]]; then
  ARCH="arm64"
  DMG_NAME="Docker-arm64.dmg"
else
  ARCH="amd64"
  DMG_NAME="Docker-amd64.dmg"
fi
echo "Detected Mac architecture: $RAW_ARCH ($ARCH)"
echo ""

# 1. Check / Install Docker Desktop
if [[ ! -d "/Applications/Docker.app" ]] && ! command -v docker &>/dev/null; then
  echo "[Step 1/5] Docker Desktop is not installed yet."
  DMG_PATH="${BUNDLE_DIR}/installers/macos/${DMG_NAME}"
  if [[ ! -f "$DMG_PATH" ]]; then
    echo "[ERROR] Offline Docker installer not found at: $DMG_PATH"
    read -rp "Press Enter to exit..."
    exit 1
  fi
  echo "Installing Docker Desktop from $DMG_NAME (you may be asked for your Mac password)..."
  MOUNT_POINT="$(hdiutil attach "$DMG_PATH" -nobrowse -noautoopen | awk '/\/Volumes\// {for(i=3;i<=NF;i++) printf "%s ", $i; print ""}' | sed 's/ *$//')"
  if [[ -z "$MOUNT_POINT" || ! -d "$MOUNT_POINT/Docker.app" ]]; then
    echo "[ERROR] Could not mount $DMG_PATH or find Docker.app inside it."
    read -rp "Press Enter to exit..."
    exit 1
  fi
  cp -R "$MOUNT_POINT/Docker.app" /Applications/
  hdiutil detach "$MOUNT_POINT" -quiet || true
  echo "Docker Desktop installed to /Applications/Docker.app."
else
  echo "[Step 1/5] Docker Desktop is already installed."
fi

# Ensure docker CLI is on PATH even before terminal restart
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"

# 2. Ensure Docker Desktop is running
if ! docker info &>/dev/null; then
  echo "[Step 2/5] Starting Docker Desktop... (if a welcome/license window opens, please Accept it)"
  open -a Docker
  for i in $(seq 1 45); do
    if docker info &>/dev/null; then
      break
    fi
    echo "   Waiting for Docker Desktop... ($i/45)"
    sleep 3
  done
  if ! docker info &>/dev/null; then
    echo "[ERROR] Docker Desktop did not become ready in time."
    echo "Please finish any first-time setup in Docker Desktop, then double-click INSTALL-MAC.command again."
    read -rp "Press Enter to exit..."
    exit 1
  fi
fi
echo "[Step 2/5] Docker Desktop is running!"

# 3. Choose install location
DEFAULT_DIR="${HOME}/project-nomad"
echo ""
echo "Where should Project NOMAD store its files and knowledge library?"
read -rp "Install folder [$DEFAULT_DIR]: " INSTALL_DIR
INSTALL_DIR="${INSTALL_DIR:-$DEFAULT_DIR}"

mkdir -p "${INSTALL_DIR}/storage/logs" "${INSTALL_DIR}/storage/zim" "${INSTALL_DIR}/storage/maps" "${INSTALL_DIR}/mysql" "${INSTALL_DIR}/redis"

# 4. Load offline Docker images
echo ""
echo "[Step 3/5] Loading offline software images into Docker..."
echo "(This may take several minutes depending on your drive speed. Please wait.)"
echo ""
IMAGE_COUNT=0
for dir in "${BUNDLE_DIR}/images/${ARCH}/core" "${BUNDLE_DIR}/images/${ARCH}/apps"; do
  if [[ -d "$dir" ]]; then
    shopt -s nullglob
    for img in "$dir"/*.tar "$dir"/*.tar.gz; do
      echo "  Loading image: $(basename "$img")"
      docker load -i "$img"
      IMAGE_COUNT=$((IMAGE_COUNT + 1))
    done
    shopt -u nullglob
  fi
done

if [[ "$IMAGE_COUNT" -eq 0 ]]; then
  echo "[ERROR] No offline image files found in ${BUNDLE_DIR}/images/${ARCH}/"
  read -rp "Press Enter to exit..."
  exit 1
fi

# 5. Configure compose.yml & copy starter content
echo ""
echo "[Step 4/5] Configuring Project NOMAD..."
if [[ ! -f "${INSTALL_DIR}/compose.yml" ]]; then
  APP_KEY="$(openssl rand -hex 16)"
  ROOT_PW="$(openssl rand -hex 16)"
  DB_PW="$(openssl rand -hex 16)"
  STORAGE_PATH="${INSTALL_DIR}/storage"
  sed \
    -e "s|__NOMAD_STORAGE_PATH__|${STORAGE_PATH}|g" \
    -e "s|URL=replaceme|URL=http://localhost:8080|g" \
    -e "s|APP_KEY=replaceme|APP_KEY=${APP_KEY}|g" \
    -e "s|MYSQL_ROOT_PASSWORD=replaceme|MYSQL_ROOT_PASSWORD=${ROOT_PW}|g" \
    -e "s|DB_PASSWORD=replaceme|DB_PASSWORD=${DB_PW}|g" \
    -e "s|MYSQL_PASSWORD=replaceme|MYSQL_PASSWORD=${DB_PW}|g" \
    "${BUNDLE_DIR}/compose/compose.desktop.yml" > "${INSTALL_DIR}/compose.yml"
else
  echo "  Existing compose.yml found; keeping your existing passwords and settings."
fi

if ls "${BUNDLE_DIR}/content/zim/"*.zim &>/dev/null; then
  echo "  Copying offline ZIM libraries..."
  cp -n "${BUNDLE_DIR}/content/zim/"*.zim "${INSTALL_DIR}/storage/zim/" 2>/dev/null || cp "${BUNDLE_DIR}/content/zim/"*.zim "${INSTALL_DIR}/storage/zim/"
fi
if ls "${BUNDLE_DIR}/content/maps/"*.pmtiles &>/dev/null; then
  echo "  Copying offline maps..."
  cp -n "${BUNDLE_DIR}/content/maps/"*.pmtiles "${INSTALL_DIR}/storage/maps/" 2>/dev/null || cp "${BUNDLE_DIR}/content/maps/"*.pmtiles "${INSTALL_DIR}/storage/maps/"
fi
if [[ -d "${BUNDLE_DIR}/content/ollama/models" ]]; then
  echo "  Copying offline AI models..."
  mkdir -p "${INSTALL_DIR}/storage/ollama/models"
  cp -Rn "${BUNDLE_DIR}/content/ollama/models/"* "${INSTALL_DIR}/storage/ollama/models/" 2>/dev/null || cp -R "${BUNDLE_DIR}/content/ollama/models/"* "${INSTALL_DIR}/storage/ollama/models/"
fi

echo "$INSTALL_DIR" > "${HOME}/.nomad_install_dir"

# 6. Start Project NOMAD
echo ""
echo "[Step 5/5] Starting Project NOMAD..."
docker compose -p project-nomad -f "${INSTALL_DIR}/compose.yml" up -d

echo "Waiting for Project NOMAD Command Center to finish booting..."
for i in $(seq 1 45); do
  if curl -fsS http://localhost:8080/api/health &>/dev/null; then
    break
  fi
  sleep 2
done

echo ""
echo "========================================================================"
echo "  SUCCESS! Project NOMAD is installed and running offline!"
echo "  Open in your browser: http://localhost:8080"
echo "  Installed at: ${INSTALL_DIR}"
echo "========================================================================"
echo ""
open http://localhost:8080 || true
read -rp "Press Enter to close this window..."
