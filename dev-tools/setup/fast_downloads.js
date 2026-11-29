/* Verify game-issued tickets before nginx opens any map or mod file. */
import fs from 'fs';

const keyBytes = fs.readFileSync('/run/opencj/download-key');
const ticketLifetimeSeconds = 900;
const allowedPath = /^\/(?:usermaps\/[A-Za-z0-9_]+|mods\/opencj)\/[A-Za-z0-9_][A-Za-z0-9_.-]*\.(?:ff|iwd)$/;

async function download(request) {
    const path = request.uri;
    const expiryText = request.args.e;
    const signatureText = request.args.s;
    if (path.length > 129 || !allowedPath.test(path)) {
        request.return(404);
        return;
    }
    if (typeof expiryText !== 'string' || !/^[0-9]{10}$/.test(expiryText) ||
        typeof signatureText !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(signatureText)) {
        request.return(403);
        return;
    }
    const expiry = Number(expiryText);
    const now = Math.floor(Date.now() / 1000);
    if (expiry < now || expiry > now + ticketLifetimeSeconds) {
        request.return(403);
        return;
    }
    const signature = Buffer.from(signatureText, 'base64url');
    if (signature.length !== 32 || signature.toString('base64url') !== signatureText) {
        request.return(403);
        return;
    }
    const message = Buffer.from(expiryText + '\n' + request.remoteAddress + '\n' + path);
    // WebCrypto performs HMAC verification; do not compare signatures with string equality.
    const key = await crypto.subtle.importKey('raw', keyBytes,
                                              {name: 'HMAC', hash: 'SHA-256'}, false, ['verify']);
    const valid = await crypto.subtle.verify('HMAC', key, signature, message);
    if (!valid) {
        request.return(403);
        return;
    }
    request.internalRedirect('/__authorized' + path);
}

export default {download};
