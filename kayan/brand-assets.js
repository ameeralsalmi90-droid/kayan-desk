// The KAYAN DESK identity, drawn from one set of measurements (the official KAYAN lockup, with DESK in place of ERP).
//   node kayan/brand-assets.js                 writes the SVG files: logos, marks, program icon, installer icon
//   flutter test --update-goldens test/kd_brand_test.dart   draws them as pictures in test/brand
//   node kayan/brand-assets.js <test/brand>    copies the pictures here and packs kayan.ico and setup.ico
const fs = require('fs'), path = require('path');
const here = f => path.join(__dirname, f);
const GOLD = '#e2b857', LINE = '#c89a3a', PLUM = '#2b103b';

// ---- shapes, in the pixels of the 1080 x 1080 original ----
const STEM = 'M149 398H183.500V553.500H149Z';
const BAR = 'M190.500 398H201.300V553.500H190.500Z';
const LEAF = 'M282 398V421A51 51 0 0 1 231 472H208A74 74 0 0 1 282 398Z';
const LEAF2 = 'M282 553.500V530A51 51 0 0 0 231 479H208A74 74 0 0 0 282 553.500Z';
const A = x => `M${x + 61.5} 398H${x + 94}L${x + 155.5} 553.500H${x + 125}L${x + 77.8} 440L${x + 31} 553.500H${x}Z`;
const Y = 'M465 398H497.500L538 464.500L578.500 398H611L552.200 491.500V553.500H523V491.500Z';
const N = 'M801 398H833L903 501V398H931.500V553.500H899.500L829 450.500V553.500H801Z';
const AYAN = A(301.5) + Y + A(618.5) + N;
// DESK: same height (39), weight (8.3) and spacing as the letters of the original second line; returns shapes from x = 0
const D = 'M0 0H14A19.500 19.500 0 0 1 14 39H0ZM8.500 8.300V30.700H13.500A11.200 11.200 0 0 0 13.500 8.300Z';
const E = 'M46 0H70V8.300H54.500V15.400H67.500V23.400H54.500V30.700H70V39H46Z';
const S = '<path d="M107.500 8.600C105 5.600 101.500 4.200 97.700 4.200C92.600 4.200 89.200 6.900 89.200 11C89.200 21.500 108.300 16.200 108.300 27.600C108.300 32 104.500 34.800 98.900 34.800C94.300 34.800 90.300 33 87.300 29.600" fill="none" stroke="@" stroke-width="8.300"/>';
const K = 'M126 0H134.500V15.600L147 0H157.300L142.600 18L158.300 39H148L136.900 23.700L134.500 26.600V39H126Z';
const DESK = c => `<path fill-rule="evenodd" fill="${c}" d="${D}${E}${K}"/>` + S.replace('@', c);
const DESK_W = 158.3;

const barFill = id => `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c99c3d"/><stop offset=".5" stop-color="#efd99e"/><stop offset="1" stop-color="#c99c3d"/></linearGradient>`;
const mark = ink => `<path fill="${ink}" d="${STEM}${LEAF}${LEAF2}"/><path fill="url(#g)" d="${BAR}"/>`;
const svg = (box, body, defs = '') =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box}" role="img" aria-label="KAYAN DESK">\n  <defs>${barFill('g')}${defs}</defs>\n  ${body}\n</svg>\n`;

// the full lockup, exactly as the original
const lockup = ink => mark(ink) + `<path fill="${ink}" d="${AYAN}"/>` +
  `<g transform="translate(146 623)">${DESK(GOLD)}</g><path fill="${LINE}" d="M${146 + DESK_W + 19} 640.700H931.500V643.300H${146 + DESK_W + 19}Z"/>`;
