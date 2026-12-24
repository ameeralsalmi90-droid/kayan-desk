// KAYAN DESK on the phone: name, icons, texts and links of the Android app (runs after patch.js).
// It installs beside any RustDesk (its own application id). Every edit must match exactly, or the build stops here.
'use strict';
const fs = require('fs'), path = require('path');
const REPO = 'https://github.com/ameeralsalmi90-droid/kayan-desk';
const MAIN = 'flutter/android/app/src/main/', KT = MAIN + 'kotlin/com/carriez/flutter_hbb/', PAGES = 'flutter/lib/mobile/pages/';

function edit(file, fn) {
  const raw = fs.readFileSync(file, 'utf8');
  const s = fn(raw.replace(/\r\n/g, '\n'));
  fs.writeFileSync(file, raw.includes('\r\n') ? s.replace(/\n/g, '\r\n') : s);
}
function rep(s, from, to, count = 1) {
  const n = s.split(from).length - 1;
  if (n !== count) throw new Error(`expected ${count}× but found ${n}×: ${from.slice(0, 90)}`);
  return s.split(from).join(to);
}

// ---------- 1. the app itself ----------
edit('flutter/android/app/build.gradle', s => rep(s, 'applicationId "com.carriez.flutter_hbb"', 'applicationId "com.kayan.desk"'));
edit(MAIN + 'AndroidManifest.xml', s => {
  s = rep(s, 'android:label="RustDesk"', 'android:label="@string/app_name"');
  s = rep(s, 'android:label="RustDesk Input"', 'android:label="@string/input_service_name"');
  s = rep(s, 'android:roundIcon="@mipmap/ic_launcher"', 'android:roundIcon="@mipmap/ic_launcher_round"');
  return rep(s, 'android:scheme="rustdesk"', 'android:scheme="kayandesk"'); // the prefix the engine builds from the program's name
});
fs.cpSync('kayan/android/res', MAIN + 'res', { recursive: true });
for (const d of ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
  for (const f of ['ic_launcher_foreground.png', 'ic_stat_logo.png']) fs.rmSync(path.join(MAIN, 'res', 'mipmap-' + d, f)); // the old mark
}
fs.rmSync(MAIN + 'res/values/ic_launcher_background.xml');
edit(MAIN + 'res/values/colors.xml', s => rep(s, '#FF0071FF', '#FF4F1D63'));
edit(MAIN + 'res/drawable/check_blue.xml', s => rep(s, '#0071FF', '#4F1D63'));
for (const f of ['drawable', 'drawable-v21']) {
  edit(MAIN + `res/${f}/launch_background.xml`, s => {
    const t = s.replace(/<item android:drawable="[^"]+" \/>/, '<item android:drawable="@drawable/ic_kayan_bg" />');
    if (t === s) throw new Error('launch_background ' + f);
    return t;
  });
}

// ---------- 2. notification, toast and floating menu ----------
edit(KT + 'BootReceiver.kt', s => rep(s, '"RustDesk is Open"', '"KAYAN DESK"'));
edit(KT + 'MainService.kt', s => {
  s = rep(s, 'const val DEFAULT_NOTIFY_TITLE = "RustDesk"', 'const val DEFAULT_NOTIFY_TITLE = "KAYAN DESK"');
  s = rep(s, '"RustDeskVD"', '"KayanDeskVD"');
  s = rep(s, 'val channelId = "RustDesk"', 'val channelId = "KayanDesk"');
  s = rep(s, '"RustDesk Service"', '"KAYAN DESK"');
  s = rep(s, '"RustDesk Service Channel"', '"KAYAN DESK"');
  return rep(s, 'R.mipmap.ic_stat_logo', 'R.drawable.ic_stat_kayan');
});

// ---------- 3. the phone's owner can always stop sharing (on Windows the button is hidden) ----------
edit('libs/hbb_common/src/config.rs', s => rep(s,
  'fn kayan_builtin_settings(mut m: HashMap<String, String>) -> HashMap<String, String> {\n',
  'fn kayan_builtin_settings(mut m: HashMap<String, String>) -> HashMap<String, String> {\n    if cfg!(target_os = "android") {\n        m.remove("hide-stop-service");\n    }\n'));

