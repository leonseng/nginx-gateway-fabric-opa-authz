# Authorization policy for /api/transfers (queried at POST /v1/data/transfers).
# Each failing check adds a message to `deny`; `allow` succeeds only when `deny` is empty.
package transfers

import rego.v1

# Static policy tables (can be split into a separate data.json in larger setups)
required_scope := {
	"GET": "transfers:read",
	"POST": "transfers:write",
}

# Max single-transfer amount (USD) by role
role_limits := {
	"analyst": 1000,
	"manager": 50000,
}

# Default deny unless `allow` evaluates to true
default allow := false

# Allowed if the HTTP method is mapped, the JWT has the required scope, and no deny rules match
allow if {
	required_scope[input.method]
	not missing_scope
	count(deny) == 0
}

# Returned to opa-authz.js when a required scope is missing so it can set WWW-Authenticate
missing_scope := scope if {
	scope := required_scope[input.method]
	not scope in input.scopes
}

# Require a valid JSON transfer body on POST
deny contains "body must include positive 'amount' and 'department'" if {
	input.method == "POST"
	not valid_body
}

# Caller's JWT department must match body.department
deny contains sprintf("department mismatch: '%s' cannot transfer for '%s'", [caller_dept, input.body.department]) if {
	input.method == "POST"
	valid_body
	input.body.department != caller_dept
}

# Transfer amount must stay within the caller's role limit (unknown roles default to 0)
deny contains sprintf("amount %v exceeds approval limit of %v", [input.body.amount, limit]) if {
	input.method == "POST"
	valid_body
	limit := max({0} | {role_limits[r] | some r in input.roles})
	input.body.amount > limit
}

# Default to empty string if department is omitted from the JWT
caller_dept := object.get(input, "department", "")

valid_body if {
	is_number(input.body.amount)
	input.body.amount > 0
	is_string(input.body.department)
	input.body.department != ""
}
