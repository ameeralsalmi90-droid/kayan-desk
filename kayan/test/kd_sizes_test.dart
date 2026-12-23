// UI12: sizes and scales (simulated). Any overflow or layout error fails the test.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  for (final (w, h) in [(1040.0, 720.0), (800.0, 600.0)]) {
    for (final en in [false, true]) {
      testWidgets('no text is cut at ${w.toInt()}x${h.toInt()} ${en ? 'English' : 'Arabic'}', (t) async {
        final k = Kd();
        if (en) k.local['lang'] = 'en';
        await k.start(t, size: Size(w, h), dpr: 1);
        final cut = [
          for (final p in t.allRenderObjects.whereType<RenderParagraph>())
            if (p.didExceedMaxLines) p.text.toPlainText()
        ];
        expect(cut, isEmpty);
        await k.stop(t);
      });
    }
  }
  test('the window grows 30 % x 20 % once, around its centre and inside the screen', () {
    // 200 %: 1600 x 1200 becomes 2080 x 1440
    const work = Rect.fromLTWH(0, 0, 3120, 1984);
    expect(kdGrown(const Rect.fromLTWH(760, 392, 1600, 1200), work, 2), const Rect.fromLTWH(520, 272, 2080, 1440));
    // near a corner it moves inside
    expect(kdGrown(const Rect.fromLTWH(2300, 1000, 1600, 1200), work, 2), const Rect.fromLTWH(1040, 544, 2080, 1440));
    // small screen: no larger than the work area
    expect(kdGrown(const Rect.fromLTWH(100, 50, 800, 600), const Rect.fromLTWH(0, 0, 1024, 728), 1),
        const Rect.fromLTWH(0, 0, 1024, 720));
    // a larger window is left alone
    expect(kdGrown(const Rect.fromLTWH(0, 0, 1200, 800), const Rect.fromLTWH(0, 0, 1920, 1040), 1), null);
    // second screen on the left
    expect(kdGrown(const Rect.fromLTWH(-1500, 100, 800, 600), const Rect.fromLTWH(-1920, 0, 1920, 1040), 1),
        const Rect.fromLTWH(-1620, 40, 1040, 720));
  });

  testWidgets('Tajawal stays thin on the page, in the support dialog and on the cards', (t) async {
    final k = Kd();
    k.flutterLocal['peer-card-ui-type'] = '0';
    await k.start(t);
    await t.tap(find.text('طلب دعم كيان').first);
    await k.settle(t);
    final heavy = <String>{};
    for (final p in t.allRenderObjects.whereType<RenderParagraph>()) {
      void walk(InlineSpan s, int w) {
        final own = s.style?.fontWeight?.value ?? w;
        if (s is TextSpan) {
          if ((s.text ?? '').trim().isNotEmpty && own > 500) heavy.add(s.text!);
          for (final c in s.children ?? const <InlineSpan>[]) walk(c, own);
        }
      }
      walk(p.text, 400);
    }
    expect(heavy.difference({'KAYAN', 'DESK'}), isEmpty);
    await k.stop(t);
  });

  testWidgets('the search box fills its height on Windows', (t) async {
    final k = Kd();
    await k.start(t);
    final box = t.getRect(find.byType(KdSearchField));
    final hint = t.getRect(find.text('بحث عن جهاز'));
    expect((hint.center.dy - box.center.dy).abs() < 1.5, true, reason: 'box $box hint $hint');
    await k.stop(t);
  });
}
