// KAYAN DESK phase A: lock the settings, safe defaults, no RustDesk leftovers, customer edition.
// Every edit must match exactly once (or the stated count), otherwise the build stops here.
'use strict';
const fs = require('fs');
const SERVER = process.env.KD_SERVER, PUBKEY = process.env.KD_PUBKEY;
const REPO = 'https://github.com/ameeralsalmi90-droid/kayan-desk';
if (!SERVER || !PUBKEY) throw new Error('KD_SERVER / KD_PUBKEY missing');

function edit(file, fn) {
  const raw = fs.readFileSync(file, 'utf8');
  const crlf = raw.includes('\r\n');
  let s = raw.replace(/\r\n/g, '\n');
  s = fn(s);
  fs.writeFileSync(file, crlf ? s.replace(/\n/g, '\r\n') : s);
}
function rep(s, from, to, count = 1) {
  const n = s.split(from).length - 1;
  if (n !== count) throw new Error(`expected ${count}× but found ${n}×: ${from.slice(0, 90)}`);
  return s.split(from).join(to);
}
function repRe(s, re, to, count = 1) {
  const n = (s.match(new RegExp(re.source, re.flags.includes('g') ? re.flags : re.flags + 'g')) || []).length;
  if (n !== count) throw new Error(`expected ${count}× but found ${n}×: ${re}`);
  return s.replace(re, to);
}
const map = pairs => 'RwLock::new(HashMap::from([' +
  pairs.map(([k, v]) => `("${k}".to_owned(), "${v}".to_owned())`).join(', ') + ']))';
const decl = name => `pub static ref ${name}: RwLock<HashMap<String, String>> = Default::default();`;
const declTo = (name, init) => `pub static ref ${name}: RwLock<HashMap<String, String>> = ${init};`;

// ---------- 1. settings (libs/hbb_common/src/config.rs) ----------
edit('libs/hbb_common/src/config.rs', s => {
  // locked: the customer can never change these
  s = rep(s, decl('OVERWRITE_SETTINGS'), declTo('OVERWRITE_SETTINGS', map([
    ['approve-mode', 'click'],                 // every session needs the customer's «Accept»
    ['verification-method', 'use-temporary-password'],
    ['custom-rendezvous-server', SERVER],      // our server as a setting too, so the API never falls back to admin.rustdesk.com
    ['relay-server', SERVER],
    ['key', PUBKEY],
    ['direct-server', 'N'],                    // no direct IP access around our server
    ['enable-lan-discovery', 'N'],
    ['allow-remote-config-modification', 'N'],
    ['allow-auto-update', 'N'],                // RustDesk's own updater: off (KAYAN updates come from the portal)
  ])));
  // defaults the customer may still turn on: camera, terminal, TCP tunnel, remote printer start off
  s = rep(s, decl('DEFAULT_SETTINGS'), declTo('DEFAULT_SETTINGS', map([
    ['enable-camera', 'N'], ['enable-terminal', 'N'], ['enable-tunnel', 'N'], ['enable-remote-printer', 'N'],
  ])));
  s = rep(s, decl('DEFAULT_LOCAL_SETTINGS'), declTo('DEFAULT_LOCAL_SETTINGS', map([
    ['lang', 'ar'], ['theme', 'light'],        // Arabic and light, like the other KAYAN systems
  ])));
  s = rep(s, decl('BUILTIN_SETTINGS'), declTo('BUILTIN_SETTINGS', map([
    ['hide-powered-by-me', 'Y'], ['hide-server-settings', 'Y'], ['hide-proxy-settings', 'Y'],
    ['hide-websocket-settings', 'Y'], ['hide-remote-printer-settings', 'Y'], ['hide-stop-service', 'Y'],
    ['disable-change-id', 'Y'], ['disable-change-permanent-password', 'Y'], ['disable-unlock-pin', 'Y'],
  ])));
  s = rep(s, decl('HARD_SETTINGS'), declTo('HARD_SETTINGS', 'RwLock::new(kayan_hard_settings())'));
  s += `
// KAYAN DESK: no account / address book until KAYAN's own API server exists (they would talk to RustDesk's).
// The customer edition ships a "kayan-client.flag" file next to the exe (the installer copies the whole
// folder, so it stays after installation): it shows only the customer's ID, nothing to connect out.
fn kayan_hard_settings() -> HashMap<String, String> {
    let mut m = HashMap::from([
        ("disable-account".to_owned(), "Y".to_owned()),
        ("disable-ab".to_owned(), "Y".to_owned()),
    ]);
    let client = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.join("kayan-client.flag")))
        .map_or(false, |f| f.exists());
    if client {
        m.insert("conn-type".to_owned(), "incoming".to_owned());
    }
    m
}
`;
  return s;
});

// ---------- 2. renaming the exe must not point it at another server ----------
edit('src/platform/windows.rs', s => rep(s,
  `        exe = portable_exe;
    }
    get_custom_server_from_string(&exe)
}`,
  `        exe = portable_exe;
    }
    // KAYAN DESK: the server is built in; a file name such as "...host=x.x.x.x.exe" must not change it.
    let _ = exe;
    Err(anyhow!("KAYAN DESK: server settings from the file name are disabled"))
}`));

