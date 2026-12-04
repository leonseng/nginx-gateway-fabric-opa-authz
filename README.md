# NGINX Gateway Fabric + OPA External Authorization

Example of external authorization with open-source NGINX Gateway Fabric and Open Policy Agent (OPA). NGINX Gateway Fabric runs an NJS `js_access` hook to read JWT claims and JSON request bodies, then asks OPA whether to allow or reject the request before proxying to the backend.

## Architecture

```text
                       +-------------------------------------------+
                       |                 OPA (PDP)                 |
                       |  POST /v1/data/transfers                  |
                       |  - body.amount <= role_limits[token.role] |
                       +---------------------^---------------------+
                                             | /opa-authz (internal)
+--------------+  HTTP :8080  +--------------+-----------+  HTTP   +------------------+
|  API Client  | -----------> |  NGINX Gateway Fabric    | ------> |  Mock REST API   |
| (JWT + JSON) |              |  - SnippetsPolicy        |         |  (nginx + NJS)   |
+--------------+              |  - SnippetsFilter (NJS)  |         |  /api/transfers  |
                              +--------------------------+         +------------------+
```

The demo runs three components in `k3d`:

- **NGINX Gateway Fabric** ([`ngf/`](ngf/)): handles ingress and runs an NJS `js_access` hook to inspect JWT claims and JSON bodies before proxying.
- **OPA** ([`opa/`](opa/)): evaluates the Rego policy enforcing role-based transfer limits.
- **Mock REST API** ([`backend/`](backend/)): runs on stock `nginx:alpine` + NJS, serving `/api/transfers` with no auth code.

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/)
- [k3d](https://k3d.io/)
- [kubectl](https://kubernetes.io/docs/tasks/tools/)
- [Helm](https://helm.sh/)
- [jq](https://jqlang.org/)

## Quick Start

```bash
cp .env.example .env
./setup.sh
./test.sh
```

By default `.env` creates a `k3d` cluster named `ngf-opa-authz` listening on `http://localhost:8080` (`NGF_PORT`) with NGINX Gateway Fabric `v2.9.1`, and writes 1-hour test JWTs into `.tmp/tokens/`. If you are behind a corporate proxy, set `CA_CERT_PATH` in `.env` before running `./setup.sh`.

`./test.sh` runs 4 authorization checks against `/api/transfers`:

| # | Token | Request | Status | Reason |
|---|---|---|---|---|
| 1 | none | `POST` `$500` | `401` | Rejected by `opa-authz.js` (`WWW-Authenticate: Bearer`) before calling OPA |
| 2 | `analyst` | `POST` `$500` | `201` | Within `$1,000` analyst limit; JSON body forwarded to backend |
| 3 | `analyst` | `POST` `$5,000` | `403` | Denied because JSON body `amount` exceeds `$1,000` limit |
| 4 | `manager` | `POST` `$5,000` | `201` | Within `$50,000` manager limit |

See [docs/walkthrough.md](docs/walkthrough.md) to run these requests manually, or [docs/how-it-works.md](docs/how-it-works.md) for how the setup works.

## Cleanup

```bash
./cleanup.sh
```
