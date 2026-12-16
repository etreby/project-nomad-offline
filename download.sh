#!/bin/bash
set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/etreby/project-nomad-offline/main"
NOMAD_RAW="https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/main"
ZIM_URL="${NOMAD_RAW}/install/wikipedia_en_100_mini_2026-01.zim"
CRANE_VER="v0.22.1"

CORE_IMAGES=(
  "ghcr.io/crosstalk-solutions/project-nomad:latest"
  "ghcr.io/crosstalk-solutions/project-nomad-sidecar-updater:latest"
  "ghcr.io/crosstalk-solutions/project-nomad-disk-collector:latest"
  "amir20/dozzle:v10.0"
  "mysql:8.0"
  "redis:7-alpine"
)

ALL_APP_IMAGES=(
  "ghcr.io/kiwix/kiwix-serve:3.8.1"
  "qdrant/qdrant:v1.16"
  "ollama/ollama:0.33.3"
  "ghcr.io/gchq/cyberchef:10.24.0"
  "dullage/flatnotes:v5.5.4"
  "learningequality/kolibri:0.19.4"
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

OLLAMA_MODELS=(
  "llama3.1:8b-text-q4_1"
  "deepseek-r1:1.5b"
  "llama3.2:1b-text-q2_K"
  "nomic-embed-text:v1.5"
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
    if ! curl -fSL --retry 5 --retry-delay 5 --retry-all-errors --connect-timeout 30 -C - "$url" -o "$tmp"; then
      echo "  [warn] Failed to download $url (partial file kept for next run)" >&2
      return 1
    fi
  elif command -v wget &>/dev/null; then
    if ! wget -c --tries=5 --waitretry=5 --timeout=30 -qO "$tmp" "$url"; then
      echo "  [warn] Failed to download $url (partial file kept for next run)" >&2
      return 1
    fi
  else
    echo "[ERROR] Neither curl nor wget is installed." >&2
    exit 1
  fi
  mv "$tmp" "$dest"
}

fetch_text() {
  local url="$1"
  if command -v curl &>/dev/null; then
    curl -fsSL "$url" 2>/dev/null || true
  elif command -v wget &>/dev/null; then
    wget -qO- "$url" 2>/dev/null || true
  fi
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
  local tmp="${dest}.part"
  local attempt
  for attempt in 1 2 3; do
    echo "  [pull $arch] $image (try ${attempt}/3)"
    rm -f "$tmp"
    if "$crane_bin" pull --platform "linux/${arch}" "$image" "$tmp" && [[ -s "$tmp" ]]; then
      mv "$tmp" "$dest"
      return 0
    fi
    rm -f "$tmp"
    if [[ "$attempt" -lt 3 ]]; then
      echo "  [warn] Pull failed; retrying in $((attempt * 5))s..."
      sleep $((attempt * 5))
    fi
  done
  echo "  [warn] Failed to pull $image ($arch) after 3 attempts"
}

echo ""
echo "========================================================================"
echo "       PROJECT NOMAD - FULL OFFLINE EXTERNAL DRIVE DOWNLOADER"
echo "     All OSes (Win/Mac/Linux) + All 23 Containers + All Resources"
echo "========================================================================"
echo ""
echo "NOTE: Downloading ALL apps, OS installers, ZIMs, and Maps requires"
echo "      significant free space (500+ GB recommended) and time."
echo "      If interrupted, just run the same command again to resume."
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
mkdir -p "$DEST_DIR"

echo ""
echo "[1/5] Downloading installer scripts and offline guide (Windows, macOS, Linux)..."
for f in START-HERE.html README.txt \
         INSTALL-WINDOWS.bat START-NOMAD-WINDOWS.bat STOP-NOMAD-WINDOWS.bat \
         INSTALL-MAC.command START-NOMAD-MAC.command STOP-NOMAD-MAC.command \
         INSTALL-LINUX.sh START-NOMAD-LINUX.sh STOP-NOMAD-LINUX.sh \
         compose/compose.desktop.yml compose/compose.linux.yml; do
  fetch_url "${REPO_RAW}/templates/${f}" "${DEST_DIR}/${f}" || true
  case "$f" in
    *.sh|*.command) chmod +x "${DEST_DIR}/${f}" 2>/dev/null || true ;;
  esac
done

echo ""
echo "[2/5] Downloading offline Docker installers for ALL operating systems..."
ARCHES=("amd64" "arm64")
fetch_url "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe" "${DEST_DIR}/installers/windows/DockerDesktopInstaller.exe" || true
fetch_url "https://desktop.docker.com/mac/main/arm64/Docker.dmg" "${DEST_DIR}/installers/macos/Docker-arm64.dmg" || true
fetch_url "https://desktop.docker.com/mac/main/amd64/Docker.dmg" "${DEST_DIR}/installers/macos/Docker-amd64.dmg" || true

