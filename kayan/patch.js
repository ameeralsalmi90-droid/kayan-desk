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
const lockedMap = (fn, pairs) => map(pairs).replace('RwLock::new(', `RwLock::new(${fn}(`) + ')';
const declTo = (name, init) => `pub static ref ${name}: RwLock<HashMap<String, String>> = ${init};`;

// ---------- 1. settings (libs/hbb_common/src/config.rs) ----------
edit('libs/hbb_common/src/config.rs', s => {
  // locked: the customer can never change these
  s = rep(s, decl('OVERWRITE_SETTINGS'), declTo('OVERWRITE_SETTINGS', lockedMap('kayan_locked_settings', [
    ['approve-mode', ''],                      // «Accept» or a password; the customer edition: one-time password only (kayan_locked_settings)
    ['custom-rendezvous-server', SERVER],      // our server as a setting too, so the API never falls back to admin.rustdesk.com
    ['relay-server', SERVER],
    ['key', PUBKEY],
    ['direct-server', 'N'],                    // no direct IP access around our server
    ['enable-lan-discovery', 'N'],
    ['allow-remote-config-modification', 'N'],
    ['allow-auto-update', 'N'],                // RustDesk's own updater: off (KAYAN updates come from the portal)
    ['api-server', 'https://zatka.kainerp.com/kd'], // KAYAN DESK server (devices, session log, technicians) over the portal's HTTPS
  ])));
  // defaults the customer may still turn on: camera, terminal, TCP tunnel, remote printer start off
  s = rep(s, decl('DEFAULT_SETTINGS'), declTo('DEFAULT_SETTINGS', map([
    ['enable-camera', 'N'], ['enable-terminal', 'N'], ['enable-tunnel', 'N'], ['enable-remote-printer', 'N'],
    ['verification-method', 'use-temporary-password'],   // technician edition: the permanent password starts off, its owner turns it on
  ])));
  s = rep(s, decl('DEFAULT_LOCAL_SETTINGS'), declTo('DEFAULT_LOCAL_SETTINGS', map([
    ['lang', 'ar'], ['theme', 'dark'],         // Arabic and dark; the owner's choice in Settings > General wins
  ])));
  s = rep(s, decl('BUILTIN_SETTINGS'), declTo('BUILTIN_SETTINGS', lockedMap('kayan_builtin_settings', [
    ['hide-powered-by-me', 'Y'], ['hide-server-settings', 'Y'], ['hide-proxy-settings', 'Y'],
    ['hide-websocket-settings', 'Y'], ['hide-remote-printer-settings', 'Y'], ['hide-network-settings', 'Y'], ['hide-stop-service', 'Y'],
    ['disable-change-id', 'Y'], ['disable-unlock-pin', 'Y'],
  ])));
  s = rep(s, decl('HARD_SETTINGS'), declTo('HARD_SETTINGS', 'RwLock::new(kayan_hard_settings())'));
  s += `
// KAYAN DESK: technicians sign in to KAYAN's own server (the portal's /kd) for their name, photo, customers'
// devices and address book. The customer edition ships a "kayan-client.flag" file next to the exe (the installer
// copies the whole folder, so it stays after installation): it shows only the customer's ID, nothing to connect
// out, and has no account or address book.
fn kayan_is_client() -> bool {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.join("kayan-client.flag")))
        .map_or(false, |f| f.exists())
}

// The customer edition never accepts a permanent password: only «Accept» or the one-time password on its screen.
fn kayan_locked_settings(mut m: HashMap<String, String>) -> HashMap<String, String> {
    if kayan_is_client() {
        m.insert("verification-method".to_owned(), "use-temporary-password".to_owned());
    }
    m
}

fn kayan_builtin_settings(mut m: HashMap<String, String>) -> HashMap<String, String> {
    if kayan_is_client() {
        m.insert("disable-change-permanent-password".to_owned(), "Y".to_owned());
    }
    m
}

fn kayan_hard_settings() -> HashMap<String, String> {
    let mut m = HashMap::new();
    if kayan_is_client() {
        m.insert("conn-type".to_owned(), "incoming".to_owned());
        m.insert("disable-account".to_owned(), "Y".to_owned());
        m.insert("disable-ab".to_owned(), "Y".to_owned());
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
    ['انشاء', 'إنشاء'], ['ابداء', 'ابدأ'], ['فانت', 'فأنت'],
  ];
  const own = {
    Settings: 'الإعدادات',
    'Transfer file': 'نقل ملفات',
    'Recent sessions': 'الجلسات الأخيرة',
    Permissions: 'الأذونات',
    'Connection Error': 'تعذّر الاتصال',
    'Reset by the peer': 'أنهى الجهاز الآخر الاتصال.',
    'Connecting...': 'جارٍ الاتصال…',
    'Connection in progress. Please wait.': 'جارٍ الاتصال، لحظة من فضلك.',
    'ID does not exist': 'هذا المعرّف غير موجود. تأكد من الرقم الذي أرسله العميل.',
    'Failed to connect to rendezvous server': 'تعذّر الوصول إلى خادم كيان. تأكد من اتصالك بالإنترنت.',
    'Please try later': 'حاول مرة أخرى بعد قليل.',
    'Remote desktop is offline': 'جهاز العميل غير متصل الآن. اطلب منه فتح كيان ديسك والتأكد من الإنترنت.',
    'Key mismatch': 'مفتاح الخادم غير مطابق. ثبّت آخر إصدار من كيان ديسك.',
    Timeout: 'انتهت مهلة الاتصال. قد يكون الإنترنت ضعيفاً عند أحد الطرفين.',
    'Failed to connect to relay server': 'تعذّر الوصول إلى خادم الربط. حاول مرة أخرى بعد قليل.',
    'Failed to connect via relay server': 'تعذّر الاتصال عبر خادم الربط. حاول مرة أخرى بعد قليل.',
    'Wrong Password': 'كلمة السر غير صحيحة. اكتب كلمة السر المؤقتة الظاهرة على الجهاز، أو الدائمة إن كانت مفعّلة عليه.',
    'Logging in...': 'جارٍ الدخول…',
    Disconnected: 'انتهى الاتصال',
    'Please wait for the remote side to accept your session request...': 'بانتظار موافقة العميل… اطلب منه الضغط على «قبول».',
    About: 'حول',
    'Confirm before closing multiple tabs': 'التأكيد قبل إغلاق عدة ألسنة',
    'note-at-conn-end-tip': 'طلب كتابة ملاحظة عند نهاية الاتصال',
    'Other': 'أخرى',
    'Theme': 'المظهر',
    'Enable TCP hole punching': 'الاتصال المباشر عبر TCP',
    'Enable UDP hole punching': 'الاتصال المباشر عبر UDP',
    'Enable IPv6 P2P connection': 'الاتصال المباشر عبر IPv6',
    'Enable WebRTC P2P connection': 'الاتصال المباشر عبر WebRTC',
    'Relay fallback delay in seconds': 'مهلة التحويل إلى الخادم بالثواني',
    'auto_disconnect_option_tip': 'إنهاء الجلسة تلقائياً عند عدم النشاط',
    'Default Codec': 'الترميز الافتراضي',
    'Other Default Options': 'خيارات افتراضية أخرى',
    Display: 'الشاشة',
    '{} sessions': '{} جلسة',
    Slogan_tip: 'الدعم عن بعد بأمان، وبموافقة العميل في كل جلسة.',
    empty_favorite_tip: 'لا توجد أجهزة مفضلة بعد.\\nأضف جهازاً إلى المفضلة من قائمة بطاقته في الجلسات الأخيرة.',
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
        color: Theme.of(context).colorScheme.background,`, `        width: isIncomingOnly ? 340.0 : 320.0,
        color: kdSide,`);
  // side panel: logo, ID card, approval line, (install/permission cards), footer. Nothing else.
  s = repRe(s, /      Align\(\n        alignment: Alignment\.center,\n        child: loadLogo\(\),\n      \),\n/, '      kdBrand(),\n');
  s = rep(s, '      Align(alignment: Alignment.center, child: kdLangToggle()),\n', '');
  s = rep(s, '      buildTip(context),\n', '');
  s = rep(s, '      if (!isOutgoingOnly) buildIDBoard(context),\n', '      if (!isOutgoingOnly) kdIdCard(),\n');
  s = rep(s, '      if (!isOutgoingOnly) buildPasswordBoard(context),\n', '      if (!isOutgoingOnly) kdSafetyNote(),\n');
  s = rep(s, '    if (isIncomingOnly) {\n      children.addAll([', '    if (isIncomingOnly && kdLegacyStatus) {\n      children.addAll([');
  s = rep(s, '                Expanded(child: Container())\n', `                Expanded(child: Container()),
                if (!isIncomingOnly) kdSideFooter(onSettings: () => DesktopTabPage.onAddSetting()),
                // the window is as high as its content: the strip and the footer count too, also when the strip comes or goes
                if (isIncomingOnly)
                  NotificationListener<SizeChangedLayoutNotification>(
                    onNotification: (_) {
                      Future.delayed(const Duration(milliseconds: 50), () {
                        if (mounted && isInHomePage()) _updateWindowSize();
                      });
                      return true;
                    },
                    child: SizeChangedLayoutNotifier(
                      child: Column(key: _kdFootKey, mainAxisSize: MainAxisSize.min, children: [
                        const KdUpdateNote(side: true),
                        kdSideFooter(),
                        // asks the service for the status that the footer shows
                        const Offstage(offstage: true, child: OnlineStatusWidget()),
                      ]),
                    ),
                  ),
`);
  s = rep(s, '  final GlobalKey _childKey = GlobalKey();\n', '  final GlobalKey _childKey = GlobalKey();\n  final GlobalKey _kdFootKey = GlobalKey();\n');
  s = rep(s, '      final size = renderObject.size;\n      if (size != imcomingOnlyHomeSize) {', `      final foot = _kdFootKey.currentContext?.size?.height ?? 0;
      final size = Size(renderObject.size.width, renderObject.size.height + foot);
      if (size != imcomingOnlyHomeSize) {`);
  s = rep(s, `        alignment: Alignment.centerRight,
        child: OutlinedButton(
          onPressed: () {
            SystemNavigator.pop();`, `        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
              foregroundColor: kdLavender,
              backgroundColor: Colors.transparent,
              side: const BorderSide(color: Color(0xFF8E4FB0)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
          onPressed: () {
            SystemNavigator.pop();`);
  s = rep(s, `? translate('Quit') : quitButtonText),
        ),
      ).marginAll(14);`, `? translate('Quit') : quitButtonText),
        ),
      ).marginSymmetric(horizontal: 20, vertical: 14);`);
  return s;
});
edit('flutter/lib/common/widgets/peers_view.dart', s => rep(s, `                Icon(
                  Icons.sentiment_very_dissatisfied_rounded,
                  color: Theme.of(context).tabBarTheme.labelColor,
                  size: 40,
                ).paddingOnly(bottom: 10),`, `                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.light ? const Color(0xFFF4ECF7) : const Color(0xFF371C48), shape: BoxShape.circle),
                  child: Icon(widget.peers.loadEvent == LoadEvent.favorite ? Icons.star_rounded : Icons.history_rounded, color: const Color(0xFF8E4FB0), size: 28),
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

// ---------- 6. customer side: accept window and the in-session panel ----------
edit('flutter/lib/desktop/pages/server_page.dart', s => {
  s = s.replace(/0x[fF]{2}00bfe1/g, '0xFF6B2A82');                       // header gradient: KAYAN purple
  s = rep(s, `                          ? client.disconnected
                              ? translate("Disconnected")
                              : translate("Connected")`, `                          ? client.disconnected
                              ? translate("Disconnected")
                              : (kdIsAr() ? 'فنّي كيان متصل الآن' : 'KAYAN technician connected')`);
  // the panel stays on screen after Accept: it is the customer's "someone is connected / end" bar
  s = rep(s, `                        handleAccept(context);
                        windowManager.minimize();`, `                        handleAccept(context);`);
  s = rep(s, `    final showAccept = model.approveMode != 'password';
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [`, `    final showAccept = model.approveMode != 'password';
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        kdAcceptNotice(),`);
  s = rep(s, `                      text: 'Accept',
                      textColor: Colors.white,`, `                      text: kdIsAr() ? 'قبول' : 'Accept',
                      textColor: Colors.white,`);
  s = rep(s, `                onClick: handleDisconnect,
                text: 'Cancel',`, `                onClick: handleDisconnect,
                text: kdIsAr() ? 'رفض' : 'Decline',`);
  s = rep(s, `                  color: Colors.redAccent,
                  onClick: handleDisconnect,
                  text: 'Disconnect',`, `                  color: const Color(0xFFDC3C3D),
                  onClick: handleDisconnect,
                  text: kdIsAr() ? 'إنهاء الجلسة' : 'End session',`);
  s = rep(s, `    final borderRadius = BorderRadius.circular(10.0);
    final btn = Container(
      height: 28,`, `    final borderRadius = BorderRadius.circular(8.0);
    final btn = Container(
      height: 36,`);
  return s;
});

// ---------- 7. after installing, open the window with the user's normal rights (through explorer), not as administrator ----------
edit('src/platform/windows.rs', s => rep(s,
  `.args(&["/c", "timeout", "/t", "2", "&", &format!("{exe}")])`,
  `.args(&["/c", "timeout", "/t", "2", "&", "explorer.exe", &format!("{exe}")])`));
edit('flutter/lib/desktop/pages/install_page.dart', s => rep(s,
  // no remote printer in KAYAN DESK: drop its install option (it stays unticked)
  "              Option(printer, label: 'Install {$appName} Printer'),\n", ''));

// ---------- 8. home: text tabs, file transfer shortcut, no duplicate settings button ----------
edit('flutter/lib/common/widgets/peer_tab_page.dart', s => rep(s,
  `                        child: Icon(model.tabIcon(t), color: color)
                            .paddingSymmetric(horizontal: 4),`,
  `                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(model.tabIcon(t), color: color, size: 16),
                          const SizedBox(width: 6),
                          Text(model.tabTooltip(t), style: TextStyle(color: color, fontSize: 13)),
                        ]).paddingSymmetric(horizontal: 6, vertical: 4),`));
edit('flutter/lib/desktop/pages/connection_page.dart', s => {
  s = rep(s, `              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                SizedBox(
                  height: 28.0,
                  child: ElevatedButton(`, `              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                kdQuickAction(Icons.folder_open_outlined, translate('Transfer file'), () => onConnect(isFileTransfer: true)),
                const Spacer(),
                SizedBox(
                  height: 34.0,
                  child: ElevatedButton(`);
  s = rep(s, `                Container(
                  height: 28.0,
                  width: 28.0,`, `                Container(
                  height: 34.0,
                  width: 34.0,`);
  return s;
});
edit('flutter/lib/desktop/pages/desktop_tab_page.dart', s => rep(s,
  'offstage: bind.isIncomingOnly() || bind.isDisableSettings(),\n                child: ActionIcon(\n                  message: \'Settings\',',
  'offstage: true, // settings open from the side panel footer\n                child: ActionIcon(\n                  message: \'Settings\','));

// ---------- 9. dark mode in the KAYAN system's dark colours ----------
edit('flutter/lib/common.dart', s => {
  const a = s.indexOf('static ThemeData darkTheme'), b = s.indexOf('}', s.indexOf('static ThemeData darkTheme') + 10);
  const end = s.indexOf('static ThemeData', a + 20) > 0 ? s.indexOf('static ThemeData', a + 20) : s.indexOf('static ColorThemeExtension', a);
  if (a < 0 || end < a) throw new Error('darkTheme block');
  let D = s.slice(a, end);
  D = rep(D, 'hoverColor: Color.fromARGB(255, 45, 46, 53),', 'hoverColor: Color(0xFF2E1A40),');
  // the purple tick and dot of the light theme can hardly be seen on the dark background
  D = rep(D, '    radioTheme: radioTheme(),\n    checkboxTheme: checkboxTheme,\n', `    radioTheme: radioTheme().copyWith(
        fillColor: MaterialStateProperty.resolveWith((s) => s.contains(MaterialState.disabled)
            ? Colors.white38
            : s.contains(MaterialState.selected)
                ? const Color(0xFFE2B857)
                : Colors.white70)),
    checkboxTheme: checkboxTheme.copyWith(
        checkColor: const MaterialStatePropertyAll(Colors.white),
        fillColor: MaterialStateProperty.resolveWith((s) => !s.contains(MaterialState.selected)
            ? Colors.transparent
            : s.contains(MaterialState.disabled)
                ? Colors.white24
                : const Color(0xFF8E4BB0))),
`);
  D = D.split('Color(0xFF18191E)').join('Color(0xFF160B28)').split('Color(0xFF24252B)').join('Color(0xFF20112F)');
  return s.slice(0, a) + D + s.slice(end);
});

// ---------- 10. session panel details: RTL-safe gaps, KAYAN avatar, calm card colours ----------
edit('flutter/lib/desktop/pages/server_page.dart', s => {
  s = rep(s, '                    ).marginOnly(right: 8.0),\n                    if (client.authorized)',
             '                    ).marginOnly(left: 8.0, right: 8.0),\n                    if (client.authorized)');
  s = rep(s, 'Offstage(offstage: icon == null, child: icon).marginOnly(right: 5),',
             'Offstage(offstage: icon == null, child: icon).marginSymmetric(horizontal: 5),');
  s = rep(s, `        color: str2color(client.name),
        borderRadius: BorderRadius.circular(15.0),`, `        color: kdGold,
        borderRadius: BorderRadius.circular(15.0),`);
  return s;
});
edit('flutter/lib/common/widgets/peer_card.dart', s =>
  rep(s, "str2color('${peer.id}${peer.platform}', 0x7f)", 'const Color(0xFF8E4FB0)', 2));

// ---------- 11. KAYAN DESK's own version (the internal 1.5.5 stays: peers enable features by it) ----------
const KD_VERSION = fs.readFileSync('kayan/VERSION', 'utf8').trim();
if (!/^\d+\.\d+\.\d+$/.test(KD_VERSION)) throw new Error('kayan/VERSION: ' + KD_VERSION);
edit('flutter/lib/common.dart', s => s + "\nconst String kdVersion = '" + KD_VERSION + "';\n");
edit('src/hbbs_http/sync.rs', s => rep(s, '                    v["version"] = json!(crate::VERSION);\n',
  '                    v["version"] = json!(crate::VERSION);\n                    v["kayan_version"] = json!("' + KD_VERSION + '");\n'));
edit('flutter/lib/desktop/pages/desktop_setting_page.dart', s => rep(s,
  "child: Text('${translate('Version')}: $version')",
  "child: Text('${translate('Version')}: KAYAN DESK $kdVersion  (RustDesk $version)')"));

// ---------- 12. silent update: a SYSTEM task runs kayan-update.ps1 (shipped next to the exe) every 6 hours ----------
edit('src/platform/windows.rs', s => {
  s = rep(s, `    let nested_exe = escape_nested_cmd_ampersands(exe);

    // reg delete HKEY_CURRENT_USER`, `    let nested_exe = escape_nested_cmd_ampersands(exe);
    let kd_ps1 = format!(
        "{}\\\\kayan-update.ps1",
        std::path::Path::new(exe).parent().map(|p| p.to_string_lossy().to_string()).unwrap_or_default()
    );
    // the installer's script runs with PATH = System32 only, so PowerShell needs its full path
    let kd_task = format!("\\\"%SystemRoot%\\\\System32\\\\WindowsPowerShell\\\\v1.0\\\\powershell.exe\\\" -NoProfile -ExecutionPolicy Bypass -File \\\"{kd_ps1}\\\" -Register");

    // reg delete HKEY_CURRENT_USER`);
  s = rep(s, `    {create_service}
    reg add HKEY_LOCAL_MACHINE`, `    {create_service}
    {kd_task}
    reg add HKEY_LOCAL_MACHINE`);
  s = rep(s, `    reg delete {subkey} /f
    {uninstall_amyuni_idd}`, `    reg delete {subkey} /f
    schtasks /Delete /F /TN \\"KAYAN DESK Update\\"
    {uninstall_amyuni_idd}`);
  return s;
});

// The customer edition is packed as KayanDeskClient.exe, but the service, shortcuts and update task start {app}.exe:
// rename it after the copy, as an update already does. Without this a customer install has no working service.
edit('src/platform/windows.rs', s => {
  s = rep(s, `md \\"{path}\\"
{copy_exe}
reg add {subkey} /f
`, `md \\"{path}\\"
{copy_exe}
{rename_exe}
reg add {subkey} /f
`);
  return rep(s, `        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,
        import_config = get_import_config(&exe),`, `        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,
        rename_exe = rename_exe_cmd(&src_exe, &path)?,
        import_config = get_import_config(&exe),`);
});

// ---------- 13. customer window: centred request with green/red buttons, then a slim tab on the right edge ----------
edit('flutter/lib/desktop/pages/server_page.dart', s => {
  s = rep(s, 'body: ConnectionManager(),', 'body: kdCmFrame(ConnectionManager()),');
  s = rep(s, `                  if (constrains.maxWidth >
                      kConnectionManagerWindowSizeClosedChat.width) {`, `                  if (kdCmChatOpen(constrains.maxWidth)) {`);
  s = rep(s, `                  final realClosedWidth =
                      kConnectionManagerWindowSizeClosedChat.width -
                          borderWidth;`, `                  final realClosedWidth = kdCmChatOpen(constrains.maxWidth)
                      ? kConnectionManagerWindowSizeClosedChat.width - borderWidth
                      : constrains.maxWidth;`);
  s = rep(s, `                    if (constrains.maxWidth >
                        kConnectionManagerWindowSizeClosedChat.width)`, `                    if (kdCmChatOpen(constrains.maxWidth))`);
  s = rep(s, `            handleAccept(context);
            handleElevate(context);
            windowManager.minimize();`, `            handleAccept(context);
            handleElevate(context);
            kdCmCollapsed.value = true;`);
  s = rep(s, `                      color: MyTheme.accent,
                      onClick: () {
                        handleAccept(context);
                      },`, `                      color: const Color(0xFF1E9E5A),
                      onClick: () {
                        handleAccept(context);
                        kdCmCollapsed.value = true;
                      },`);
  s = rep(s, `                color: Colors.transparent,
                border: Border.all(color: Colors.grey),
                onClick: handleDisconnect,
                text: kdIsAr() ? 'رفض' : 'Decline',
                textColor: null,`, `                color: const Color(0xFFDC3C3D),
                onClick: handleDisconnect,
                text: kdIsAr() ? 'رفض' : 'Decline',
                textColor: Colors.white,`);
  return s;
});
edit('flutter/lib/main.dart', s => repRe(s, /windowManager\.setSizeAlignment\(\s*kConnectionManagerWindowSizeClosedChat, Alignment\.topRight\)/g, 'kdCmPlace()', 2));
fs.writeFileSync('flutter/lib/desktop/widgets/windows_cm_window_position.dart', `import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';

// KAYAN DESK: the session panel sits in the middle of the right edge, with its fold arrow.
Future<void> setWindowsCmWindowBounds(Size size) async {
  kdCmCollapsed.value = false;
  await kdCmPlaceSize(Size(size.width + kdCmHandleW, size.height), false);
}
`);

// ---------- 14. 1.0.3: Arabic font, calmer device cards ----------
const kdFont = ['Regular', 'Medium', 'Bold', 'ExtraBold'].filter(w => fs.existsSync('flutter/assets/kayan-fonts/Tajawal-' + w + '.ttf'));
if (kdFont.includes('Regular')) {
  const weights = { Regular: 400, Medium: 500, Bold: 700, ExtraBold: 800 };
  // the licence of the font goes into the package with it
  edit('flutter/pubspec.yaml', s => rep(s, '    - assets/\n', '    - assets/\n    - assets/kayan-fonts/OFL-NOTICE.txt\n'));
  edit('flutter/pubspec.yaml', s => rep(s, '\n  fonts:\n', '\n  fonts:\n    - family: KayanArabic\n      fonts:\n' +
    kdFont.map(w => '        - asset: assets/kayan-fonts/Tajawal-' + w + '.ttf\n          weight: ' + weights[w] + '\n').join('')));
  edit('flutter/lib/common.dart', s => {
    s = rep(s, '  static ThemeData lightTheme = ThemeData(\n', "  static ThemeData lightTheme = ThemeData(\n    fontFamily: 'KayanArabic',\n");
    s = rep(s, '  static ThemeData darkTheme = ThemeData(\n', "  static ThemeData darkTheme = ThemeData(\n    fontFamily: 'KayanArabic',\n");
    return s;
  });
  console.log('KAYAN font: ' + kdFont.join(', '));
} else {
  throw new Error('kayan/fonts is missing');
}
edit('flutter/lib/common/widgets/peers_view.dart', s => rep(s, 'width: 220, height: 140, child: visibilityChild', 'width: 250, height: 112, child: visibilityChild'));
edit('flutter/lib/common/widgets/peer_card.dart', s => {
  const a = s.indexOf('  Widget _buildPeerCard(');
  const from = s.indexOf('    final child = Card(', a);
  const to = s.indexOf('    final colors = _frontN(peer.tags, 25)', from);
  if (a < 0 || from < 0 || to < 0) throw new Error('peer card anchors');
  return s.slice(0, from) + fs.readFileSync('kayan/peer_card.dart.part', 'utf8').replace(/\r\n/g, '\n') + '\n' + s.slice(to);
});

// ---------- 15. 1.0.4: KAYAN purple everywhere (session toolbar, settings, dialogs), gold frame on the customer's screen ----------
// (accent and button colours are already KAYAN purple from brand.sh)
edit('flutter/lib/desktop/widgets/remote_toolbar.dart', s => {
  s = rep(s, 'static Color inactiveColor = Colors.grey[800]!;', 'static Color inactiveColor = const Color(0xFF2B103B);');
  s = rep(s, 'static Color hoverInactiveColor = Colors.grey[850]!;', 'static Color hoverInactiveColor = const Color(0xFF6B2A82);');
  s = rep(s, 'static const Color redColor = Colors.redAccent;', 'static const Color redColor = Color(0xFFDC3C3D);');
  s = rep(s, 'static const Color hoverRedColor = Colors.red;', 'static const Color hoverRedColor = Color(0xFFB82E2F);');
  return s;
});
fs.copyFileSync('kayan/kayan_frame.rs', 'src/kayan_frame.rs');
edit('src/lib.rs', s => s + '\n#[cfg(not(any(target_os = "android", target_os = "ios")))]\npub mod kayan_frame;\n');
edit('src/ui_cm_interface.rs', s => {
  s = rep(s, `pub async fn start_ipc<T: InvokeUiCM>(cm: ConnectionManager<T>) {
`, `pub async fn start_ipc<T: InvokeUiCM>(cm: ConnectionManager<T>) {
    crate::kayan_frame::start(kayan_frame_active);
`);
  return s + `
/// KAYAN DESK: a technician sees this screen now (gold frame on).
#[cfg(not(any(target_os = "android", target_os = "ios")))]
fn kayan_frame_active() -> bool {
    CLIENTS
        .read()
        .map(|c| {
            c.values().any(|c| {
                c.authorized && !c.disconnected && !c.is_file_transfer && !c.is_terminal && !c.is_view_camera
            })
        })
        .unwrap_or(false)
}
`;
});
edit('Cargo.toml', s => rep(s, '    "winspool",\n] }', '    "winspool",\n    "wingdi",\n    "libloaderapi",\n] }'));

// ---------- 16. 1.0.5: settings (4 tabs), chat, tray, installer ----------
edit('flutter/lib/common/widgets/chat_page.dart', s => {
  s = rep(s, 'isOwnMessage ? MyTheme.accent : Colors.blueGrey,', 'isOwnMessage ? MyTheme.accent : const Color(0xFFA9822F),');
  s = rep(s, `                    inputOptions: InputOptions(
                      focusNode: chatModel.inputNode,`, `                    inputOptions: InputOptions(
                      leading: type == ChatPageType.desktopCM ? null : [kdQuickReplies(chatModel.textController)],
                      focusNode: chatModel.inputNode,`);
  return s;
});
edit('src/tray.rs', s => rep(s, `    let open_i = MenuItem::new(translate("Open".to_owned()), true, None);
    if let Some(quit_i) = &quit_i {`, `    let open_i = MenuItem::new(translate("Open".to_owned()), true, None);
    // KAYAN DESK: this device's ID at the top of the menu, so the customer can read it out
    let kd_id = crate::ipc::get_id();
    if !kd_id.is_empty() {
        let kd_label = if crate::ui_interface::get_local_option("lang".to_owned()) == "en" { "This device ID" } else { "معرّف هذا الجهاز" };
        let id_i = MenuItem::new(format!("{kd_label}: {kd_id}"), false, None);
        tray_menu.append(&id_i).ok();
        tray_menu.append(&tray_icon::menu::PredefinedMenuItem::separator()).ok();
    }
    if let Some(quit_i) = &quit_i {`));
edit('flutter/lib/desktop/pages/install_page.dart', s => {
  s = rep(s, `              Text(translate('Installation'),
                  style: Theme.of(context).textTheme.headlineMedium),
`, '              kdInstallHeader(),\n');
  const a = s.indexOf('              Table(\n');
  const b = s.indexOf('              Container(\n                  padding: EdgeInsets.all(12),', a);
  if (a < 0 || b < 0) throw new Error('install anchors');
  return s.slice(0, a) + '              kdAdvanced(<Widget>[\n' + s.slice(a, b) + '              ]),\n' + s.slice(b);
});
// ---------- technician sign-in must not break connecting ----------
// The sign-in token belongs to KAYAN's own server (portal /kd). Handed to the relay it makes the
// client wait for an encrypted handshake our relay never starts ("Failed to secure tcp"), and it
// would travel to the relay with no use there. The relay gets no token.
edit('src/ui_session_interface.rs', s => rep(s,
  '    let token = LocalConfig::get_option("access_token");\n    let key = crate::get_key(false).await;',
  '    // KAYAN DESK: the sign-in token is for the KAYAN server only, never the relay\n    let token = String::new();\n    let key = crate::get_key(false).await;'));
// ---------- 15. accept window: every permission visible, each with its name ----------
// The board had a fixed 160 px height with square tiles, so on our wider window the second row was
// cut off and the tiles showed only an icon. Wider tiles with a short label, and room for two rows.
edit('flutter/lib/desktop/pages/server_page.dart', s => {
  s = rep(s, `          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Expanded(
                child: Icon(
                  iconData,
                  color: Colors.white,
                ),
              ),
            ],
          ),`, `          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(iconData, color: Colors.white, size: 20),
              const SizedBox(height: 4),
              Text(kdPermLabel(iconData, tooltipText),
                  maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.1)),
            ],
          ),`);
  s = rep(s, `      width: double.infinity,
      height: 160.0,
      margin: EdgeInsets.all(5.0),`, `      width: double.infinity,
      height: 196.0,
      margin: EdgeInsets.all(5.0),`);
  s = rep(s, `              crossAxisCount: crossAxisCount,
              padding: EdgeInsets.symmetric(horizontal: spacing),
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,`, `              crossAxisCount: crossAxisCount,
              padding: EdgeInsets.symmetric(horizontal: spacing),
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              childAspectRatio: 1.35,
              physics: const NeverScrollableScrollPhysics(),`);
  s += `
// KAYAN DESK: short names under the permission icons (the full text stays in the tooltip)
String kdPermLabel(IconData i, String fallback) {
  final ar = kdIsAr();
  if (i == Icons.keyboard) return ar ? 'لوحة المفاتيح' : 'Keyboard';
  if (i == Icons.assignment_rounded) return ar ? 'الحافظة' : 'Clipboard';
  if (i == Icons.volume_up_rounded) return ar ? 'الصوت' : 'Audio';
  if (i == Icons.upload_file_rounded) return ar ? 'نسخ الملفات' : 'Files';
  if (i == Icons.restart_alt_rounded) return ar ? 'إعادة التشغيل' : 'Restart';
  if (i == Icons.videocam_rounded) return ar ? 'التسجيل' : 'Recording';
  if (i == Icons.block) return ar ? 'منع الإدخال' : 'Block input';
  if (i == Icons.visibility_off) return ar ? 'وضع الخصوصية' : 'Privacy';
  return fallback;
}
`;
  return s;
});
// ---------- 17. Windows file details: KAYAN DESK product, upstream rights kept (AGPL-3.0) ----------
// ProductName/Company/description say KAYAN DESK; ProductVersion is the KAYAN version; the copyright line keeps the
// upstream holder and names the licence, as AGPL-3.0 requires. FileVersion stays the upstream build number so
// update/compatibility checks that read it keep working.
{
  const KV = fs.readFileSync('kayan/VERSION', 'utf8').trim();
  const COPY = `Modifications © 2026 KAYAN. Based on RustDesk © Purslane Tech Pte. Ltd. Licensed AGPL-3.0`;
  for (const f of ['Cargo.toml', 'libs/portable/Cargo.toml']) edit(f, x => {
    x = repRe(x, /^LegalCopyright = ".*"$/m, `LegalCopyright = "${COPY}"`);
    x = repRe(x, /^ProductName = ".*"$/m, 'ProductName = "KAYAN DESK"');
    if (/^FileDescription = ".*"$/m.test(x)) x = repRe(x, /^FileDescription = ".*"$/m, 'FileDescription = "KAYAN DESK remote support"');
    if (!/^CompanyName = /m.test(x)) x = repRe(x, /^ProductName = "KAYAN DESK"$/m, `ProductName = "KAYAN DESK"\nCompanyName = "KAYAN"\nProductVersion = "${KV}"\nComments = "KAYAN DESK ${KV} - based on RustDesk 1.5.5 (AGPL-3.0), source: ${REPO}"`);
    return x;
  });
  // brand.sh has already renamed some of these, so set each field by its key, whatever it says now
  edit('flutter/windows/runner/Runner.rc', x => {
    const set = (key, val) => repRe(x = x, new RegExp(`VALUE "${key}", .*? "\\\\0"`), `VALUE "${key}", ${val} "\\0"`);
    x = set('CompanyName', '"KAYAN"');
    x = set('FileDescription', '"KAYAN DESK remote support"');
    x = set('LegalCopyright', `"${COPY}"`);
    x = set('ProductName', '"KAYAN DESK"');
    x = set('ProductVersion', `"${KV}"`);
    if (!/VALUE "Comments"/.test(x)) x = repRe(x, /(\n(\s*)VALUE "ProductVersion", .*\n)/, `$1$2VALUE "Comments", "Based on RustDesk 1.5.5 (AGPL-3.0). Source: ${REPO}" "\\0"\n`);
    return x;
  });
}
// ---------- 18. the approved home screen ----------
require('./patch-home.js')({ edit, rep, repRe });
require('./patch-settings.js')({ edit, rep, repRe, source: REPO });
console.log('KAYAN DESK phase A patches applied');

// ---------- after an update nobody clicked: the icon beside the clock, and the new icon on the desktop ----------
// The silent update runs as SYSTEM in session 0, where a tray icon is invisible: start it in the signed-in person's session.
edit('src/platform/windows.rs', s => rep(s, `    if Config::get_option("stop-service") != "Y" {
        allow_err!(std::process::Command::new(&exe).arg("--tray").spawn());
    }`, `    if Config::get_option("stop-service") != "Y" {
        let kd_session = get_current_session_id(true);
        if silent && is_root() && kd_session != 0 && kd_session != u32::MAX {
            allow_err!(run_exe_in_session(&exe, vec!["--tray"], kd_session, true));
        } else {
            allow_err!(std::process::Command::new(&exe).arg("--tray").spawn());
        }
    }`));
// Windows keeps showing the picture it saved of an old icon: once per version, tell it to read the icons again.
edit('src/tray.rs', s => {
  s = rep(s, `    allow_err!(make_tray());
}`, `    #[cfg(windows)]
    kd_refresh_icons();
    allow_err!(make_tray());
}

#[cfg(windows)]
fn kd_refresh_icons() {
    #[link(name = "shell32")]
    extern "system" {
        fn SHChangeNotify(event: i32, flags: u32, a: *const std::ffi::c_void, b: *const std::ffi::c_void);
    }
    const KEY: &str = "kd-icons-of";
    const VERSION: &str = "${KD_VERSION}";
    if crate::ui_interface::get_local_option(KEY.to_owned()) == VERSION {
        return;
    }
    // SHCNE_ASSOCCHANGED, SHCNF_IDLIST
    unsafe { SHChangeNotify(0x0800_0000, 0, std::ptr::null(), std::ptr::null()) };
    crate::ui_interface::set_local_option(KEY.to_owned(), VERSION.to_owned());
}`);
  return s;
});
