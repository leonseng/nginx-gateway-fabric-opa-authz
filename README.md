# NGINX Gateway Fabric + OPA External Authorization

Example of external authorization with open-source NGINX Gateway Fabric and Open Policy Agent (OPA). NGINX Gateway Fabric runs an NJS `js_access` hook to read JWT claims and JSON request bodies, then asks OPA whether to allow or reject the request before proxying to the backend.

## Architecture

```text
                       +---------------------------------------+
                       |               OPA (PDP)               |
                       |  POST /v1/data/transfers              |
                       |  - scope check (read / write)         |
                       |  - jwt.department == body.department  |
                       |  - body.amount <= role_limits[role]   |
                       +-------------------^-------------------+
                                           | /opa-authz (internal)
+--------------+  HTTP :8080  +------------+-------------+  HTTP   +------------------+
|  API Client  | -----------> |  NGINX Gateway Fabric    | ------> |  Mock REST API   |
| (JWT + JSON) |              |  - SnippetsPolicy        |         |  (nginx + NJS)   |
+--------------+              |  - SnippetsFilter (NJS)  |         |  /api/transfers  |
                              +--------------------------+         +------------------+
```

The demo runs three components in `k3d`:

- **NGINX Gateway Fabric** ([`ngf/`](ngf/)): handles ingress and runs an NJS `js_access` hook to inspect JWT claims and JSON bodies before proxying.
- **OPA** ([`opa/`](opa/)): evaluates the Rego policy for scopes, department match, and role-based transfer limits.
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

`./test.sh` runs 7 authorization checks against `/api/transfers`:

| # | Token | Request | Status | Reason |
|---|---|---|---|---|
| 1 | none | `GET` | `401` | Rejected by `opa-authz.js` (`WWW-Authenticate: Bearer`) before calling OPA |
| 2 | `readonly` (`transfers:read`) | `GET` | `200` | Allowed (`transfers:read` scope present) |
| 3 | `readonly` (`transfers:read`) | `POST` `$100` (`engineering`) | `403` | Missing `transfers:write` (`WWW-Authenticate: ... insufficient_scope`) |
| 4 | `analyst` (`engineering`) | `POST` `$500` (`engineering`) | `201` | Within `$1,000` analyst limit, department matches, JSON body forwarded to backend |
| 5 | `analyst` (`engineering`) | `POST` `$5,000` (`engineering`) | `403` | Denied because JSON body `amount` exceeds `$1,000` limit |
| 6 | `analyst` (`engineering`) | `POST` `$500` (`finance`) | `403` | Denied because `body.department` does not match JWT `department` |
| 7 | `manager` (`engineering`) | `POST` `$5,000` (`engineering`) | `201` | Within `$50,000` manager limit and department matches |

See [docs/walkthrough.md](docs/walkthrough.md) to run these requests manually, or [docs/how-it-works.md](docs/how-it-works.md) for how the setup works.

## Cleanup

```bash
./cleanup.sh
```
