// Copies the logo picture drawn by test/kd_brand_test.dart: node brand-assets.js <folder with logo.png>
// icon.svg, icon-dark.svg, icon.png and kayan.ico are the official KAYAN marks, the same files as in KAYAN ZATKA.
const fs = require('fs'), path = require('path');
fs.copyFileSync(path.join(process.argv[2], 'logo.png'), path.join(__dirname, 'logo.png'));
