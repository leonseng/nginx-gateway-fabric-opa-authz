#!/bin/bash

set -e

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
if [ -f "${ENV_FILE}" ]; then
    source "${ENV_FILE}"
fi

if [ -z "${CLUSTER_NAME}" ]; then
    echo "ERROR: CLUSTER_NAME is not set. Run 'cp .env.example .env' first."
    exit 1
fi

echo "Deleting k3d cluster '${CLUSTER_NAME}'..."

k3d cluster delete "${CLUSTER_NAME}"

echo "Cluster '${CLUSTER_NAME}' deleted successfully."
