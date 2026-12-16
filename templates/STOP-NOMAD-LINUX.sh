#!/bin/bash
set -euo pipefail
NOMAD_DIR="${1:-/opt/project-nomad}"
if [[ ! -f "${NOMAD_DIR}/compose.yml" ]]; then
  echo "Project NOMAD not found at ${NOMAD_DIR}."
  exit 1
fi
sudo docker compose -p project-nomad -f "${NOMAD_DIR}/compose.yml" down
echo "Project NOMAD stopped."
