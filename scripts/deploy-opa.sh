#!/bin/bash

set -e

NAMESPACE="opa"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "Deploying Open Policy Agent with opa/policy.rego..."

kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

kubectl create configmap opa-policy \
    --from-file=transfers.rego="${ROOT_DIR}/opa/policy.rego" \
    -n "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

DEPLOY_EXISTS=false
if kubectl get deployment opa -n "${NAMESPACE}" >/dev/null 2>&1; then
    DEPLOY_EXISTS=true
fi

kubectl apply -n "${NAMESPACE}" -f "${ROOT_DIR}/opa/deployment.yaml"

# On re-runs, restart OPA so updated ConfigMap mounts take effect immediately
if [ "${DEPLOY_EXISTS}" = "true" ]; then
    kubectl rollout restart deployment/opa -n "${NAMESPACE}"
fi
kubectl rollout status deployment/opa -n "${NAMESPACE}" --timeout=120s

echo "Open Policy Agent deployed with package 'transfers'."
