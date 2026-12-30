#!/usr/bin/env node
// Sends a rejected App Store review submission to Apple again, like "Resubmit to App Review" in App
// Store Connect. After a rejection Apple keeps the submission open (UNRESOLVED_ISSUES), so a new one
// can't be made ("A review submission is already in progress"): the open one is submitted again,
// with the version and build it already has. Node 18+, no npm.
//
//   node .github/scripts/resubmit-review.js --bundle software.rdd.ApexPerformance
//
// Env ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_BASE64. Changes nothing when no submission waits for this.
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
  if (!res.ok) throw new Error(`${method} ${path} -> HTTP ${res.status} ${text.slice(0, 4000)}`);
  return text ? JSON.parse(text) : {};
}

(async () => {
  const bundle = arg('bundle');
  const apps = await api(`/v1/apps?filter[bundleId]=${encodeURIComponent(bundle)}`);
  const app = apps.data.find(a => a.attributes.bundleId === bundle);
  if (!app) throw new Error('no app with bundle ID ' + bundle);

  const submissions = (await api(`/v1/reviewSubmissions?filter[app]=${app.id}&filter[platform]=IOS&limit=20`)).data;
  for (const s of submissions) console.log(`Submission ${s.id}: ${s.attributes.state} (${s.attributes.submittedDate || 'not submitted'})`);

  const open = submissions.filter(s => s.attributes.state === 'UNRESOLVED_ISSUES');
  if (open.length !== 1) throw new Error(`Expected one rejected submission (UNRESOLVED_ISSUES), found ${open.length}; nothing changed`);
  const submission = open[0];

  // What it holds: the App Store version, e.g. 1.27 with its build.
  const items = (await api(`/v1/reviewSubmissions/${submission.id}/items?include=appStoreVersion`)).included || [];
  for (const v of items.filter(x => x.type === 'appStoreVersions'))
    console.log(`Holds App Store version ${v.attributes.versionString} (${v.attributes.appStoreState || v.attributes.appVersionState})`);

  const updated = await api(`/v1/reviewSubmissions/${submission.id}`, 'PATCH', {
    data: { type: 'reviewSubmissions', id: submission.id, attributes: { submitted: true } },
  });
  console.log(`Submission ${submission.id} is now ${updated.data.attributes.state}`);
})().catch(e => { console.error(e.message); process.exit(1); });
