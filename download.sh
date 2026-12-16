#!/bin/bash
set -euo pipefail

REPO_URL="https://github.com/etreby/project-nomad-offline.git"

echo ""
echo "========================================================================"
echo "          PROJECT NOMAD - EXTERNAL DRIVE OFFLINE DOWNLOADER"
echo "========================================================================"
echo ""

read -rp "Where should the offline installer be saved? (e.g. /media/$USER/MyDrive/NOMAD-OFFLINE): " DEST_DIR
if [[ -z "${DEST_DIR}" ]]; then
  echo "No destination entered. Cancelled."
  exit 1
fi

echo "Choose profile:"
echo "  1) essential (Recommended: Command Center + Kiwix, Ollama, Qdrant, Kolibri, CyberChef, FlatNotes)"
echo "  2) core      (Command Center management UI only)"
echo "  3) full      (All 17 Supply Depot apps)"
read -rp "Enter 1, 2, or 3 [1]: " PROF_NUM
case "${PROF_NUM:-1}" in
  2) PROFILE="core" ;;
  3) PROFILE="full" ;;
  *) PROFILE="essential" ;;
esac

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Fetching builder from ${REPO_URL}..."
git clone --depth 1 "$REPO_URL" "$TMP_DIR/repo"
exec python3 "$TMP_DIR/repo/build_offline_bundle.py" "$DEST_DIR" --profile "$PROFILE"
