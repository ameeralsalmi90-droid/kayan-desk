// Stops a customer build that could show invented cameras, invented payments or an open door to real ones.
// node kayan/check-customer.js   (also a step before every build)
'use strict';
const fs = require('fs'), path = require('path'), here = __dirname, bad = [];
const read = f => fs.readFileSync(path.join(here, f), 'utf8');
const all = d => fs.readdirSync(path.join(here, d), { withFileTypes: true }).flatMap(e => e.isDirectory() ? all(d + '/' + e.name) : [d + '/' + e.name]);
const core = read('vision/kv_core.dart');
if (!core.includes('const bool kKvRealSources = false;')) bad.push('real cameras are switched on');
if (!core.includes("const bool kKvLabBuild = bool.fromEnvironment('KAYAN_VISION_LAB');") || !core.includes('bool kvLabAllowed = kKvLabBuild;')) bad.push('the laboratory lock was changed');
for (const f of ['home', 'vision', 'plans'].flatMap(all)) {
  const s = read(f);
  if (/kvLabAllowed\s*=(?!=)/.test(s) && !f.endsWith('kv_core.dart')) bad.push(f + ' opens the laboratory');
  if (/Invented-Pass|BEGIN (RSA |EC )?PRIVATE KEY/.test(s)) bad.push(f + ' holds a trial password or a private key');
}
const wf = path.join(here, '..', '.github', 'workflows');
for (const f of fs.existsSync(wf) ? fs.readdirSync(wf) : []) if (fs.readFileSync(path.join(wf, f), 'utf8').includes('KAYAN_VISION_LAB')) bad.push(f + ' builds the laboratory');
if (bad.length) { console.error('NOT a customer build:\n- ' + bad.join('\n- ')); process.exit(1); }
console.log('Customer build: no laboratory, no invented data, no real cameras.');