// the program's 54-pixel bar: the same letters, second line closer and larger, or DESK could not be read there
const small = (ink, gold) => mark(ink) + `<path fill="${ink}" d="${AYAN}"/>` +
  `<g transform="translate(149 588) scale(1.42)">${DESK(gold)}</g><path fill="${gold}" d="M${149 + DESK_W * 1.42 + 24} 613H931.500V618.500H${149 + DESK_W * 1.42 + 24}Z"/>`;

// ---- icons, 256 x 256 ----
const BG = '<radialGradient id="b" gradientUnits="userSpaceOnUse" cx="128" cy="63" r="205"><stop offset="0" stop-color="#5a2f66"/><stop offset=".55" stop-color="#2f1240"/><stop offset="1" stop-color="#170b2d"/></radialGradient>';
const EDGE = '<linearGradient id="e" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#efd99e"/><stop offset="1" stop-color="#8f6a24"/></linearGradient>';
const tile = '<rect x="4" y="4" width="248" height="248" rx="56" fill="url(#b)"/><rect x="6.500" y="6.500" width="243" height="243" rx="53.500" fill="none" stroke="url(#e)" stroke-width="3" opacity=".75"/>';
const tileSmall = '<rect width="256" height="256" rx="48" fill="url(#b)"/>';
const at = (s, cx, cy) => `translate(${cx} ${cy}) scale(${s}) translate(-215.500 -475.750)`;
// the program's icon on the desktop: DESK under the mark, thin, dark gold
const DARK_GOLD = '#c89a3a';
const NAME = `<g transform="translate(68.500 187)" fill="none" stroke="${DARK_GOLD}" stroke-width="4.600"><path d="M2.300 2.300H8A11.700 11.700 0 0 1 8 25.700H2.300Z"/>` +
  '<path d="M51.500 2.300H35.300V25.700H51.500M35.300 14H49.500"/><path d="M83.500 6.300C81.500 3.600 78.800 2.300 75.800 2.300C71.800 2.300 69 4.600 69 8C69 15.800 84 11.800 84 20C84 23.400 80.800 25.700 76.300 25.700C72.800 25.700 69.800 24.200 68 21.300"/>' +
  '<path d="M101.300 0V28M117.500 1.500L102 16M107.300 11.300L118 26.700"/></g>';
// 48 pixels, the usual desktop size: mark and letters on whole pixels (the box is 48 wide here)
const P48 = `<g transform="scale(5.33333)"><path fill="#fff" d="M14 7H19V31H14Z"/><path fill="${GOLD}" d="M20 7H22V31H20Z"/>` +
  '<path fill="#fff" d="M34 7V11A7.500 7.500 0 0 1 26.500 18.500H23A11 11.500 0 0 1 34 7ZM34 31V27A7.500 7.500 0 0 0 26.500 19.500H23A11 11.500 0 0 0 34 31Z"/>' +
  `<path fill="${DARK_GOLD}" d="M10 35H13V36H11V41H13V42H10ZM13 35.500H14V36H15V41H14V41.500H13V41H14V36H13ZM18 35H22V36H19V38H21.500V39H19V41H22V42H18ZM26 35H30V36H26ZM25 36H26V38H25ZM26 38H29V39H26ZM29 39H30V41H29ZM25 41H29V42H25ZM33 35H34V42H33Z"/>` +
  `<path fill="none" stroke="${DARK_GOLD}" stroke-width="1.100" d="M37.600 35.200L34.200 38.600M35 38L37.800 41.800"/></g>`;
// 16 to 32 pixels: the gold bar and the gaps are wider, or they would melt into the leaves
const TINY = `<path fill="#fff" d="M48 40H88V216H48Z"/><path fill="${GOLD}" d="M104 40H120V216H104Z"/>` +
  '<path fill="#fff" d="M216 40V72A48 48 0 0 1 168 120H136A80 80 0 0 1 216 40ZM216 216V184A48 48 0 0 0 168 136H136A80 80 0 0 0 216 216Z"/>';
