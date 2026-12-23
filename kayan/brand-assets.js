// Packs the pictures drawn by test/kd_brand_test.dart: node brand-assets.js <folder with app-*.png and logo.png>
const fs = require('fs'), path = require('path');
const dir = process.argv[2], at = n => path.join(dir, n);
const sizes = [16, 20, 24, 32, 48, 64, 128, 256];
const png = sizes.map(s => fs.readFileSync(at(`app-${s}.png`)));
const head = Buffer.alloc(6 + 16 * sizes.length);
head.writeUInt16LE(1, 2); head.writeUInt16LE(sizes.length, 4);
let off = head.length;
sizes.forEach((s, i) => {
  const o = 6 + 16 * i;
  head[o] = s % 256; head[o + 1] = s % 256;
  head.writeUInt16LE(1, o + 4); head.writeUInt16LE(32, o + 6);
  head.writeUInt32LE(png[i].length, o + 8); head.writeUInt32LE(off, o + 12);
  off += png[i].length;
});
fs.writeFileSync(path.join(__dirname, 'kayan.ico'), Buffer.concat([head, ...png]));
fs.copyFileSync(at('app-256.png'), path.join(__dirname, 'icon.png'));
fs.copyFileSync(at('logo.png'), path.join(__dirname, 'logo.png'));
