#!/bin/bash

set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
if [ -f "${ENV_FILE}" ]; then
    source "${ENV_FILE}"
fi

if [ -z "${NGF_VERSION}" ]; then
    NGF_VERSION=$(curl -fsSL "https://api.github.com/repos/nginx/nginx-gateway-fabric/releases/latest" \
        | grep '"tag_name"' \
        | sed -E 's/.*"tag_name": *"([^"]+)".*/\1/')

    if [ -z "${NGF_VERSION}" ]; then
        echo "ERROR: Failed to fetch latest NGF version from GitHub"
        exit 1
    fi
fi

echo "Installing NGINX Gateway Fabric ${NGF_VERSION} via Helm..."

# Install Gateway API CRDs (experimental channel for SnippetsFilter / SnippetsPolicy support)
kubectl kustomize "https://github.com/nginx/nginx-gateway-fabric/config/crd/gateway-api/experimental?ref=${NGF_VERSION}" | kubectl apply --server-side -f -

# Ensure target namespaces exist
kubectl create namespace nginx-gateway --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace backend --dry-run=client -o yaml | kubectl apply -f -

# Load NJS scripts into a ConfigMap (mounted into the NGF data plane)
kubectl create configmap njs-modules \
    --from-file="${ROOT_DIR}/ngf/njs/" \
    -n nginx-gateway --dry-run=client -o yaml | kubectl apply -f -

# Install NGF via Helm OCI chart and mount NJS ConfigMap into data plane
helm upgrade --install ngf oci://ghcr.io/nginx/charts/nginx-gateway-fabric \
    --namespace nginx-gateway \
    --version "${NGF_VERSION#v}" \
    --set nginxGateway.gwAPIExperimentalFeatures.enable=true \
    --set nginxGateway.snippets.enable=true \
    --set-json 'nginx.pod.volumes=[{"name":"njs-modules","configMap":{"name":"njs-modules","optional":true}}]' \
    --set-json 'nginx.container.volumeMounts=[{"name":"njs-modules","mountPath":"/etc/nginx/njs","readOnly":true}]' \
    --wait

# Track whether the data plane deployment already exists before applying Gateway
DATA_PLANE_EXISTS=false
if kubectl get deployment -n nginx-gateway -l gateway.networking.k8s.io/gateway-name=gateway -o name 2>/dev/null | grep -q .; then
    DATA_PLANE_EXISTS=true
fi

echo "Applying Gateway, SnippetsPolicy, SnippetsFilter, and HTTPRoute..."
kubectl apply -f "${ROOT_DIR}/ngf/gateway.yaml"
kubectl apply -f "${ROOT_DIR}/ngf/snippetspolicy.yaml"
kubectl apply -f "${ROOT_DIR}/ngf/snippetsfilter.yaml"
kubectl apply -f "${ROOT_DIR}/ngf/httproute.yaml"

# On re-runs, restart the data plane pod so updated NJS ConfigMap mounts immediately
if [ "${DATA_PLANE_EXISTS}" = "true" ]; then
    kubectl rollout restart deployment -n nginx-gateway -l gateway.networking.k8s.io/gateway-name=gateway
    kubectl rollout status deployment -n nginx-gateway -l gateway.networking.k8s.io/gateway-name=gateway --timeout=120s
fi

echo "Waiting for Gateway to be programmed..."
kubectl wait --for=condition=Programmed --timeout=120s gateway/gateway -n nginx-gateway

echo "NGINX Gateway Fabric ${NGF_VERSION} and route configs applied successfully."
