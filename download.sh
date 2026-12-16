#!/bin/bash
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/etreby/project-nomad-offline/main"
ZIM_URL="https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/main/install/wikipedia_en_100_mini_2026-01.zim"
CRANE_VER="v0.22.1"

CORE_IMAGES=(
  "ghcr.io/crosstalk-solutions/project-nomad:latest"
  "ghcr.io/crosstalk-solutions/project-nomad-sidecar-updater:latest"
  "ghcr.io/crosstalk-solutions/project-nomad-disk-collector:latest"
  "amir20/dozzle:v10.0"
  "mysql:8.0"
  "redis:7-alpine"
)

ESSENTIAL_IMAGES=(
  "ghcr.io/kiwix/kiwix-serve:3.8.1"
  "qdrant/qdrant:v1.16"
  "ollama/ollama:0.33.3"
  "ghcr.io/gchq/cyberchef:10.24.0"
  "dullage/flatnotes:v5.5.4"
  "learningequality/kolibri:0.19.4"
)

EXTRA_IMAGES=(
  "ghcr.io/stirling-tools/s-pdf:2.13.1"
  "filebrowser/filebrowser:v2"
  "linuxserver/calibre-web:0.6.26-ls386"
  "ghcr.io/corentinth/it-tools:2024.10.22-7ca5933"
  "excalidraw/excalidraw:sha-4bfc5bb"
  "ghcr.io/meshtastic/web:2.7.1"
  "ghcr.io/axistem-dev/meshcore-web:v1.45.0"
  "ghcr.io/sysadminsmedia/homebox:0.26.2"
  "vaultwarden/server:1.36.0"
  "jellyfin/jellyfin:10.11.11"
  "ghcr.io/crosstalk-solutions/project-nomad-translate:0.1.2"
)

fetch_url() {
  local url="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [[ -s "$dest" ]]; then
    echo "  [skip] $(basename "$dest") already exists"
    return 0
  fi
  echo "  [download] $(basename "$dest")"
  local tmp="${dest}.part"
  if command -v curl &>/dev/null; then
    curl -fsSL "$url" -o "$tmp"
  elif command -v wget &>/dev/null; then
    wget -qO "$tmp" "$url"
  else
    echo "[ERROR] Neither curl nor wget is installed." >&2
    exit 1
  fi
  mv "$tmp" "$dest"
}

get_crane() {
  local os_raw arch_raw os_name arch_name
  os_raw="$(uname -s)"
  arch_raw="$(uname -m)"
  case "$os_raw" in
    Linux) os_name="Linux" ;;
    Darwin) os_name="Darwin" ;;
    *) echo "[ERROR] Unsupported OS: $os_raw" >&2; exit 1 ;;
  esac
  case "$arch_raw" in
    x86_64|amd64) arch_name="x86_64" ;;
    arm64|aarch64) arch_name="arm64" ;;
    *) echo "[ERROR] Unsupported CPU: $arch_raw" >&2; exit 1 ;;
  esac

  local crane_dir="/tmp/nomad-crane-${CRANE_VER}"
  local crane_bin="${crane_dir}/crane"
  if [[ -x "$crane_bin" ]]; then
    echo "$crane_bin"
    return 0
  fi
  mkdir -p "$crane_dir"
  local url="https://github.com/google/go-containerregistry/releases/download/${CRANE_VER}/go-containerregistry_${os_name}_${arch_name}.tar.gz"
  local tgz="${crane_dir}/crane.tar.gz"
  fetch_url "$url" "$tgz" >&2
  tar -xzf "$tgz" -C "$crane_dir" crane
  chmod +x "$crane_bin"
  echo "$crane_bin"
}

save_image() {
  local crane_bin="$1" image="$2" arch="$3" dest="$4"
  mkdir -p "$(dirname "$dest")"
  if [[ -s "$dest" ]]; then
    echo "  [skip] $(basename "$dest") already exists"
    return 0
  fi
  echo "  [pull $arch] $image"
  local tmp="${dest}.part"
  if "$crane_bin" pull --platform "linux/${arch}" "$image" "$tmp"; then
    mv "$tmp" "$dest"
  else
    echo "  [warn] Failed to pull $image ($arch)"
    rm -f "$tmp"
  fi
}

echo ""
echo "========================================================================"
echo "          PROJECT NOMAD - EXTERNAL DRIVE OFFLINE DOWNLOADER"
echo "========================================================================"
echo ""

read -rp "Where should the offline installer be saved? (e.g. /media/$USER/MyDrive): " DEST_DIR
if [[ -z "${DEST_DIR}" ]]; then
  echo "No destination entered. Cancelled."
  exit 1
fi
DEST_DIR="${DEST_DIR%/}"
if [[ "$(basename "$DEST_DIR")" != "NOMAD-OFFLINE" ]]; then
  DEST_DIR="${DEST_DIR}/NOMAD-OFFLINE"
fi

echo ""
echo "Choose which apps to include:"
echo "  1) Essential (Recommended: Command Center + Kiwix, Ollama, Qdrant, Kolibri, CyberChef, FlatNotes)"
echo "  2) Core Only (Command Center management UI only)"
echo "  3) Full Supply Depot (All 17 apps)"
read -rp "Enter 1, 2, or 3 [1]: " PROF_NUM

echo ""
echo "Choose target computers:"
echo "  1) All Computers (Windows + macOS Apple Silicon/Intel + Linux Ubuntu/Debian)"
echo "  2) Current OS/Arch only"
read -rp "Enter 1 or 2 [1]: " OS_CHOICE