for arch in "${ARCHES[@]}"; do
  pool_url="https://download.docker.com/linux/ubuntu/dists/noble/pool/stable/${arch}/"
  html="$(fetch_text "$pool_url")"
  for prefix in containerd.io_ docker-ce-cli_ docker-ce_ docker-buildx-plugin_ docker-compose-plugin_; do
    latest="$(printf '%s\n' "$html" | grep -oE "href=\"${prefix}[^\"]+\.deb\"" | sed 's/^href="//;s/"$//' | sort | tail -n1 || true)"
    if [[ -n "$latest" ]]; then
      fetch_url "${pool_url}${latest}" "${DEST_DIR}/installers/linux/debs/${arch}/${latest}" || true
    fi
  done
done

echo ""
echo "[3/5] Downloading ALL Docker container images (amd64 + arm64)..."
CRANE_BIN="$(get_crane)"
for arch in "${ARCHES[@]}"; do
  for img in "${CORE_IMAGES[@]}"; do
    safe="$(printf '%s' "$img" | tr -c 'a-zA-Z0-9._-' '_').tar"
    save_image "$CRANE_BIN" "$img" "$arch" "${DEST_DIR}/images/${arch}/core/${safe}"
  done
  for img in "${ALL_APP_IMAGES[@]}"; do
    safe="$(printf '%s' "$img" | tr -c 'a-zA-Z0-9._-' '_').tar"
    save_image "$CRANE_BIN" "$img" "$arch" "${DEST_DIR}/images/${arch}/apps/${safe}"
  done
done

echo ""
echo "[4/5] Downloading ALL offline ZIM libraries (Wikipedia, Medicine, Survival, Education)..."
fetch_url "$ZIM_URL" "${DEST_DIR}/content/zim/wikipedia_en_100_mini_2026-01.zim" || true
for col in wikipedia.json kiwix-categories.json; do
  col_txt="$(fetch_text "${NOMAD_RAW}/collections/${col}")"
  while IFS= read -r zu; do
    [[ -z "$zu" ]] && continue
    fname="$(basename "${zu%%\?*}")"
    fetch_url "$zu" "${DEST_DIR}/content/zim/${fname}" || true
  done < <(printf '%s\n' "$col_txt" | grep -oE 'https?://[^"[:space:]<>\\]+\.zim' | sort -u || true)
done

save_ollama_model() {
  local model_tag="$1" models_root="$2"
  local model_name="${model_tag%%:*}"
  local tag="${model_tag#*:}"
  [[ "$tag" == "$model_tag" ]] && tag="latest"
  local manifest_url="https://registry.ollama.ai/v2/library/${model_name}/manifests/${tag}"
  local manifest_dest="${models_root}/manifests/registry.ollama.ai/library/${model_name}/${tag}"
  mkdir -p "$(dirname "$manifest_dest")"

  echo "  [model] ${model_tag}"
  local raw=""
  if command -v curl &>/dev/null; then
    raw="$(curl -fsSL -H "Accept: application/vnd.docker.distribution.manifest.v2+json" "$manifest_url" 2>/dev/null || true)"
  elif command -v wget &>/dev/null; then
    raw="$(wget -qO- --header="Accept: application/vnd.docker.distribution.manifest.v2+json" "$manifest_url" 2>/dev/null || true)"
  fi
  if [[ -z "$raw" ]]; then
    echo "  [warn] Failed to fetch manifest for ${model_tag}"
    return 0
  fi
  printf '%s' "$raw" > "$manifest_dest"
  while IFS= read -r d; do
    [[ -z "$d" ]] && continue
    local blob_file="${d/:/-}"
    fetch_url "https://registry.ollama.ai/v2/library/${model_name}/blobs/${d}" "${models_root}/blobs/${blob_file}" || true
  done < <(printf '%s\n' "$raw" | grep -oE 'sha256:[a-f0-9]{64}' | sort -u || true)
}

echo ""
echo "[5/6] Downloading ALL offline ProtoMaps (.pmtiles)..."
maps_txt="$(fetch_text "${NOMAD_RAW}/collections/maps.json")"
while IFS= read -r mu; do
  [[ -z "$mu" ]] && continue
  fname="$(basename "${mu%%\?*}")"
  fetch_url "$mu" "${DEST_DIR}/content/maps/${fname}" || true
done < <(printf '%s\n' "$maps_txt" | grep -oE 'https?://[^"[:space:]<>\\]+\.pmtiles' | sort -u || true)

echo ""
echo "[6/6] Downloading Project NOMAD default Ollama AI models..."
for m in "${OLLAMA_MODELS[@]}"; do
  save_ollama_model "$m" "${DEST_DIR}/content/ollama/models"
done

echo ""
echo "========================================================================"
echo "  FULL DOWNLOAD COMPLETE!"
echo "  Saved to: ${DEST_DIR}"
echo "  Open ${DEST_DIR}/START-HERE.html on any offline computer."
echo "========================================================================"