// ---------- 3. the name shown in texts: KAYAN DESK / كيان ديسك ----------
edit('src/lang.rs', s => rep(s,
  `                let app_name = crate::get_app_name();
                if !app_name.contains("RustDesk") {`,
  `                let app_name = "KAYAN DESK".to_owned();
                if !app_name.contains("RustDesk") {`));

edit('src/lang/ar.rs', s => {
  const fixes = [
    ['RustDesk', 'كيان ديسك'], ['الاعدادات', 'الإعدادات'], ['اعدادات', 'إعدادات'],
    ['اعداة', 'إعادة'], ['اعادة', 'إعادة'], ['للاسف', 'للأسف'],
  ];
  const own = {
    Settings: 'الإعدادات',
    Slogan_tip: 'الدعم عن بعد بأمان، وبموافقة العميل في كل جلسة.',
    empty_recent_tip: 'لا توجد جلسات سابقة بعد.\\nأدخل معرّف الجهاز في الأعلى لبدء جلسة.',
  };
  let changed = 0;
  s = s.replace(/^(\s*\(")((?:[^"\\]|\\.)*)(",\s*")((?:[^"\\]|\\.)*)("\),?)$/gm, (all, a, key, mid, val, end) => {
    let v = own[key] !== undefined ? own[key] : val;
    for (const [f, t] of fixes) v = v.split(f).join(t);
    v = v.replace(/(^|\s)ادخل/g, '$1أدخل');
    if (v !== val) changed++;
    return a + key + mid + v + end;
  });
  if (changed < 30) throw new Error('ar.rs: only ' + changed + ' strings changed');
  if (/RustDesk/.test(s.replace(/^\s*\("[^"]*RustDesk[^"]*",/gm, ''))) throw new Error('ar.rs: RustDesk left in a value');
  return s;
});

// ---------- 4. screens ----------
edit('flutter/lib/desktop/pages/desktop_setting_page.dart', s => {
  // About: source code link (AGPL) instead of rustdesk.com privacy/website; KAYAN card
  s = rep(s, `launchUrlString('https://rustdesk.com/privacy.html');`, `launchUrlString('${REPO}');`);
  s = rep(s, `translate('Privacy Statement'),`, `'KAYAN DESK — Source code (AGPL-3.0)',`);
  s = repRe(s, /              InkWell\(\n                  onTap: \(\) \{\n                    launchUrlString\('https:\/\/rustdesk\.com'\);\n[\s\S]*?\.marginSymmetric\(vertical: 4\.0\)\),\n/, '');
  s = rep(s, `'Copyright © \${DateTime.now().toString().substring(0, 4)} Purslane Tech Pte. Ltd.\\n$license'`,
    `'KAYAN DESK © \${DateTime.now().toString().substring(0, 4)} KAYAN\\nBased on RustDesk © Purslane Tech Pte. Ltd. — AGPL-3.0\\n$license'`);
  // the selected settings tab and the title: theme colour (gold on dark, purple on light), never dark-on-dark
  s = rep(s, `color: selected ? _accentColor : null`, `color: selected ? Theme.of(context).colorScheme.primary : null`, 3);
  s = rep(s, `      style: const TextStyle(
        color: _accentColor,
        fontSize: _kTitleFontSize,`, `      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontSize: _kTitleFontSize,`);
  return s;
});
edit('flutter/lib/desktop/widgets/tabbar_widget.dart', s => rep(s, `"RustDesk",\n                              style: TextStyle(fontSize: 13),`, `"KAYAN DESK",\n                              style: TextStyle(fontSize: 13),`));
edit('flutter/lib/desktop/pages/install_page.dart', s => rep(s, `'https://rustdesk.com/privacy.html'`, `'${REPO}'`, 2));
// blues written in lower case escaped the first colour pass
for (const f of ['flutter/lib/desktop/pages/desktop_setting_page.dart', 'flutter/lib/desktop/pages/server_page.dart']) {
  edit(f, s => s.replace(/0x[fF]{2}2c8cff/g, '0xFF4F1D63').replace(/0x[fF]{2}0071ff/g, '0xFF4F1D63'));
}
for (const f of ['flutter/lib/desktop/pages/desktop_setting_page.dart', 'flutter/lib/desktop/pages/server_page.dart']) {
  if (/0x[fF]{2}(2c8cff|0071ff)/i.test(fs.readFileSync(f, 'utf8'))) throw new Error('blue left in ' + f);
}

// ---------- 5. KAYAN look: cream pages, purple side panel, gold ID, white connect card ----------
edit('libs/hbb_common/src/config.rs', s => rep(s, decl('OVERWRITE_LOCAL_SETTINGS'),
  declTo('OVERWRITE_LOCAL_SETTINGS', map([['disable-discovery-panel', 'Y']]))));  // LAN discovery is off, so no empty tab
edit('flutter/lib/common.dart', s => {
  s = rep(s, 'static const Color grayBg = Color(0xFFEFEFF2);', 'static const Color grayBg = Color(0xFFF3EEE8);');
  s = rep(s, 'static const Color border = Color(0xFFCCCCCC);', 'static const Color border = Color(0xFFDDD3C8);');
  const a = s.indexOf('static ThemeData lightTheme'), b = s.indexOf('static ThemeData darkTheme');
  if (a < 0 || b < a) throw new Error('lightTheme block');
  let L = s.slice(a, b);
  L = rep(L, 'hoverColor: Color.fromARGB(255, 224, 224, 224),', 'hoverColor: Color(0xFFF4ECF7),');
  L = rep(L, 'scaffoldBackgroundColor: Colors.white,', 'scaffoldBackgroundColor: Color(0xFFF7F4F0),');
  L = rep(L, 'hintColor: Color(0xFFAAAAAA),', 'hintColor: Color(0xFF988DA0),');
  L = L.split('Colors.black87').join('Color(0xFF241A2B)');
  s = s.slice(0, a) + L + s.slice(b);
  return s + fs.readFileSync('kayan/ui.dart', 'utf8');
});
edit('flutter/lib/desktop/pages/desktop_home_page.dart', s => {
  s = rep(s, '        buildLeftPane(context),\n', '        Theme(data: kdSideTheme(context), child: Builder(builder: (context) => buildLeftPane(context))),\n');
  s = rep(s, `        width: isIncomingOnly ? 280.0 : 200.0,
        color: Theme.of(context).colorScheme.background,`, `        width: isIncomingOnly ? 300.0 : 250.0,
        color: kdSide,`);
  // side panel: logo, ID card, approval line, (install/permission cards), footer. Nothing else.
  s = repRe(s, /      Align\(\n        alignment: Alignment\.center,\n        child: loadLogo\(\),\n      \),\n/, '      kdBrand(),\n');
  s = rep(s, '      Align(alignment: Alignment.center, child: kdLangToggle()),\n', '');
  s = rep(s, '      buildTip(context),\n', '');
  s = rep(s, '      if (!isOutgoingOnly) buildIDBoard(context),\n', '      if (!isOutgoingOnly) kdIdCard(),\n');
  s = rep(s, '      if (!isOutgoingOnly) buildPasswordBoard(context),\n', '      if (!isOutgoingOnly) kdSafetyNote(),\n');
  s = rep(s, '    if (isIncomingOnly) {\n      children.addAll([', '    if (isIncomingOnly && kdLegacyStatus) {\n      children.addAll([');
  s = rep(s, '                Expanded(child: Container())\n', '                Expanded(child: Container()),\n                kdSideFooter(onSettings: isIncomingOnly ? null : () => DesktopTabPage.onAddSetting()),\n');
  return s;
});
edit('flutter/lib/common/widgets/peers_view.dart', s => rep(s, `                Icon(
                  Icons.sentiment_very_dissatisfied_rounded,
                  color: Theme.of(context).tabBarTheme.labelColor,
                  size: 40,
                ).paddingOnly(bottom: 10),`, `                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.light ? const Color(0xFFF4ECF7) : const Color(0xFF2C1A36), shape: BoxShape.circle),
                  child: const Icon(Icons.history_rounded, color: Color(0xFF8E4FB0), size: 28),
                ).paddingOnly(bottom: 12),`));
edit('flutter/lib/desktop/pages/connection_page.dart', s => {
  s = rep(s, `      decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(13)),
          border: Border.all(color: Theme.of(context).colorScheme.background)),`, `      decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.light ? Colors.white : Theme.of(context).cardColor,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          border: Border.all(color: Theme.of(context).brightness == Brightness.light ? kdLine : Theme.of(context).dividerColor),
          boxShadow: const [BoxShadow(color: Color(0x0F1E1032), blurRadius: 10, offset: Offset(0, 3))]),`);
  s = rep(s, '      width: 320 + 20 * 2,', '      width: 440,');
  s = rep(s, 'getConnectionPageTitle(context, false).marginOnly(bottom: 15),',
    "Align(alignment: AlignmentDirectional.centerStart, child: Text(kdIsAr() ? 'الاتصال بجهاز عميل' : 'Connect to a customer device', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))).marginOnly(bottom: 14),");
  s = rep(s, ').marginOnly(top: 22),', ').marginOnly(top: 24),');
  s = rep(s, 'Divider().paddingOnly(right: 12),', 'Divider(),');
  s = rep(s, ').paddingOnly(left: 12.0)),', ').paddingSymmetric(horizontal: 24.0)),');
  // the status line moved to the side panel; the widget stays (hidden) because it keeps polling the status
  s = rep(s, '        if (!isOutgoingOnly) const Divider(height: 1),\n        if (!isOutgoingOnly) OnlineStatusWidget()',
    '        if (!isOutgoingOnly) Offstage(offstage: true, child: OnlineStatusWidget())');
  return s;
});
console.log('KAYAN DESK phase A patches applied');
