# How It Works

## `AuthenticationFilter` vs. OPA

If you only need JWT signature verification (JWKS/OIDC) and static claim checks (`iss`, `aud`, `roles`, `scope`), use NGINX Gateway Fabric's native [`AuthenticationFilter`](https://docs.nginx.com/nginx-gateway-fabric/traffic-security/jwt-claim-validation/) instead.

Use OPA when rules go beyond static claim matching, e.g.:
- comparing headers or path segments against JWT claims (such as `X-Tenant-ID == token.tenant_id`)
- inspecting JSON request bodies (`body.amount`, `body.department`)
- checking external data bundles (entitlements, allowlists, time windows)
- managing shared, unit-tested policies outside Kubernetes route YAML

You can also pair them: let `AuthenticationFilter` verify tokens and extract claims, and let OPA evaluate the authorization policy.

## Connecting NGINX Gateway Fabric to OPA

[`scripts/deploy-ngf.sh`](../scripts/deploy-ngf.sh) mounts [`ngf/njs/opa-authz.js`](../ngf/njs/opa-authz.js) into the NGINX Gateway Fabric data-plane pod via a ConfigMap (`njs-modules`), and [`ngf/snippetsfilter.yaml`](../ngf/snippetsfilter.yaml) attaches it to `HTTPRoute/transfers-api` via `js_access`.

> **Why `js_access` instead of `auth_request`?**
> `auth_request` runs before NGINX reads the client request body, so there is no JSON payload to send to OPA for rules like `body.amount` or `body.department`. `js_access` reads and caches the body before proxying upstream, and lets the gateway return `401`/`403` JSON responses directly.

On each request to `/api/transfers`, `opa-authz.js` runs before proxying upstream:

1. Decodes the Bearer JWT from the `Authorization` header, returning `401` if it is missing, malformed, or expired.
2. Reads the JSON request body on write requests so OPA can inspect it while NGINX still forwards the body to the backend.
3. Sends request metadata, decoded JWT claims (`input.token`), and the JSON body (`input.body`) to OPA through an internal `/opa-authz` proxy. This proxy is defined in [`ngf/snippetspolicy.yaml`](../ngf/snippetspolicy.yaml) on `Gateway/gateway`, forwarding requests to `http://opa.opa.svc.cluster.local:8181/v1/data/transfers`.
4. Proxies the request to the backend if OPA allows it, returns `403` with OPA's denial reasons if denied, or returns `500` if OPA is unreachable.

## OPA Policy ([`opa/policy.rego`](../opa/policy.rego))

See [`opa/policy.rego`](../opa/policy.rego) for the full policy. It uses OPA's `deny contains` pattern: requests default to denied (`default allow := false`), `GET` is allowed for any authenticated caller, and `POST` is allowed only when the JSON body has valid fields and no `deny` rules match:

- A `deny` rule rejects `POST` requests where `input.body.department` does not match `input.token.department`.
- `role_limits` caps `analyst` at `$1,000` and `manager` at `$50,000` based on `input.token.role` (unknown roles default to `0`), collecting any violations in `result.deny`.

## Sample NGINX Gateway Fabric / OPA Payloads

For [Walkthrough Step 3](walkthrough.md#3-analyst-submits-5000-transfer-403) (`analyst.jwt` posting `$5,000`), NGINX Gateway Fabric sends this JSON to OPA (`POST http://opa.opa.svc.cluster.local:8181/v1/data/transfers`):

```json
{
  "input": {
    "method": "POST",
    "path": "/api/transfers",
    "token": {
      "sub": "carol",
      "role": "analyst",
      "department": "engineering"
    },
    "body": {
      "to_account": "vendor-acme",
      "amount": 5000,
      "department": "engineering"
    }
  }
}
```

OPA responds (`200 OK`):

```json
{
  "result": {
    "allow": false,
    "deny": [
      "amount 5000 exceeds approval limit of 1000"
    ],
    "role_limits": {
      "analyst": 1000,
      "manager": 50000
    }
  }
}
```

Because `allow` is `false` and `deny` is non-empty, `opa-authz.js` returns `HTTP 403` with `{"error":"forbidden","reasons":[...]}` and never forwards the request to the backend.

### Querying OPA directly

In this local `k3d` setup, OPA is also exposed on `http://localhost:8181` (`OPA_PORT`) so you can query the policy API directly without going through NGINX Gateway Fabric (in production, keep the OPA Service as `ClusterIP`):

```bash
curl -s http://localhost:8181/v1/data/transfers \
  -H "Content-Type: application/json" \
  -d '{
    "input": {
      "method": "POST",
      "path": "/api/transfers",
      "token": {
        "sub": "carol",
        "role": "analyst",
        "department": "engineering"
      },
      "body": {
        "to_account": "vendor-acme",
        "amount": 5000,
        "department": "engineering"
      }
    }
  }' | jq
```
