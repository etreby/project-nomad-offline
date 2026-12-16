#!/bin/bash
export PATH="/Applications/Docker.app/Contents/Resources/bin:$PATH"
INSTALL_DIR="${HOME}/project-nomad"
if [[ -f "${HOME}/.nomad_install_dir" ]]; then
  INSTALL_DIR="$(cat "${HOME}/.nomad_install_dir")"
fi
if [[ ! -f "${INSTALL_DIR}/compose.yml" ]]; then
  echo "Project NOMAD compose.yml not found at ${INSTALL_DIR}."
  read -rp "Press Enter to exit..."
  exit 1
fi
echo "Stopping Project NOMAD..."
docker compose -p project-nomad -f "${INSTALL_DIR}/compose.yml" down
echo "Project NOMAD stopped."
read -rp "Press Enter to close..."
