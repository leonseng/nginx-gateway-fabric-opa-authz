/*
 * Mock REST API in NJS serving /api/transfers (GET, POST).
 */

var TRANSFERS = [
    {
        transfer_id: 'tx-1000',
        to_account: 'vendor-cloud-01',
        amount: 750,
        currency: 'USD',
        department: 'engineering',
        status: 'completed',
    },
];

function sendJson(r, status, payload) {
    r.headersOut['Content-Type'] = 'application/json';
    r.return(status, JSON.stringify(payload));
}

async function handleTransfers(r) {
    if (r.method === 'GET') {
        sendJson(r, 200, { transfers: TRANSFERS });
        return;
    }

    if (r.method === 'POST') {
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
            to_account: body.to_account || 'acct-default',
            amount: body.amount,
            currency: body.currency || 'USD',
            department: body.department || '',
        });
        return;
    }

    sendJson(r, 405, { error: 'method_not_allowed', method: r.method });
}

function handleInfo(r) {
    sendJson(r, 200, {
        status: 'ok',
        service: 'mock-rest-api',
        endpoints: ['/api/transfers', '/health'],
    });
}

export default { handleTransfers, handleInfo };
