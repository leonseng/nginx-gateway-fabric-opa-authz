/*
 * NJS js_access handler that decodes the Bearer JWT, reads JSON request bodies
 * via r.readRequestText() (cached for upstream proxy_pass), and queries OPA
 * through the internal /opa-authz location.
 *
 * Note: JWT signatures are not verified here. In production, verify signatures
 * via JWKS/OIDC (e.g. WebCrypto in NJS, OPA io.jwt.verify_*, or AuthenticationFilter).
 */

function sendGatewayError(r, httpStatus, payload, wwwAuthenticate) {
    if (wwwAuthenticate) {
        r.headersOut['WWW-Authenticate'] = wwwAuthenticate;
    }
    r.headersOut['Content-Type'] = 'application/json';
    r.return(httpStatus, JSON.stringify(payload));
}

async function authorize(r) {
    var authHeader = r.headersIn['Authorization'] || '';
    var match = authHeader.match(/^Bearer\s+(.+)$/i);
    if (!match) {
        sendGatewayError(r, 401, { error: 'unauthorized' }, 'Bearer');
        return;
    }

    var token = match[1].trim();
    var claims = {};
    try {
        var parts = token.split('.');
        if (parts.length !== 3 || !parts[1]) {
            throw new Error('Malformed JWT');
        }
        var payload = Buffer.from(parts[1], 'base64url').toString();
        claims = JSON.parse(payload);
    } catch (e) {
        r.error('Failed to decode JWT: ' + e.message);
        sendGatewayError(r, 401, { error: 'invalid_token' }, 'Bearer error="invalid_token"');
        return;
    }

    if (claims.exp && claims.exp < Math.floor(Date.now() / 1000)) {
        sendGatewayError(
            r,
            401,
            { error: 'token_expired' },
            'Bearer error="invalid_token", error_description="token expired"'
        );
        return;
    }

    // Read JSON body for write methods; NGINX caches it so proxy_pass still forwards it
    var parsedBody = null;
    if (r.method === 'POST' || r.method === 'PUT' || r.method === 'PATCH') {
        try {
            var rawBody = await r.readRequestText();
            if (rawBody && rawBody.trim().length > 0) {
                parsedBody = JSON.parse(rawBody);
            }
        } catch (e) {
            r.warn('Request body is not valid JSON: ' + e.message);
        }
    }

    var scopes = (claims.scope || '').split(' ').filter(Boolean);
    var roles = Array.isArray(claims.roles)
        ? claims.roles
        : (claims.role ? [claims.role] : []);

    var opaInput = {
        input: {
            method: r.method,
            path: r.uri,
            sub: claims.sub || '',
            roles: roles,
            scopes: scopes,
        },
    };

    if (claims.department) {
        opaInput.input.department = claims.department;
    }
    if (parsedBody !== null) {
        opaInput.input.body = parsedBody;
    }

    try {
        var resp = await r.subrequest('/opa-authz', {
            method: 'POST',
            body: JSON.stringify(opaInput),
        });

        if (resp.status !== 200) {
            r.error('OPA returned HTTP ' + resp.status + ': ' + resp.responseText);
            sendGatewayError(r, 500, { error: 'policy_check_failed' });
            return;
        }

        var opaResult = JSON.parse(resp.responseText);
        var result = opaResult.result || {};

        if (result.allow === true) {
            // Returning without r.return() lets NGINX continue to proxy_pass
            return;
        }

        var reasons = Array.isArray(result.deny) ? result.deny : [];

        r.warn('OPA denied: sub=' + (claims.sub || 'none')
            + ' roles=' + (roles.join(',') || 'none')
            + ' method=' + r.method
            + ' path=' + r.uri
            + (result.missing_scope ? ' missing_scope=' + result.missing_scope : '')
            + (reasons.length > 0 ? ' reasons=' + reasons.join('; ') : ''));

        if (result.missing_scope) {
            sendGatewayError(
                r,
                403,
                { error: 'insufficient_scope' },
                'Bearer error="insufficient_scope", scope="' + result.missing_scope + '"'
            );
        } else {
            var errPayload = { error: 'forbidden' };
            if (reasons.length > 0) {
                errPayload.reasons = reasons;
            }
            sendGatewayError(r, 403, errPayload);
        }
        return;
    } catch (e) {
        r.error('OPA call failed: ' + e.message);
        sendGatewayError(r, 500, { error: 'policy_check_failed' });
        return;
    }
}

export default { authorize };
