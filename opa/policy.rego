# Authorization policy for POST /api/transfers (queried at POST /v1/data/transfers).
# Each failing check adds a message to `deny`; `allow` succeeds only when `deny` is empty.
package transfers

import rego.v1

# Max single-transfer amount (USD) by JWT role
role_limits := {
	"analyst": 1000,
	"manager": 50000,
}

# Default deny unless `allow` evaluates to true
default allow := false

# Allow POST when amount is a positive number and no deny rules match
allow if {
	input.method == "POST"
	is_number(input.body.amount)
	input.body.amount > 0
	count(deny) == 0
}

# Transfer amount must stay within the caller's role limit (unknown roles default to 0)
deny contains sprintf("amount %v exceeds approval limit of %v", [input.body.amount, limit]) if {
	input.method == "POST"
	limit := object.get(role_limits, input.token.role, 0)
	input.body.amount > limit
}
