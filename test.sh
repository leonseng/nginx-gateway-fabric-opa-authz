#!/bin/bash
# End-to-end tests for /api/transfers authorization. Requires ./setup.sh first.

set -u

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${ROOT_DIR}/.env"
if [ -f "${ENV_FILE}" ]; then
    source "${ENV_FILE}"
fi

TOKENS_DIR="${ROOT_DIR}/.tmp/tokens"
if [ ! -f "${TOKENS_DIR}/readonly.jwt" ] || [ ! -f "${TOKENS_DIR}/analyst.jwt" ] || [ ! -f "${TOKENS_DIR}/manager.jwt" ]; then
    echo "ERROR: Test tokens not found in ${TOKENS_DIR}/. Run './setup.sh' (or './scripts/mint-tokens.sh') first."
    exit 1
fi

READONLY_JWT=$(cat "${TOKENS_DIR}/readonly.jwt")
ANALYST_JWT=$(cat "${TOKENS_DIR}/analyst.jwt")
MANAGER_JWT=$(cat "${TOKENS_DIR}/manager.jwt")

PORT="${NGF_PORT:-8080}"
URL="http://localhost:${PORT}/api/transfers"
HDR_FILE=$(mktemp)
trap 'rm -f "${HDR_FILE}"' EXIT

PASSES=0
FAILURES=0

run_test() {
    local title="$1"
    local method="$2"
    local jwt="$3"
    local req_body="$4"
    local expected_code="$5"
    local jq_expr="$6"
    local expected_hdr="$7"
    local pass_msg="$8"

    echo "[${title}]"

    local args=(-s -D "${HDR_FILE}" -w "\nHTTP_CODE:%{http_code}" -X "${method}")
    if [ -n "${jwt}" ]; then
        args+=(-H "Authorization: Bearer ${jwt}")
    fi
    if [ -n "${req_body}" ]; then
        args+=(-H "Content-Type: application/json" -d "${req_body}")
    fi

    local result
    result=$(curl "${args[@]}" "${URL}" 2>/dev/null)
    local http_code
    http_code=$(echo "${result}" | grep "HTTP_CODE:" | cut -d: -f2)
    local body
    body=$(echo "${result}" | grep -v "HTTP_CODE:")

    local ok=true
    if [ "${http_code}" != "${expected_code}" ]; then
        echo "FAIL: expected HTTP ${expected_code}, got ${http_code}"
        ok=false
    fi

    if [ "${ok}" = "true" ] && [ -n "${jq_expr}" ]; then
        if ! echo "${body}" | jq -e "${jq_expr}" >/dev/null 2>&1; then
            echo "FAIL: response body did not match jq filter: ${jq_expr}"
            ok=false
        fi
    fi

    if [ "${ok}" = "true" ] && [ -n "${expected_hdr}" ]; then
        if ! grep -iq "${expected_hdr}" "${HDR_FILE}" 2>/dev/null; then
            echo "FAIL: missing expected header: ${expected_hdr}"
            ok=false
        fi
    fi

    if [ "${ok}" = "true" ]; then
        echo "PASS (HTTP ${http_code}): ${pass_msg}"
        PASSES=$((PASSES + 1))
    else
        FAILURES=$((FAILURES + 1))
    fi

    echo "${body}" | jq . 2>/dev/null || echo "${body}"
    echo ""
}

echo "Testing ${URL}"
echo ""

run_test \
    "1/7 No Authorization header" \
    "GET" "" "" \
    "401" \
    '.error == "unauthorized"' \
    "www-authenticate: Bearer" \
    "rejected unauthenticated request at gateway"

run_test \
    "2/7 readonly GET /api/transfers" \
    "GET" "${READONLY_JWT}" "" \
    "200" \
    '(.transfers | length) > 0' \
    "" \
    "allowed GET with transfers:read scope"

run_test \
    "3/7 readonly POST /api/transfers" \
    "POST" "${READONLY_JWT}" '{"to_account":"vendor-acme","amount":100,"department":"engineering"}' \
    "403" \
    '.error == "insufficient_scope"' \
    'www-authenticate: Bearer error="insufficient_scope", scope="transfers:write"' \
    "denied POST missing transfers:write scope"

run_test \
    "4/7 analyst POST \$500 (engineering)" \
    "POST" "${ANALYST_JWT}" '{"to_account":"vendor-acme","amount":500,"department":"engineering"}' \
    "201" \
    '.status == "approved" and .amount == 500 and .department == "engineering"' \
    "" \
    "allowed within analyst \$1,000 limit"

run_test \
    "5/7 analyst POST \$5000 (engineering)" \
    "POST" "${ANALYST_JWT}" '{"to_account":"vendor-acme","amount":5000,"department":"engineering"}' \
    "403" \
    '.error == "forbidden" and (.reasons | any(contains("exceeds approval limit")))' \
    "" \
    "denied amount over analyst \$1,000 limit"

run_test \
    "6/7 analyst POST \$500 (finance)" \
    "POST" "${ANALYST_JWT}" '{"to_account":"vendor-acme","amount":500,"department":"finance"}' \
    "403" \
    '.error == "forbidden" and (.reasons | any(contains("department mismatch")))' \
    "" \
    "denied cross-department transfer"

run_test \
    "7/7 manager POST \$5000 (engineering)" \
    "POST" "${MANAGER_JWT}" '{"to_account":"vendor-acme","amount":5000,"department":"engineering"}' \
    "201" \
    '.status == "approved" and .amount == 5000 and .department == "engineering"' \
    "" \
    "allowed within manager \$50,000 limit"

if [ "${FAILURES}" -eq 0 ]; then
    echo "Result: ${PASSES}/${PASSES} passed."
else
    echo "Result: ${PASSES} passed, ${FAILURES} failed."
fi

exit "${FAILURES}"
