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

    var opaInput = {
        input: {
            method: r.method,
            path: r.uri,
            token: {
                sub: claims.sub || '',
                role: claims.role || '',
                department: claims.department || '',
            },
        },
    };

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
            + ' role=' + (claims.role || 'none')
            + ' method=' + r.method
            + ' path=' + r.uri
            + (reasons.length > 0 ? ' reasons=' + reasons.join('; ') : ''));

        var errPayload = { error: 'forbidden' };
        if (reasons.length > 0) {
            errPayload.reasons = reasons;
        }
        sendGatewayError(r, 403, errPayload);
        return;
    } catch (e) {
        r.error('OPA call failed: ' + e.message);
        sendGatewayError(r, 500, { error: 'policy_check_failed' });
        return;
    }
}

export default { authorize };
