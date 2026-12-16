#!/bin/bash
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$BUNDLE_DIR"

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  echo "Please run this installer with sudo:"
  echo "  sudo bash \"$0\""
  exit 1
fi

echo ""
echo "========================================================================"
echo "                 PROJECT NOMAD - OFFLINE INSTALLER (LINUX)"
echo "             Knowledge That Never Goes Offline (projectnomad.us)"
echo "========================================================================"
echo ""
echo "This installer works completely OFFLINE from your external hard drive."
echo ""

RAW_ARCH="$(uname -m)"
if [[ "$RAW_ARCH" == "x86_64" || "$RAW_ARCH" == "amd64" ]]; then
  ARCH="amd64"
elif [[ "$RAW_ARCH" == "aarch64" || "$RAW_ARCH" == "arm64" ]]; then
  ARCH="arm64"
else
  echo "[ERROR] Unsupported architecture: $RAW_ARCH"
  exit 1
fi
echo "Detected Linux architecture: $RAW_ARCH ($ARCH)"
echo ""

# 1. Install Docker Engine + Compose offline if missing
if ! command -v docker &>/dev/null; then
  echo "[Step 1/5] Docker is not installed yet."
  DEB_DIR="${BUNDLE_DIR}/installers/linux/debs/${ARCH}"
  if [[ -d "$DEB_DIR" ]] && ls "$DEB_DIR"/*.deb &>/dev/null; then
    echo "Installing Docker Engine & Compose from bundled offline .deb packages..."
    dpkg -i "$DEB_DIR"/*.deb || {
      echo "[WARNING] dpkg reported missing dependencies. Trying apt-get -f install if local cache exists..."
      apt-get -f install -y --no-download 2>/dev/null || true
    }
    systemctl enable --now docker || service docker start || true
  else
    echo "[ERROR] Docker is not installed and no offline .deb packages were found in:"
    echo "        $DEB_DIR"
    exit 1
  fi
else
  echo "[Step 1/5] Docker is already installed."
fi

if ! docker info &>/dev/null; then
  echo "[Step 2/5] Starting Docker service..."
  systemctl enable --now docker || service docker start || true
  for i in $(seq 1 20); do
    docker info &>/dev/null && break
    sleep 2
  done
  if ! docker info &>/dev/null; then
    echo "[ERROR] Docker daemon is not running. Please start docker and try again."
    exit 1
  fi
else
  echo "[Step 2/5] Docker daemon is running!"
fi

if ! docker compose version &>/dev/null; then
  echo "[ERROR] 'docker compose' plugin is missing. Please install docker-compose-plugin."
  exit 1
fi

# 2. Choose install directory
DEFAULT_DIR="/opt/project-nomad"
echo ""
read -rp "Install folder [$DEFAULT_DIR]: " NOMAD_DIR
NOMAD_DIR="${NOMAD_DIR:-$DEFAULT_DIR}"

mkdir -p "${NOMAD_DIR}/storage/logs" "${NOMAD_DIR}/storage/zim" "${NOMAD_DIR}/storage/maps" "${NOMAD_DIR}/mysql" "${NOMAD_DIR}/redis"
touch "${NOMAD_DIR}/storage/logs/admin.log"

# 3. Load offline Docker images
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
  exit 1
fi

# 4. Configure compose.yml & copy starter content
echo ""
echo "[Step 4/5] Configuring Project NOMAD..."
LOCAL_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
LOCAL_IP="${LOCAL_IP:-localhost}"

if [[ ! -f "${NOMAD_DIR}/compose.yml" ]]; then
  APP_KEY="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)"
  ROOT_PW="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)"
  DB_PW="$(tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)"
  sed \
    -e "s|__NOMAD_DIR__|${NOMAD_DIR}|g" \
    -e "s|URL=replaceme|URL=http://${LOCAL_IP}:8080|g" \
    -e "s|APP_KEY=replaceme|APP_KEY=${APP_KEY}|g" \
    -e "s|MYSQL_ROOT_PASSWORD=replaceme|MYSQL_ROOT_PASSWORD=${ROOT_PW}|g" \
    -e "s|DB_PASSWORD=replaceme|DB_PASSWORD=${DB_PW}|g" \
    -e "s|MYSQL_PASSWORD=replaceme|MYSQL_PASSWORD=${DB_PW}|g" \
    "${BUNDLE_DIR}/compose/compose.linux.yml" > "${NOMAD_DIR}/compose.yml"
else
  echo "  Existing compose.yml found; keeping your existing passwords and settings."
fi

if ls "${BUNDLE_DIR}/content/zim/"*.zim &>/dev/null; then
  echo "  Copying offline ZIM libraries..."
  cp -n "${BUNDLE_DIR}/content/zim/"*.zim "${NOMAD_DIR}/storage/zim/" 2>/dev/null || cp "${BUNDLE_DIR}/content/zim/"*.zim "${NOMAD_DIR}/storage/zim/"
fi
if ls "${BUNDLE_DIR}/content/maps/"*.pmtiles &>/dev/null; then
  echo "  Copying offline maps..."
  cp -n "${BUNDLE_DIR}/content/maps/"*.pmtiles "${NOMAD_DIR}/storage/maps/" 2>/dev/null || cp "${BUNDLE_DIR}/content/maps/"*.pmtiles "${NOMAD_DIR}/storage/maps/"
fi
if [[ -d "${BUNDLE_DIR}/content/ollama/models" ]]; then
  echo "  Copying offline AI models..."
  mkdir -p "${NOMAD_DIR}/storage/ollama/models"
  cp -Rn "${BUNDLE_DIR}/content/ollama/models/"* "${NOMAD_DIR}/storage/ollama/models/" 2>/dev/null || cp -R "${BUNDLE_DIR}/content/ollama/models/"* "${NOMAD_DIR}/storage/ollama/models/"
fi

cat > "${NOMAD_DIR}/start_nomad.sh" <<EOF
#!/bin/bash
docker compose -p project-nomad -f "${NOMAD_DIR}/compose.yml" up -d
EOF
cat > "${NOMAD_DIR}/stop_nomad.sh" <<EOF
#!/bin/bash
docker compose -p project-nomad -f "${NOMAD_DIR}/compose.yml" down
EOF
chmod +x "${NOMAD_DIR}/start_nomad.sh" "${NOMAD_DIR}/stop_nomad.sh"

# 5. Start Project NOMAD
echo ""
echo "[Step 5/5] Starting Project NOMAD..."
docker compose -p project-nomad -f "${NOMAD_DIR}/compose.yml" up -d

echo "Waiting for Project NOMAD Command Center to finish booting..."
for i in $(seq 1 45); do
  if command -v curl &>/dev/null; then
    curl -fsS http://localhost:8080/api/health &>/dev/null && break
  elif command -v wget &>/dev/null; then
    wget -qO- http://localhost:8080/api/health &>/dev/null && break
  elif exec 3<>/dev/tcp/127.0.0.1/8080 2>/dev/null; then
    exec 3>&-
    break
  fi
  sleep 2
done

echo ""
echo "========================================================================"
echo "  SUCCESS! Project NOMAD is installed and running offline!"
echo "  Open in your browser: http://localhost:8080"
if [[ "$LOCAL_IP" != "localhost" ]]; then
  echo "  Or from another device on your network: http://${LOCAL_IP}:8080"
fi
echo "  Installed at: ${NOMAD_DIR}"
echo "========================================================================"
echo ""

if [[ -n "${SUDO_USER:-}" && ( -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ) ]]; then
  su - "$SUDO_USER" -c "xdg-open http://localhost:8080" &>/dev/null &
fi
