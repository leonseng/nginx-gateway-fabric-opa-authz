#!/bin/bash
# Mint 1-hour HS256 test JWTs into .tmp/tokens/.

set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TOKENS_DIR="${ROOT_DIR}/.tmp/tokens"
mkdir -p "${TOKENS_DIR}"

SIGNING_KEY="demo-signing-key-change-me-in-production"

mint_jwt() {
    local sub="$1"
    local role="$2"
    local department="$3"
    local aud="$4"
    local exp
    exp=$(date -v+1H +%s 2>/dev/null || date -d "+1 hour" +%s)
    local iat
    iat=$(date +%s)

    local header
    header=$(echo -n '{"alg":"HS256","typ":"JWT"}' | base64 | tr -d '\n=' | tr '+/' '-_')

    local payload
    payload=$(printf '{"sub":"%s","role":"%s","department":"%s","aud":"%s","iat":%d,"exp":%d}' \
        "${sub}" "${role}" "${department}" "${aud}" "${iat}" "${exp}" | base64 | tr -d '\n=' | tr '+/' '-_')

    local signature
    signature=$(echo -n "${header}.${payload}" | \
        openssl dgst -sha256 -hmac "${SIGNING_KEY}" -binary | \
        base64 | tr -d '\n=' | tr '+/' '-_')

    echo "${header}.${payload}.${signature}"
}

echo "Generating test JWTs in ${TOKENS_DIR}/"

mint_jwt "carol" "analyst" "engineering" "transfers-api" > "${TOKENS_DIR}/analyst.jwt"
echo "  analyst.jwt (sub=carol, role=analyst, department=engineering)"

mint_jwt "dave" "manager" "engineering" "transfers-api" > "${TOKENS_DIR}/manager.jwt"
echo "  manager.jwt (sub=dave, role=manager, department=engineering)"

echo ""
echo "Decode with: jwt decode \$(cat .tmp/tokens/analyst.jwt)"
