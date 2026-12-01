#!/bin/bash
# Mint 1-hour HS256 test JWTs into .tmp/tokens/.

set -e

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TOKENS_DIR="${ROOT_DIR}/.tmp/tokens"
mkdir -p "${TOKENS_DIR}"

SIGNING_KEY="demo-signing-key-change-me-in-production"

mint_jwt() {
    local sub="$1"
    local roles_json="$2"
    local department="$3"
    local scope="$4"
    local aud="$5"
    local exp
    exp=$(date -v+1H +%s 2>/dev/null || date -d "+1 hour" +%s)
    local iat
    iat=$(date +%s)

    local header
    header=$(echo -n '{"alg":"HS256","typ":"JWT"}' | base64 | tr -d '\n=' | tr '+/' '-_')

    local payload
    payload=$(printf '{"sub":"%s","roles":%s,"department":"%s","scope":"%s","aud":"%s","iat":%d,"exp":%d}' \
        "${sub}" "${roles_json}" "${department}" "${scope}" "${aud}" "${iat}" "${exp}" | base64 | tr -d '\n=' | tr '+/' '-_')

    local signature
    signature=$(echo -n "${header}.${payload}" | \
        openssl dgst -sha256 -hmac "${SIGNING_KEY}" -binary | \
        base64 | tr -d '\n=' | tr '+/' '-_')

    echo "${header}.${payload}.${signature}"
}

echo "Generating test JWTs in ${TOKENS_DIR}/"

mint_jwt "alice" '["viewer"]' "engineering" "transfers:read" "transfers-api" > "${TOKENS_DIR}/readonly.jwt"
echo "  readonly.jwt (sub=alice, roles=[viewer], department=engineering, scope='transfers:read')"

mint_jwt "carol" '["analyst"]' "engineering" "transfers:read transfers:write" "transfers-api" > "${TOKENS_DIR}/analyst.jwt"
echo "  analyst.jwt (sub=carol, roles=[analyst], department=engineering, scope='transfers:read transfers:write')"

mint_jwt "dave" '["manager"]' "engineering" "transfers:read transfers:write" "transfers-api" > "${TOKENS_DIR}/manager.jwt"
echo "  manager.jwt (sub=dave, roles=[manager], department=engineering, scope='transfers:read transfers:write')"

echo ""
echo "Decode with: jwt decode \$(cat .tmp/tokens/analyst.jwt)"
