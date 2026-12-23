// Pictures of the real page with made-up data. flutter test --update-goldens test/kd_shots_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  final all = find.byType(MaterialApp);
  void shot(String name, Future<void> Function(WidgetTester t, Kd k) run) => testWidgets(name, (t) async {
        final k = Kd();
        await run(t, k);
        debugDisableShadows = false; // real shadows, not the test outline
        t.binding.reassembleApplication();
        await k.settle(t);
        await expectLater(all, matchesGoldenFile('shots/$name.png'));
        debugDisableShadows = true;
        await k.stop(t);
      });
  Future<void> open(WidgetTester t, Kd k, String page) async {
    await t.tap(find.text(page).first);
    await k.settle(t);
  }

  shot('light', (t, k) => k.start(t));
  shot('dark', (t, k) => k.start(t, dark: true));
  shot('before', (t, k) => k.start(t, size: const Size(1200, 900), dpr: 1.5));
  shot('empty', (t, k) async {
    k.favs.clear();
    await k.start(t);
    await open(t, k, 'المفضلة');
  });
  shot('small', (t, k) => k.start(t, size: const Size(960, 760), dpr: 1.5));
  shot('classic', (t, k) {
    k.flutterLocal['peer-card-ui-type'] = '2';
    return k.start(t, classic: true);
  });
  shot('customer', (t, k) {
    k.e.on['isIncomingOnly'] = (_) => true;
    return k.start(t, size: const Size(570, 960), dpr: 1.5);
  });
  shot('english', (t, k) {
    k.local['lang'] = 'en';
    return k.start(t);
  });
  shot('devices', (t, k) async {
    await k.start(t);
    await open(t, k, 'أجهزتي');
  });
  shot('monitoring', (t, k) async {
    await k.start(t);
    await open(t, k, 'غرفة المتابعة');
  });
  shot('support', (t, k) async {
    await k.start(t);
    await open(t, k, 'طلب دعم كيان');
  });
  shot('more', (t, k) async {
    await k.start(t);
    await t.tap(find.byTooltip('المزيد من طرق الاتصال'));
    await k.settle(t);
  });
  shot('cards', (t, k) async {
    k.flutterLocal['peer-card-ui-type'] = '0';
    await k.start(t);
  });
  shot('medium', (t, k) => k.start(t, size: const Size(1366, 768), dpr: 1.5));
  shot('narrow', (t, k) => k.start(t, size: const Size(840, 1400), dpr: 2));
}
