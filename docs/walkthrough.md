# Manual Walkthrough

After running `./setup.sh`, load the generated tokens from `.tmp/tokens/`:

```bash
ANALYST_JWT=$(cat .tmp/tokens/analyst.jwt)
MANAGER_JWT=$(cat .tmp/tokens/manager.jwt)
```

These tokens are minted by [`scripts/mint-tokens.sh`](../scripts/mint-tokens.sh) with the following payloads (`iat` and `exp` omitted; run `jwt decode $ANALYST_JWT` with [jwt-cli](https://github.com/mike-engel/jwt-cli) to inspect the full token):

- `analyst.jwt` (`$1,000` transfer limit):
  ```json
  { "sub": "carol", "role": "analyst", "aud": "transfers-api" }
  ```
- `manager.jwt` (`$50,000` transfer limit):
  ```json
  { "sub": "dave", "role": "manager", "aud": "transfers-api" }
  ```

## 1. Missing token (401)

Without a Bearer token, `opa-authz.js` rejects the request at NGINX Gateway Fabric before calling OPA:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 500
  }' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 401` with `WWW-Authenticate: Bearer` (pass `-i` without `| jq` to see headers):

```json
{
  "error": "unauthorized"
}
```

## 2. Analyst submits $500 transfer (201)

`analyst.jwt` has a `$1,000` limit, so this request passes and the JSON body is forwarded to the backend:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $ANALYST_JWT" \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 500
  }' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 201`:

```json
{
  "transfer_id": "tx-1001",
  "status": "approved",
  "amount": 500,
  "currency": "USD"
}
```

## 3. Analyst submits $5,000 transfer (403)

Same endpoint and token as step 2, with `amount` raised to `5000` (above the `$1,000` analyst cap):

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $ANALYST_JWT" \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 5000
  }' \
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

## 4. Manager submits $5,000 transfer (201)

`manager.jwt` (`role: "manager"`) has a `$50,000` limit:

```bash
curl -s -w "%{stderr}HTTP %{http_code}\n" \
  -X POST \
  -H "Authorization: Bearer $MANAGER_JWT" \
  -H "Content-Type: application/json" \
  -d '{
    "amount": 5000
  }' \
  http://localhost:8080/api/transfers | jq
```

Expected: `HTTP 201` with `"status": "approved"` and `"amount": 5000`.
