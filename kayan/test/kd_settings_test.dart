// The real settings pages with made-up data: pictures, and a list of everything on them.
// flutter test --update-goldens test/kd_settings_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

const pages = {
  'general': SettingsTabKey.general,
  'safety': SettingsTabKey.safety,
  'display': SettingsTabKey.display,
  'account': SettingsTabKey.account,
  'about': SettingsTabKey.about,
};

void main() {
  setUpAll(loadFonts);

  void page(String name, String tab, {Size size = const Size(1560, 1080), bool dark = false, bool en = false, bool open = false, bool list = false}) =>
      testWidgets('$name $tab', (t) async {
        final k = Kd();
        if (en) k.local['lang'] = 'en';
        if (open) k.e.on['mainIsInstalled'] = (_) => false; // not installed: the security page is not locked
        await k.start(t, dark: dark, size: size, dpr: 1.5);
        DesktopTabPage.onAddSetting(initialPage: pages[tab]!);
        await k.settle(t);
        expect(find.text(en ? 'About KAYAN DESK' : 'عن KAYAN DESK'), findsWidgets);
        if (list) {
          final root = find.byType(DesktopSettingPage);
          List<T> all<T extends Widget>() => t.widgetList<T>(find.descendant(of: root, matching: find.byWidgetPredicate((w) => w is T))).toList();
          final texts = all<Text>().map((w) => w.data ?? '').where((s) => s.isNotEmpty).toList()..sort();
          final radios = find.descendant(of: root, matching: find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('Radio<'))).evaluate().length;
          File('../set_list_$tab.txt').writeAsStringSync(
              'ticks ${all<Checkbox>().length}\nchoices $radios\nlists ${all<DropdownButton<String>>().length}\nbuttons ${all<ElevatedButton>().length}\n${texts.join('\n')}\n');
        }
        debugDisableShadows = false;
        t.binding.reassembleApplication();
        await k.settle(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/set_${name}_$tab.png'));
        debugDisableShadows = true;
        await k.stop(t);
      });

  for (final tab in pages.keys) {
    page('full', tab, size: const Size(1560, 2700), list: true);
  }
  page('open', 'safety', size: const Size(1560, 2700), open: true);
  page('dark', 'general', dark: true);
  page('small', 'general', size: const Size(1260, 1140));
  page('small', 'safety', size: const Size(1260, 1140));
  page('english', 'general', en: true);
  page('english', 'about', en: true);
}
