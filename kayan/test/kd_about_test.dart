// "About KAYAN DESK": the owner's rights, the version, and the button that looks for a new version.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  final said = {
    '9.0.0': 'يتوفر الإصدار 9.0.0',
    kdVersion: 'لديك أحدث إصدار',
    '': 'تعذّر الفحص',
  };

  Future<Kd> open(WidgetTester t, {Size size = const Size(1920, 1040), double dpr = 1}) async {
    final k = Kd();
    await k.start(t, dark: true, size: size, dpr: dpr);
    DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.about);
    await k.settle(t);
    return k;
  }

  for (final e in said.entries) {
    testWidgets('about: latest is "${e.key}"', (t) async {
      var asked = 0;
      kdLatestVersion = () async {
        asked++;
        return e.key;
      };
      final k = await open(t);
      expect(find.textContaining('شركة كيان الإبداع الحديثة'), findsOneWidget);
      expect(find.textContaining('جميع الحقوق محفوظة'), findsOneWidget);
      expect(find.text(kdVersion), findsOneWidget);
      expect(find.textContaining('RustDesk'), findsNothing);
      final before = asked;
      await t.tap(find.text('البحث عن إصدار جديد'));
      await k.settle(t);
      expect(asked, before + 1);
      expect(find.textContaining(e.value), findsOneWidget);
      if (e.key == '9.0.0') await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/about_dark.png'));
      await k.stop(t);
    });
  }

  testWidgets('about: the open-source notice stays, smallest window', (t) async {
    kdLatestVersion = () async => '';
    final k = await open(t, size: const Size(1040, 720));
    await t.tap(find.text('الترخيص والمصدر'));
    await k.settle(t);
    expect(find.textContaining('Based on RustDesk © Purslane Tech Pte. Ltd.'), findsOneWidget);
    expect(find.text('فتح المصدر'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/about_licence.png'));
    await k.stop(t);
  });
}
