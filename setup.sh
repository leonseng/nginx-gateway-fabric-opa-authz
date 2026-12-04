#!/bin/bash

set -e

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
if [ -f "${ENV_FILE}" ]; then
    source "${ENV_FILE}"
fi

"${ROOT_DIR}/cleanup.sh"
"${ROOT_DIR}/scripts/create-cluster.sh"
"${ROOT_DIR}/scripts/deploy-opa.sh"
"${ROOT_DIR}/scripts/deploy-backend.sh"
"${ROOT_DIR}/scripts/deploy-ngf.sh"
"${ROOT_DIR}/scripts/mint-tokens.sh"

echo ""
echo "Done. Gateway listening on http://localhost:${NGF_PORT:-8080}/api/transfers"
echo "OPA API listening on http://localhost:${OPA_PORT:-8181}/v1/data/transfers"
echo "Run ./test.sh to verify."
