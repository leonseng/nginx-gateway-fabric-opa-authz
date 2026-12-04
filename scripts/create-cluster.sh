#!/bin/bash

set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
if [ -f "${ENV_FILE}" ]; then
    source "${ENV_FILE}"
fi

if [ -z "${CLUSTER_NAME}" ]; then
    echo "ERROR: CLUSTER_NAME is not set. Run 'cp .env.example .env' first."
    exit 1
fi

PORT="${NGF_PORT:-8080}"
OPA_HOST_PORT="${OPA_PORT:-8181}"

CA_CERT_ARG=()
if [ -n "${CA_CERT_PATH}" ]; then
    if [ ! -f "${CA_CERT_PATH}" ]; then
        echo "ERROR: CA_CERT_PATH file not found: ${CA_CERT_PATH}"
        exit 1
    fi
    CA_CERT_ARG=(--volume "${CA_CERT_PATH}:/etc/ssl/certs/corporate-ca.crt")
fi

echo "Creating k3d cluster '${CLUSTER_NAME}' (NGF on localhost:${PORT}, OPA on localhost:${OPA_HOST_PORT})..."

k3d cluster create "${CLUSTER_NAME}" \
    -p "${PORT}:80@loadbalancer" \
    -p "${OPA_HOST_PORT}:8181@loadbalancer" \
    --k3s-arg "--disable=traefik@server:0" \
    "${CA_CERT_ARG[@]}"

k3d kubeconfig write "${CLUSTER_NAME}" > /dev/null

echo "Cluster '${CLUSTER_NAME}' created successfully."
