// KAYAN DESK settings pages: placement only. Runs after patch-home.js; same exact-match rules.
// No option, handler, lock or saved key is changed here (test/kd_settings_test.dart counts them).
'use strict';
const fs = require('fs');
module.exports = function ({ edit, rep, repRe, source }) {
  const L = 'flutter/lib/';
  fs.writeFileSync(L + 'desktop/pages/kd_settings_ui.dart', fs.readFileSync('kayan/home/kd_settings_ui.dart', 'utf8').replace(/\r\n/g, '\n'));

  edit(L + 'desktop/pages/desktop_setting_page.dart', s => {
    const cell = (from, to) => { s = rep(s, from, to); };
    cell("import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';\n",
      "import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';\nimport 'package:flutter_hbb/desktop/pages/kd_settings_ui.dart';\n");

    // ----- one line of alignment: the cards bring the margins -----
    cell('const double _kContentHMargin = 15;', 'const double _kContentHMargin = 0;');
    cell('const double _kContentHSubMargin = _kContentHMargin + 33;', 'const double _kContentHSubMargin = 30;');
    cell('const double _kCheckBoxLeftMargin = 10;', 'const double _kCheckBoxLeftMargin = 0;');
    cell('const double _kRadioLeftMargin = 10;', 'const double _kRadioLeftMargin = 0;');
    cell('const double _kContentFontSize = 15;', 'const double _kContentFontSize = 14;');

    // ----- side list -----
    s = repRe(s, /          SizedBox\(\n            width: _kTabWidth,\n            child: Column\(/, '          Container(\n            width: _kTabWidth,\n            color: KdColors.of(context).surface,\n            child: Column(');
    cell('          SizedBox(\n            height: 62,\n            child: settingsText,\n          ).marginOnly(left: 20, top: 10),',
      '          Padding(\n            padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),\n            child: settingsText,\n          ),');
    const a = s.indexOf('          child: Row(children: [\n            Container(\n              width: 4,\n              height: _kTabHeight * 0.7,');
    const b = s.indexOf('          ]),\n        ),\n      );\n    });\n  }\n}\n\n//#region pages', a);
    if (a < 0 || b < a) throw new Error('settings side list');
    s = s.slice(0, a) + `          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
                color: selected ? KdColors.of(context).select : null,
                borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Icon(selected ? tab.selected : tab.unselected,
                  color: selected ? KdColors.of(context).accentText : KdColors.of(context).muted, size: 19),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(tab.key == SettingsTabKey.about ? kdT('عن KAYAN DESK', 'About KAYAN DESK') : translate(tab.label),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: selected ? KdColors.of(context).accentText : KdColors.of(context).ink,
                          fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                          fontSize: _kContentFontSize))),
            ]),
          ),
        ),
      ).paddingSymmetric(horizontal: 10, vertical: 2);
    });
  }
}

//#region pages` + s.slice(b + '          ]),\n        ),\n      );\n    });\n  }\n}\n\n//#region pages'.length);
    cell('const double _kTabHeight = 42;', 'const double _kTabHeight = 38;');

    // ----- cards -----
    const c = s.indexOf('  return Row(\n    children: [\n      Flexible(\n        child: SizedBox(\n          width: _kCardFixedWidth,\n          child: Card(\n            child: Column(');
    const d = s.indexOf('\n}\n', c);
    if (c < 0 || d < c) throw new Error('settings card');
    s = s.slice(0, c) + '  return KdSettingsCard(title: translate(title), suffix: title_suffix, children: children);' + s.slice(d);

    // ----- small options may share a row -----
    cell('  return GestureDetector(\n    child: Obx(\n      () => Row(\n        children: [\n          Checkbox(\n                  value: ref.value,',
      '  return KdCell(opt: key, GestureDetector(\n    child: Obx(\n      () => Row(\n        children: [\n          Checkbox(\n                  value: ref.value,');
    cell('            onChanged(!ref.value);\n          }\n        : null,\n  );\n}', '            onChanged(!ref.value);\n          }\n        : null,\n  ));\n}');
    cell('  return GestureDetector(\n    child: Row(\n      children: [\n        Radio<T>(', '  return KdCell(short: true, GestureDetector(\n    child: Row(\n      children: [\n        Radio<T>(');
    cell('    onTap: () => onChange2?.call(value),\n  );', '    onTap: () => onChange2?.call(value),\n  ));');
    // other default options
    cell("    return GestureDetector(\n        child: Row(\n          children: [\n            Checkbox(\n                    value: value,\n                    onChanged: isOptFixed ? null : (_) => onChanged(!value))",
      "    return KdCell(GestureDetector(\n        child: Row(\n          children: [\n            Checkbox(\n                    value: value,\n                    onChanged: isOptFixed ? null : (_) => onChanged(!value))");
    cell('        onTap: isOptFixed ? null : () => onChanged(!value));\n  }', '        onTap: isOptFixed ? null : () => onChanged(!value)));\n  }');
    // security page
    cell('    return Offstage(\n      offstage: !(isWindows && bind.mainIsInstalled()),\n      child: GestureDetector(', '    if (!(isWindows && bind.mainIsInstalled())) return const Offstage();\n    return KdCell(\n      GestureDetector(');
    cell('      whitelist(),\n      idWhitelist(),\n', '      KdCell(whitelist()),\n      KdCell(idWhitelist()),\n');
    cell('!isUnlockPinDisabled()) unlockPin()', '!isUnlockPinDisabled()) KdCell(unlockPin())');
    cell('        Column(\n          children: [\n            _OptionCheckBox(\n                context, \'Enable keyboard/mouse\'', '        KdFlow(\n          children: [\n            _OptionCheckBox(\n                context, \'Enable keyboard/mouse\'');
    // the three password choices together, then their details
    cell('            if (usePassword) radios[0],\n', '            if (usePassword) ...radios,\n');
    cell('            if (usePassword) radios[1],\n', '');
    cell('            if (usePassword) radios[2],\n', '');
    cell('if (!isWeb) wallpaper(),', 'if (!isWeb) KdCell(wallpaper(), opt: kOptionAllowRemoveWallpaper),');

    // the help mark right after its label
    cell('            trailing,\n            const Spacer(),', '            const SizedBox(width: 6),\n            trailing,');

    // ----- a single list goes on the title line -----
    cell("_Card(title: 'Language', children: [language()])", "_Card(title: 'Language', children: [KdInline(language(), width: 300)])");
    cell("_Card(title: 'Audio Input Device', children: [child])", "_Card(title: 'Audio Input Device', children: [KdInline(child, width: 300)])");
    cell("_Card(title: 'Keyboard mode', children: [\n      ComboBox(", "_Card(title: 'Keyboard mode', children: [\n      KdInline(width: 300, ComboBox(");
    cell("          if (mounted) setState(() {});\n        },\n      ).marginOnly(left: _kContentHMargin),", "          if (mounted) setState(() {});\n        },\n      ).marginOnly(left: _kContentHMargin)),");

    cell("_Card(title: '2FA', ", "_Card(title: kdT('التحقق الثنائي', '2FA'), ");
    // ----- the long list by subject -----
    cell("    return _Card(title: 'Other', children: children);",
      "    return Column(children: [\n      for (final (title, items) in kdOptionGroups(children)) KdSettingsCard(title: title, children: items),\n    ]);");

    // ----- lock -----
    const e = s.indexOf('      child: Row(\n        children: [\n          Flexible(\n            child: SizedBox(\n              width: _kCardFixedWidth,\n              child: Card(\n                child: ElevatedButton(');
    const f = s.indexOf('\n}\n', e);
    if (e < 0 || f < e) throw new Error('settings lock');
    let lock = s.slice(e, f);
    const btn0 = lock.indexOf('ElevatedButton('), btn1 = lock.indexOf(').marginSymmetric(horizontal: 2, vertical: 4)');
    if (btn1 < btn0) throw new Error('settings lock button');
    lock = "      child: KdSettingsCard(\n          title: kdT('هذه الإعدادات مقفلة لحماية جهازك', 'These settings are locked to protect your computer'),\n          children: [KdInline(" +
      lock.slice(btn0, btn1 + 1).replace('Row(\n', 'Row(\n                          mainAxisSize: MainAxisSize.min,\n') + ')]));';
    s = s.slice(0, e) + lock + s.slice(f);

    // ----- about -----
    const g = s.indexOf("        child: _Card(title: translate('About RustDesk'), children: [");
    const h = s.indexOf('          ).marginOnly(left: _kContentHMargin)\n        ]),\n      );', g);
    if (g < 0 || h < g) throw new Error('settings about');
    s = s.slice(0, g) + `        child: _Card(title: kdT('عن KAYAN DESK', 'About KAYAN DESK'), children: [
          KdAbout(
              engine: version,
              buildDate: buildDate,
              fingerprint: fingerprint,
              id: myId,
              license: license,
              source: '${source}'),
        ]),
      );` + s.slice(h + '          ).marginOnly(left: _kContentHMargin)\n        ]),\n      );'.length);
    cell("      const linkStyle = TextStyle(decoration: TextDecoration.underline);\n", '');

    // ----- cameras and account: not in the customer edition, which only receives support -----
    cell('        other(),\n        if (!bind.isIncomingOnly()) keyboardShortcuts(),', '        if (!isWeb && isWindows && !bind.isIncomingOnly() && kdNewUi()) const KdVisionCard(),\n        other(),\n        if (!bind.isIncomingOnly()) keyboardShortcuts(),');

    // ----- margins follow the reading direction -----
    s = s.replace(/\.marginOnly\(left: ([^(),]+)\)/g, '.kdStart($1)').replace(/\.marginOnly\(right: ([^(),]+)\)/g, '.kdEnd($1)');
    return s;
  });
  // the same for the drop-down lists
  edit(L + 'common.dart', s => {
    s = rep(s, '              size: 20,\n            ).marginOnly(right: 15),\n            onChanged: enabled', '              size: 20,\n            ).paddingSymmetric(horizontal: 12),\n            onChanged: enabled');
    return rep(s, '                  style: const TextStyle(fontSize: 15),\n                  overflow: TextOverflow.ellipsis,\n                ).marginOnly(left: 15),', '                  style: const TextStyle(fontSize: 14, fontFamily: \'KayanArabic\'),\n                  overflow: TextOverflow.ellipsis,\n                ).paddingSymmetric(horizontal: 12),');
  });
  console.log('KAYAN DESK settings applied');
};