// ---------- 4. texts ----------
edit('src/lang/ar.rs', s => {
  const own = {
    'Screen Capture': 'عرض الشاشة',
    'Input Control': 'التحكم باللمس',
    'Audio Capture': 'نقل الصوت',
    'Enhancements': 'تشغيل أفضل',
    'Keep screen on': 'إبقاء الشاشة مضاءة',
    'Service is not running': 'المشاركة متوقفة',
    'Start service': 'بدء المشاركة',
    'Stop service': 'إيقاف المشاركة',
    'not_ready_status': 'غير متصل بخادم كيان. تأكد من الإنترنت.',
    'android_input_permission_tip1': 'ليتحكم الفنّي بجوالك باللمس، اسمح لكيان ديسك بخدمة «إمكانية الوصول».',
    'android_input_permission_tip2': 'في صفحة النظام التالية افتح «الخدمات المثبّتة» أو «التطبيقات المنزّلة»، ثم شغّل «تحكم كيان ديسك» (KAYAN DESK Input).',
    'android_new_connection_tip': 'طلب جديد للتحكم بهذا الجوال.',
    'android_service_will_start_tip': 'تشغيل عرض الشاشة يبدأ المشاركة، فيستطيع من تعطيه المعرّف وكلمة السر طلب الاتصال بجوالك.',
    'android_stop_service_tip': 'إيقاف المشاركة يغلق كل الجلسات القائمة.',
    'android_start_service_tip': 'اضغط «بدء المشاركة» ليتمكن الفنّي من مساعدتك على هذا الجوال.',
    'android_permission_may_not_change_tip': 'قد لا يتغيّر الإذن في الجلسة القائمة إلا بعد إعادة الاتصال.',
    'android_version_audio_tip': 'نقل الصوت يحتاج أندرويد 10 أو أحدث.',
    'android_open_battery_optimizations_tip': 'لتعطيل هذه الميزة افتح إعدادات تطبيق كيان ديسك، ثم «البطارية»، وألغِ «غير مقيّد».',
    'scam_title': 'هل تعرف من يطلب الاتصال؟',
    'scam_text1': 'لا تبدأ المشاركة إن اتصل بك شخص لا تعرفه وطلب منك فتح كيان ديسك. قد يكون محتالاً يريد أموالك أو بياناتك.',
    'scam_text2': 'شارك المعرّف وكلمة السر مع فنّي كيان الذي تواصلت معه أنت فقط.',
  };
  const seen = new Set();
  s = s.replace(/^(\s*\(")((?:[^"\\]|\\.)*)(",\s*")((?:[^"\\]|\\.)*)("\),?)$/gm, (all, a, key, mid, val, end) => {
    if (own[key] === undefined) return all;
    seen.add(key);
    return a + key + mid + own[key] + end;
  });
  const lost = Object.keys(own).filter(k => !seen.has(k));
  if (lost.length) throw new Error('ar.rs, not found: ' + lost.join(', '));
  return s;
});