// 16 pixels: every edge on a whole pixel (one pixel = 16 units)
const DOT = `<path fill="#fff" d="M48 32H80V224H48Z"/><path fill="${GOLD}" d="M96 32H112V224H96Z"/>` +
  '<path fill="#fff" d="M208 32V72A48 48 0 0 1 160 120H128A84 88 0 0 1 208 32ZM208 224V184A48 48 0 0 0 160 136H128A84 88 0 0 0 208 224Z"/>';
const DOT_SETUP = `<path fill="#fff" d="M32 32H64V176H32Z"/><path fill="${GOLD}" d="M80 32H96V176H80Z"/><path fill="#fff" d="M192 32V64A40 40 0 0 1 152 96H112A80 64 0 0 1 192 32Z"/>` +
  `<circle cx="176" cy="176" r="80" fill="${GOLD}"/><path fill="${PLUM}" d="M160 128H192V176H224L176 224L128 176H160Z"/>`;
// the installer: the same tile and mark, with a gold seal that says "download and install"
const seal = (cx, cy, r, w) => `<circle cx="${cx}" cy="${cy}" r="${r + w * 0.7}" fill="#1c0c30"/><circle cx="${cx}" cy="${cy}" r="${r}" fill="url(#s)"/>` +
  `<g transform="translate(${cx} ${cy}) scale(${r / 46})" fill="none" stroke="${PLUM}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"><path d="M0 -25V9M-15 -5L0 10L15 -5M-20 24H20"/></g>`;
const SEAL = '<linearGradient id="s" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f6e6b8"/><stop offset=".5" stop-color="#e2b857"/><stop offset="1" stop-color="#b98a2e"/></linearGradient>';

const files = {
  'logo.svg': svg('142 394 794 272', lockup(PLUM)),
  'logo-dark.svg': svg('142 394 794 272', lockup('#ffffff')),
  'logo-bar.svg': svg('149 398 782.500 246', small(PLUM, '#a8772e')),
  'logo-bar-dark.svg': svg('149 398 782.500 246', small('#ffffff', GOLD)),
  'icon.svg': svg('137.750 398 155.500 155.500', mark(PLUM)),
  'icon-dark.svg': svg('137.750 398 155.500 155.500', mark('#ffffff')),
  'app-icon.svg': svg('0 0 256 256', `${tile}<g transform="${at(0.8, 128, 105)}">${mark('#ffffff')}</g>${NAME}`, BG + EDGE),
  'app-icon-small.svg': svg('0 0 256 256', tileSmall + TINY, BG),
  'app-icon-48.svg': svg('0 0 256 256', tileSmall + P48, BG),
  'app-icon-16.svg': svg('0 0 256 256', tileSmall + DOT, BG),
  'setup-icon-16.svg': svg('0 0 256 256', tileSmall + DOT_SETUP, BG),
  'setup-icon.svg': svg('0 0 256 256', `${tile}<g transform="${at(0.9, 109, 109)}">${mark('#ffffff')}</g>${seal(186, 186, 46, 8.5)}`, BG + EDGE + SEAL),
  'setup-icon-small.svg': svg('0 0 256 256', `${tileSmall}<g transform="translate(-14 -14) scale(.9)">${TINY}</g>${seal(178, 178, 66, 13)}`, BG + SEAL),
};

