# Manual Walkthrough

After running `./setup.sh`, load the generated tokens from `.tmp/tokens/`:

```bash
READONLY_JWT=$(cat .tmp/tokens/readonly.jwt)
ANALYST_JWT=$(cat .tmp/tokens/analyst.jwt)
MANAGER_JWT=$(cat .tmp/tokens/manager.jwt)
```

These tokens are minted by [`scripts/mint-tokens.sh`](../scripts/mint-tokens.sh) with the following payloads (`iat` and `exp` omitted; run `jwt decode $ANALYST_JWT` with [jwt-cli](https://github.com/mike-engel/jwt-cli) to inspect the full token):

- `readonly.jwt` (read-only scope, no `transfers:write`):
  ```json
  { "sub": "alice", "roles": ["viewer"], "department": "engineering", "scope": "transfers:read", "aud": "transfers-api" }
  ```
- `analyst.jwt` (`engineering`, `$1,000` transfer limit):
  ```json
  { "sub": "carol", "roles": ["analyst"], "department": "engineering", "scope": "transfers:read transfers:write", "aud": "transfers-api" }
  ```
- `manager.jwt` (`engineering`, `$50,000` transfer limit):
  ```json
  { "sub": "dave", "roles": ["manager"], "department": "engineering", "scope": "transfers:read transfers:write", "aud": "transfers-api" }
  ```

## 1. Missing token (401)

Without a Bearer token, `opa-authz.js` rejects the request at NGINX Gateway Fabric before calling OPA:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 401` with `WWW-Authenticate: Bearer` (pass `-i` without `| jq` to see headers):

```json
{
  "error": "unauthorized"
}
```

## 2. Read-only token reads transfers (200)

`readonly.jwt` includes `transfers:read`, which satisfies the `GET` rule:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -H "Authorization: Bearer $READONLY_JWT" \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 200` with the list of transfers from the mock backend.

## 3. Read-only token tries POST (403 insufficient_scope)

The same token lacks `transfers:write`:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $READONLY_JWT" \
  -H "Content-Type: application/json" \
  -d '{"to_account":"vendor-acme","amount":100,"department":"engineering"}' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 403` with `WWW-Authenticate: Bearer error="insufficient_scope", scope="transfers:write"`:

```json
{
  "error": "insufficient_scope"
}
```

## 4. Analyst submits $500 transfer for engineering (201)

`analyst.jwt` has `department: "engineering"` and a `$1,000` limit, so this request passes and the JSON body is forwarded to the backend:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $ANALYST_JWT" \
  -H "Content-Type: application/json" \
  -d '{"to_account":"vendor-acme","amount":500,"department":"engineering"}' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 201`:

```json
{
  "transfer_id": "tx-1001",
  "status": "approved",
  "to_account": "vendor-acme",
  "amount": 500,
  "currency": "USD",
  "department": "engineering"
}
```

## 5. Analyst submits $5,000 transfer (403)

Same endpoint and token as step 4, with `amount` raised to `5000` (above the `$1,000` analyst cap):

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $ANALYST_JWT" \
  -H "Content-Type: application/json" \
  -d '{"to_account":"vendor-acme","amount":5000,"department":"engineering"}' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 403`:

```json
{
  "error": "forbidden",
  "reasons": [
    "amount 5000 exceeds approval limit of 1000"
  ]
}
```

## 6. Analyst submits $500 transfer for finance (403)

Amount is under `$1,000`, but `body.department` (`"finance"`) does not match the JWT's `department` (`"engineering"`):

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $ANALYST_JWT" \
  -H "Content-Type: application/json" \
  -d '{"to_account":"vendor-acme","amount":500,"department":"finance"}' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 403`:

```json
{
  "error": "forbidden",
  "reasons": [
    "department mismatch: 'engineering' cannot transfer for 'finance'"
  ]
}
```

## 7. Manager submits $5,000 transfer for engineering (201)

`manager.jwt` (`roles: ["manager"]`, `department: "engineering"`) has a `$50,000` limit:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $MANAGER_JWT" \
  -H "Content-Type: application/json" \
  -d '{"to_account":"vendor-acme","amount":5000,"department":"engineering"}' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 201` with `"status": "approved"` and `"amount": 5000`.