mkdir -p "$DEST_DIR"

echo ""
echo "[1/4] Downloading installer scripts and offline guide..."
for f in START-HERE.html README.txt \
         INSTALL-WINDOWS.bat START-NOMAD-WINDOWS.bat STOP-NOMAD-WINDOWS.bat \
         INSTALL-MAC.command START-NOMAD-MAC.command STOP-NOMAD-MAC.command \
         INSTALL-LINUX.sh START-NOMAD-LINUX.sh STOP-NOMAD-LINUX.sh \
         compose/compose.desktop.yml compose/compose.linux.yml; do
  fetch_url "${REPO_RAW}/templates/${f}" "${DEST_DIR}/${f}"
  case "$f" in
    *.sh|*.command) chmod +x "${DEST_DIR}/${f}" ;;
  esac
done

echo ""
echo "[2/4] Downloading starter offline Wikipedia library..."
fetch_url "$ZIM_URL" "${DEST_DIR}/content/zim/wikipedia_en_100_mini_2026-01.zim"

echo ""
echo "[3/4] Downloading offline Docker installers..."
if [[ "${OS_CHOICE:-1}" == "1" ]]; then
  ARCHES=("amd64" "arm64")
  fetch_url "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe" "${DEST_DIR}/installers/windows/DockerDesktopInstaller.exe"
  fetch_url "https://desktop.docker.com/mac/main/arm64/Docker.dmg" "${DEST_DIR}/installers/macos/Docker-arm64.dmg"
  fetch_url "https://desktop.docker.com/mac/main/amd64/Docker.dmg" "${DEST_DIR}/installers/macos/Docker-amd64.dmg"
  for arch in "${ARCHES[@]}"; do
    pool_url="https://download.docker.com/linux/ubuntu/dists/noble/pool/stable/${arch}/"
    html="$(curl -fsSL "$pool_url" 2>/dev/null || wget -qO- "$pool_url" 2>/dev/null || true)"
    for prefix in containerd.io_ docker-ce-cli_ docker-ce_ docker-buildx-plugin_ docker-compose-plugin_; do
      latest="$(printf '%s\n' "$html" | grep -oE "href=\"${prefix}[^\"]+\.deb\"" | sed 's/^href="//;s/"$//' | sort | tail -n1 || true)"
      if [[ -n "$latest" ]]; then
        fetch_url "${pool_url}${latest}" "${DEST_DIR}/installers/linux/debs/${arch}/${latest}"
      fi
    done
  done
else
  case "$(uname -m)" in
    arm64|aarch64) ARCHES=("arm64") ;;
    *) ARCHES=("amd64") ;;
  esac
  if [[ "$(uname -s)" == "Darwin" ]]; then
    fetch_url "https://desktop.docker.com/mac/main/${ARCHES[0]}/Docker.dmg" "${DEST_DIR}/installers/macos/Docker-${ARCHES[0]}.dmg"
  else
    pool_url="https://download.docker.com/linux/ubuntu/dists/noble/pool/stable/${ARCHES[0]}/"
    html="$(curl -fsSL "$pool_url" 2>/dev/null || wget -qO- "$pool_url" 2>/dev/null || true)"
    for prefix in containerd.io_ docker-ce-cli_ docker-ce_ docker-buildx-plugin_ docker-compose-plugin_; do
      latest="$(printf '%s\n' "$html" | grep -oE "href=\"${prefix}[^\"]+\.deb\"" | sed 's/^href="//;s/"$//' | sort | tail -n1 || true)"
      if [[ -n "$latest" ]]; then
        fetch_url "${pool_url}${latest}" "${DEST_DIR}/installers/linux/debs/${ARCHES[0]}/${latest}"
      fi
    done
  fi
fi

echo ""
echo "[4/4] Downloading offline software images..."
CRANE_BIN="$(get_crane)"

IMAGES=("${CORE_IMAGES[@]}")
if [[ "${PROF_NUM:-1}" == "1" || "${PROF_NUM:-1}" == "3" ]]; then
  IMAGES+=("${ESSENTIAL_IMAGES[@]}")
fi
if [[ "${PROF_NUM:-1}" == "3" ]]; then
  IMAGES+=("${EXTRA_IMAGES[@]}")
fi

for arch in "${ARCHES[@]}"; do
  for img in "${CORE_IMAGES[@]}"; do
    safe="$(printf '%s' "$img" | tr -c 'a-zA-Z0-9._-' '_').tar"
    save_image "$CRANE_BIN" "$img" "$arch" "${DEST_DIR}/images/${arch}/core/${safe}"
  done
  for img in "${IMAGES[@]}"; do
    # skip core images already saved above
    is_core=0
    for c in "${CORE_IMAGES[@]}"; do [[ "$c" == "$img" ]] && is_core=1 && break; done
    [[ "$is_core" -eq 1 ]] && continue
    safe="$(printf '%s' "$img" | tr -c 'a-zA-Z0-9._-' '_').tar"
    save_image "$CRANE_BIN" "$img" "$arch" "${DEST_DIR}/images/${arch}/apps/${safe}"
  done
done

echo ""
echo "========================================================================"
echo "  DOWNLOAD COMPLETE!"
echo "  Saved to: ${DEST_DIR}"
echo "  Open ${DEST_DIR}/START-HERE.html on the offline computer."
echo "========================================================================"
