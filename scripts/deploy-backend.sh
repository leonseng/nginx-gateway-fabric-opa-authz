#!/bin/bash
# Deploy mock REST API backend using stock nginx:alpine + NJS (no custom image build).

set -e

NAMESPACE="backend"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_DIR="${ROOT_DIR}/backend"

kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

# Load nginx config and NJS REST API handler into a ConfigMap
kubectl create configmap backend-nginx-conf \
    --from-file=nginx.conf="${BACKEND_DIR}/nginx.conf" \
    --from-file=api.js="${BACKEND_DIR}/api.js" \
    -n "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

DEPLOY_EXISTS=false
if kubectl get deployment backend -n "${NAMESPACE}" >/dev/null 2>&1; then
    DEPLOY_EXISTS=true
fi

# Deploy mock REST API on nginx:alpine
kubectl apply -n "${NAMESPACE}" -f "${BACKEND_DIR}/deployment.yaml"

# On re-runs, restart backend so updated ConfigMap mounts take effect immediately
if [ "${DEPLOY_EXISTS}" = "true" ]; then
    kubectl rollout restart deployment/backend -n "${NAMESPACE}"
fi
kubectl rollout status deployment/backend -n "${NAMESPACE}" --timeout=60s

echo "Mock REST API backend deployed in namespace '${NAMESPACE}' (/api/transfers, /health)."
