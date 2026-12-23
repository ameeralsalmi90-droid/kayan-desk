// UI12: sizes and scales (simulated). Any overflow or layout error fails the test.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  for (final (w, h) in [(1366.0, 768.0), (1920.0, 1080.0)]) {
    for (final s in [1.0, 1.25, 1.5, 2.0]) {
      testWidgets('UI12 ${w.toInt()}x${h.toInt()} at ${(s * 100).toInt()}% (simulated)', (t) async {
        for (final page in ['الاتصال', 'أجهزتي', 'غرفة المتابعة']) {
          final k = Kd();
          await k.start(t, size: Size(w, h), dpr: s);
          await t.tap(find.text(page).first);
          await k.settle(t);
          expect(t.takeException(), isNull);
          await k.stop(t);
        }
      });
    }
  }
  for (final (w, h) in [(640.0, 480.0), (520.0, 400.0), (420.0, 360.0)]) {
    for (final en in [false, true]) {
      testWidgets('UI12 window ${w.toInt()}x${h.toInt()} ${en ? 'English' : 'Arabic'}: nothing cut, all reachable', (t) async {
        final k = Kd();
        if (en) k.local['lang'] = 'en';
        await k.start(t, size: Size(w, h), dpr: 1);
        expect(t.takeException(), isNull);
        final b = t.getRect(find.byType(KdConnectButton));
        expect(b.left >= 0 && b.right <= w, true, reason: '$b');
        await t.scrollUntilVisible(find.byType(KdListHeader), 120, scrollable: find.byType(Scrollable).first);
        await k.settle(t);
        expect(find.byType(KdListHeader).hitTestable(), findsOneWidget);
        await k.stop(t);
      });
    }
  }
  testWidgets('UI12 large text (150%) does not break the page', (t) async {
    final k = Kd();
    await k.start(t, textScale: 1.5);
    expect(t.takeException(), isNull);
    await k.stop(t);
  });
}