// ---------- 5. pages ----------
edit(PAGES + 'home_page.dart', s => {
  s = rep(s, '    return Text(bind.mainGetAppNameSync());\n  }', `    return Semantics(
        label: 'KAYAN DESK',
        child: SvgPicture.asset('assets/logo-bar-dark.svg', height: 30));
  }`);
  s = rep(s, "import 'package:get/get.dart';\n", "import 'package:flutter_svg/flutter_svg.dart';\nimport 'package:get/get.dart';\n");
  s = rep(s, '            centerTitle: true,\n            title: appTitle(),', '            centerTitle: true,\n            backgroundColor: kdSide,\n            foregroundColor: Colors.white,\n            title: appTitle(),');
  // purple on the dark page could not be read
  return rep(s, 'selectedItemColor: MyTheme.accent, //',
    'backgroundColor: Theme.of(context).brightness == Brightness.dark ? kdSide : Colors.white,\n            selectedItemColor: Theme.of(context).colorScheme.primary,');
});
edit(PAGES + 'connection_page.dart', s => {
  s = rep(s, "'https://rustdesk.com/download'", `'${REPO}/releases'`);
  return rep(s, 'color: Colors.pinkAccent,', 'color: const Color(0xFF4F1D63),');
});
edit(PAGES + 'settings_page.dart', s => {
  s = rep(s, "const url = 'https://rustdesk.com/';", `const url = '${REPO}';`, 2);
  s = rep(s, "title: Text('${translate('Version')}: $version'),", "title: Text('${translate('Version')}: $kdVersion'),");
  s = rep(s, "Text('Version: $version')", "Text('KAYAN DESK $kdVersion (RustDesk $version)')");
  s = rep(s, "Text('rustdesk.com',", "Text(kdIsAr() ? 'الشفرة المصدرية (AGPL-3.0)' : 'Source code (AGPL-3.0)',", 2);
  // the bar above already shows the logo
  s = rep(s, `        if (bind.isCustomClient())
          Align(
            alignment: Alignment.center,
            child: loadPowered(context),
          ),
        Align(
          alignment: Alignment.center,
          child: loadLogo(),
        )
`, '');
  // as in Windows: nothing that weakens the encryption, nor the tool for RustDesk's paid server
  s = rep(s, '          if (!_isUsingPublicServer)\n', '          if (!_hideNetwork && !_isUsingPublicServer)\n');
  s = rep(s, '          if (isAndroid && !bind.isOutgoingOnly())\n            SettingsTile(\n                title: Text(translate(\'Deploy\')),', '          if (!_hideNetwork && isAndroid && !bind.isOutgoingOnly())\n            SettingsTile(\n                title: Text(translate(\'Deploy\')),');
  // the settings package has a font and colours of its own: use the program's
  s = rep(s, "import 'package:flutter/material.dart';\n", "import 'package:flutter/material.dart' hide Text;\n");
  s = rep(s, "import 'scan_page.dart';\n", "import 'kd_text.dart';\nimport 'scan_page.dart';\n");
  fs.writeFileSync(PAGES + 'kd_text.dart', `import 'package:flutter/material.dart' as material;

/// Text in the program's font, for the settings package, which would fall back to the phone's own.
class Text extends material.Text {
  const Text(String data, {material.TextStyle? style, super.key})
      : super(data, style: style ?? const material.TextStyle(fontFamily: 'KayanArabic'));
}

/// Space beside an icon, on the side of the text in both languages.
extension KdSide on material.Widget {
  material.Widget kdEnd(double n) => material.Padding(padding: material.EdgeInsetsDirectional.only(end: n), child: this);
  material.Widget kdStart(double n, double bottom) =>
      material.Padding(padding: material.EdgeInsetsDirectional.only(start: n, bottom: bottom), child: this);
}
`);
  s = rep(s, 'class SettingsPage extends', `const _kdSettingsDark = SettingsThemeData(
    settingsListBackground: Color(0xFF150A28),
    titleTextColor: Color(0xFFE2B857));
const _kdSettingsLight = SettingsThemeData(
    settingsListBackground: Color(0xFFFBF7FA),
    titleTextColor: Color(0xFF4F1D63));

class SettingsPage extends`);
  s = rep(s, 'SettingsList(\n      sections: [', 'SettingsList(\n      darkTheme: _kdSettingsDark,\n      lightTheme: _kdSettingsLight,\n      sections: [');
  s = rep(s, 'SettingsList(sections: [', 'SettingsList(darkTheme: _kdSettingsDark, lightTheme: _kdSettingsLight, sections: [');
  s = rep(s, `                      style: TextStyle(
                        decoration: TextDecoration.underline,`, `                      style: TextStyle(
                        fontFamily: 'KayanArabic',
                        decoration: TextDecoration.underline,`);
  const a = s.indexOf('            SettingsTile(\n              title: Text(translate("Privacy Statement")),');
  const end = "              leading: Icon(Icons.privacy_tip),\n            )\n";
  const b = s.indexOf(end, a);
  if (a < 0 || b < 0) throw new Error('privacy tile');
  return s.slice(0, a) + `            SettingsTile(
              title: const Text('KAYAN DESK © KAYAN'),
              value: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Based on RustDesk © Purslane Tech Pte. Ltd. — AGPL-3.0'),
              ),
              leading: const Icon(Icons.copyright),
            )
` + s.slice(b + end.length);
});
edit(PAGES + 'server_page.dart', s => {
  s = rep(s, "import 'home_page.dart';\n", "import 'home_page.dart';\nimport 'kd_text.dart' show KdSide;\n");
  s = s.replace(/\.marginOnly\((?:left: 4, )?right: (iconMarginRight|\d+)\)/g, '.kdEnd($1)').replace(/\.marginOnly\(left: (39|40), bottom: (\d+)\)/g, '.kdStart($1, $2)');
  if (/marginOnly\([^)]*(left|right):/.test(s)) throw new Error('server_page: a side margin is left');
  // the warning before the first share: the identity's colours, the same message
  s = rep(s, `                Center(
                  child: Image.asset(
                    'assets/scam.png',
                    width: 180,
                  ),
                ),
                SizedBox(height: 18),
`, ''); // an English stamp
  s = rep(s, 'Color(0xffe242bc),', 'Color(0xFF6B2A82),');
  s = rep(s, 'Color(0xfff4727c),', 'Color(0xFF2B103B),');
  return rep(s, 'backgroundColor: Colors.blueAccent,', 'backgroundColor: const Color(0xFFE2B857),\n                          foregroundColor: const Color(0xFF2B103B),', 2);
});

// a switch that is on: gold on the dark pages (purple could not be told from off)
edit('flutter/lib/common.dart', s => {
  const at = s.indexOf('static ThemeData darkTheme');
  if (at < 0) throw new Error('darkTheme');
  return s.slice(0, at) + rep(s.slice(at), '    switchTheme: switchTheme(),\n', `    switchTheme: isDesktop || isWebDesktop
        ? switchTheme()
        : switchTheme().copyWith(
            thumbColor: MaterialStateProperty.resolveWith((s) =>
                s.contains(MaterialState.disabled) || !s.contains(MaterialState.selected) ? null : const Color(0xFFE2B857)),
            trackColor: MaterialStateProperty.resolveWith((s) =>
                s.contains(MaterialState.disabled) || !s.contains(MaterialState.selected) ? null : const Color(0x80E2B857))),
`);
});

// ---------- 6. nothing of the old name is left where the owner would see it ----------
for (const f of ['AndroidManifest.xml', 'res/values/strings.xml', 'res/values-ar/strings.xml']) {
  if (/RustDesk/i.test(fs.readFileSync(MAIN + f, 'utf8'))) throw new Error('RustDesk left in ' + f);
}
for (const f of fs.readdirSync(PAGES)) {
  if (/https:\/\/rustdesk\.com/.test(fs.readFileSync(PAGES + f, 'utf8'))) throw new Error('rustdesk.com left in ' + f);
}
console.log('KAYAN DESK for Android applied');
