/*
 * Mock REST API in NJS serving POST /api/transfers.
 */

function sendJson(r, status, payload) {
    r.headersOut['Content-Type'] = 'application/json';
    r.return(status, JSON.stringify(payload));
}

async function handleTransfers(r) {
    if (r.method !== 'POST') {
        sendJson(r, 405, { error: 'method_not_allowed', method: r.method });
        return;
    }

    var body = {};
    try {
        var raw = await r.readRequestText();
        if (raw && raw.trim()) {
            body = JSON.parse(raw);
        }
    } catch (e) {
        sendJson(r, 400, { error: 'invalid_json', message: e.message });
        return;
    }

    sendJson(r, 201, {
        transfer_id: 'tx-1001',
        status: 'approved',
        amount: body.amount,
        currency: body.currency || 'USD',
    });
}

function handleInfo(r) {
    sendJson(r, 200, {
        status: 'ok',
        service: 'mock-rest-api',
        endpoints: ['/api/transfers', '/health'],
    });
}

export default { handleTransfers, handleInfo };