const from = process.argv[2];
if (!from) {
  for (const [f, s] of Object.entries(files)) fs.writeFileSync(here(f), s);
  console.log(Object.keys(files).join(' '));
} else {
  for (const f of ['logo.png', 'icon.png']) fs.copyFileSync(path.join(from, f), here(f));
  const SIZES = [256, 128, 96, 64, 48, 32, 16];
  for (const name of ['kayan', 'setup']) {
    const pics = SIZES.map(n => fs.readFileSync(path.join(from, `${name}-${n}.png`)));
    const head = Buffer.alloc(6 + 16 * SIZES.length);
    head.writeUInt16LE(1, 2);
    head.writeUInt16LE(SIZES.length, 4);
    let off = head.length;
    SIZES.forEach((n, i) => {
      const o = 6 + 16 * i;
      head[o] = head[o + 1] = n & 255;
      head.writeUInt16LE(1, o + 4);
      head.writeUInt16LE(32, o + 6);
      head.writeUInt32LE(pics[i].length, o + 8);
      head.writeUInt32LE(off, o + 12);
      off += pics[i].length;
    });
    fs.writeFileSync(here(`${name}.ico`), Buffer.concat([head, ...pics]));
  }
  for (const [d, n] of [['mdpi', 48], ['hdpi', 72], ['xhdpi', 96], ['xxhdpi', 144], ['xxxhdpi', 192]]) {
    const to = here('android/res/mipmap-' + d);
    fs.mkdirSync(to, { recursive: true });
    for (const f of ['ic_launcher', 'ic_launcher_round']) fs.copyFileSync(path.join(from, `android-${n}.png`), path.join(to, f + '.png'));
  }
  console.log('kayan.ico setup.ico icon.png logo.png android/res/mipmap-*');
}

// ---- Android: the same mark as vector drawings (kayan/android/res); the home screen crops them to its own shape ----
if (!from) {
  const dir = path.join(__dirname, 'android/res/drawable');
  fs.mkdirSync(dir, { recursive: true });
  const vec = (size, box, body) => '<?xml version="1.0" encoding="utf-8"?>\n<!-- written by kayan/brand-assets.js -->\n' +
    `<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="${size}dp" android:height="${size}dp" android:viewportWidth="${box}" android:viewportHeight="${box}">\n${body}\n</vector>\n`;
  const p = (c, d) => `<path android:fillColor="${c}" android:pathData="${d}"/>`;
  const placed = (s, c, inner) => `<group android:scaleX="${s}" android:scaleY="${s}" android:translateX="${(c - 215.5 * s).toFixed(3)}" android:translateY="${(c - 475.75 * s).toFixed(3)}">${inner}</group>`;
  const art = (ink, bar) => p(ink, STEM) + p(ink, LEAF) + p(ink, LEAF2) + p(bar, BAR);
  const tiny = (ink, bar) => p(ink, 'M48 40H88V216H48Z') + p(bar, 'M104 40H120V216H104Z') +
    p(ink, 'M216 40V72A48 48 0 0 1 168 120H136A80 80 0 0 1 216 40Z') + p(ink, 'M216 216V184A48 48 0 0 0 168 136H136A80 80 0 0 0 216 216Z');
  // 108 units, of which only the middle circle of 66 is always visible
  fs.writeFileSync(path.join(dir, 'ic_kayan_fg.xml'), vec(108, 108, placed(0.275, 54, art('#FFFFFF', GOLD))));
  fs.writeFileSync(path.join(dir, 'ic_kayan_mono.xml'), vec(108, 108, placed(0.275, 54, art('#FFFFFF', '#FFFFFF'))));
  fs.writeFileSync(path.join(dir, 'ic_stat_kayan.xml'), vec(24, 256, tiny('#FFFFFF', '#FFFFFF')));
  fs.writeFileSync(path.join(dir, 'floating_window.xml'), vec(320, 256, p(PLUM, 'M128 0A128 128 0 0 1 128 256A128 128 0 0 1 128 0Z') +
    `<group android:pivotX="128" android:pivotY="128" android:scaleX="0.62" android:scaleY="0.62">${tiny('#FFFFFF', GOLD)}</group>`));
  fs.writeFileSync(path.join(dir, 'ic_kayan_bg.xml'), '<?xml version="1.0" encoding="utf-8"?>\n<!-- written by kayan/brand-assets.js -->\n' +
    '<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle"><gradient android:type="linear" android:angle="270" android:startColor="#5A2F66" android:centerColor="#2F1240" android:endColor="#170B2D"/></shape>\n');
}
