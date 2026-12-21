// Makes latest.json for a KAYAN DESK release: node kayan/sign-release.js <dir with the two exes>
// The private key stays outside the repository (~/.kayan-desk/update-signing.pem).
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto'), os = require('os');
const dir = process.argv[2];
const version = process.argv[3] || fs.readFileSync(path.join(__dirname, 'VERSION'), 'utf8').trim();
const key = fs.readFileSync(path.join(os.homedir(), '.kayan-desk', 'update-signing.pem'));
const out = { version };
for (const [edition, file] of [['tech', `KAYAN-DESK-${version}-x64-install.exe`], ['client', `KAYAN-DESK-Client-${version}-x64-install.exe`]]) {
  const sha256 = crypto.createHash('sha256').update(fs.readFileSync(path.join(dir, file))).digest('hex');
  const payload = `kayan-desk|${version}|${edition}|${file}|${sha256}`;
  const sig = crypto.sign('sha256', Buffer.from(payload, 'utf8'), { key, padding: crypto.constants.RSA_PKCS1_PADDING }).toString('base64');
  out[edition] = { file, sha256, sig };
}
fs.writeFileSync(path.join(dir, 'latest.json'), JSON.stringify(out, null, 2));
console.log('latest.json written for', version);
