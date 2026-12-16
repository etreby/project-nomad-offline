#!/bin/bash
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
INSTALL_DIR="${HOME}/project-nomad"
if [[ -f "${HOME}/.nomad_install_dir" ]]; then
  INSTALL_DIR="$(cat "${HOME}/.nomad_install_dir")"
fi
if [[ ! -f "${INSTALL_DIR}/compose.yml" ]]; then
  echo "Project NOMAD is not installed yet. Please run INSTALL-MAC.command first."
  read -rp "Press Enter to exit..."
  exit 1
fi
if ! docker info &>/dev/null; then
  open -a Docker
  for i in $(seq 1 30); do
    docker info &>/dev/null && break
    sleep 2
  done
fi
echo "Starting Project NOMAD from ${INSTALL_DIR}..."
docker compose -p project-nomad -f "${INSTALL_DIR}/compose.yml" up -d
open http://localhost:8080 || true
read -rp "Press Enter to close..."
