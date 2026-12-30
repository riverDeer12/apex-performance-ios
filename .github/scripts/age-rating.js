#!/usr/bin/env node
// Sets one answer of the App Store age rating (App Information -> Age Rating) through the App Store
// Connect API, e.g. "Messaging and Chat" = Yes, which Apple asked for in review on 30.12.2026
// (guideline 2.3.6: the app has a chat with the coach). Node 18+, no npm.
//
//   node .github/scripts/age-rating.js --bundle software.rdd.ApexPerformance --set messagingAndChat=true
//
// Prints every app info's current answers, then changes only the app info that can still be edited
// (the one of the version being prepared or rejected; the live one is read-only). An attribute Apple
// doesn't have is refused before anything is changed. Env ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_BASE64.
const crypto = require('crypto');

const arg = n => { const i = process.argv.indexOf('--' + n); return i > 0 ? process.argv[i + 1] : null; };
const b64url = o => Buffer.from(JSON.stringify(o)).toString('base64url');

function ascToken() {
  const id = process.env.ASC_KEY_ID, iss = process.env.ASC_ISSUER_ID;
  const pem = process.env.ASC_KEY || (process.env.ASC_KEY_BASE64 && Buffer.from(process.env.ASC_KEY_BASE64, 'base64').toString('utf8'));
  if (!id || !iss || !pem) throw new Error('missing ASC_KEY_ID, ASC_ISSUER_ID or ASC_KEY_BASE64');
  const now = Math.floor(Date.now() / 1000);
  const unsigned = b64url({ alg: 'ES256', kid: id, typ: 'JWT' }) + '.' + b64url({ iss, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1' });
  const sig = crypto.sign('sha256', Buffer.from(unsigned), { key: crypto.createPrivateKey(pem), dsaEncoding: 'ieee-p1363' });
  return unsigned + '.' + sig.toString('base64url');
}

async function api(path, method = 'GET', body = null) {
  const res = await fetch('https://api.appstoreconnect.apple.com' + path, {
    method,
    headers: { Authorization: 'Bearer ' + ascToken(), 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${method} ${path} -> HTTP ${res.status} ${text.slice(0, 500)}`);
  return text ? JSON.parse(text) : {};
}

// "messagingAndChat=true" -> ['messagingAndChat', true]; numbers and strings stay as given.
function parseSet(text) {
  const i = (text || '').indexOf('=');
  if (i < 1) throw new Error('--set needs attribute=value, e.g. messagingAndChat=true');
  const name = text.slice(0, i), raw = text.slice(i + 1);
  const value = raw === 'true' ? true : raw === 'false' ? false : raw;
  return [name, value];
}

(async () => {
  const bundle = arg('bundle');
  const [name, value] = parseSet(arg('set'));

  const apps = await api(`/v1/apps?filter[bundleId]=${encodeURIComponent(bundle)}`);
  const app = apps.data.find(a => a.attributes.bundleId === bundle);
  if (!app) throw new Error('no app with bundle ID ' + bundle);

  const infos = (await api(`/v1/apps/${app.id}/appInfos`)).data;
  let changed = 0;
  for (const info of infos) {
    const state = info.attributes.state || info.attributes.appStoreState;
    const declaration = (await api(`/v1/appInfos/${info.id}/ageRatingDeclaration`)).data;
    console.log(`App info ${info.id} (${state}): ${JSON.stringify(declaration.attributes)}`);

    if (!(name in declaration.attributes)) throw new Error(`Apple's age rating has no attribute ${name}; nothing changed`);
    if (['READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO'].includes(state)) continue;
    if (declaration.attributes[name] === value) { console.log(`${name} is already ${value}`); changed++; continue; }

    const updated = await api(`/v1/ageRatingDeclarations/${declaration.id}`, 'PATCH', {
      data: { type: 'ageRatingDeclarations', id: declaration.id, attributes: { [name]: value } },
    });
    console.log(`Changed ${name} to ${updated.data.attributes[name]} on app info ${info.id} (${state})`);
    changed++;
  }
  if (!changed) throw new Error('No app info can be edited (no version is being prepared or rejected)');
})().catch(e => { console.error(e.message); process.exit(1); });
