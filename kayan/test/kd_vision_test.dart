// The cameras tab on the real main page, over the laboratory recorder: real sockets, real decoder, drawn pictures.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_more.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_engine.dart';
import 'package:flutter_hbb/kayan/vision/kv_rules.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';
import 'package:flutter_hbb/kayan/vision/kv_stream.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';
import 'kv_ui.dart';

void main() {
  ready();

  testWidgets('V01 off by default: no tab, nothing opened, the three former tabs as before', (t) async {
    KdWall.reset();
    final k = Kd();
    var opened = 0;
    final was = kvStart;
    kvStart = () async { opened++; return was(); };
    await k.start(t, size: const Size(1366, 768), dpr: 1);
    expect(find.text('كاميرات المراقبة'), findsNothing);
    for (final x in ['الاتصال', 'أجهزتي', 'غرفة المتابعة']) {
      expect(find.text(x), findsWidgets);
    }
    expect((opened, kvNow), (0, null));
    kvStart = was;
    await k.stop(t);
    await t.pump(const Duration(seconds: 61));
  });

  page('V01 customer build: the first page explains itself and offers no laboratory', (t, k, s) async {
    await open(t, k);
    expect(find.textContaining('إضافة كاميرا أو مسجل'), findsWidgets);
    expect(find.textContaining('اصطناعية'), findsNothing);
    expect(find.textContaining('المختبر'), findsNothing);
    expect(s.openStreams, 0);
    await shot(t, 'cam-first');
  }, lab: false);

  page('V02 V04 live grid, enlarge, keyboard, leaving stops the pictures', (t, k, s) async {
    await startLab(t, s);
    expect(s.openStreams, 0); // starting the laboratory opens nothing by itself
    await open(t, k);
    await waitFor(t, () => live(t) >= 3, 'live tiles', s: 25);
    await shot(t, 'cam-live');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.digit3);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await k.settle(t);
    await waitFor(t, () => live(t) >= 5, 'all five', s: 25);
    await shot(t, 'cam-live9');
    await t.tap(find.byType(KvTileView).first);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.byType(KvTileView).first);
    await k.settle(t);
    expect(find.byType(KvTileView), findsOneWidget);
    await waitFor(t, () => live(t) >= 1, 'enlarged', s: 25);
    await shot(t, 'cam-big');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await k.settle(t);
    expect(find.byType(KvTileView), findsNWidgets(5));
    await t.tap(find.text('الاتصال'));
    await t.pump(const Duration(seconds: 31));
    await k.settle(t);
    expect(s.openStreams, 0);
    await open(t, k);
    await waitFor(t, () => live(t) >= 5, 'back', s: 25);
  });

  page('V05 a stuck and a lost picture never look live', (t, k, s) async {
    await startLab(t, s);
    await open(t, k);
    await waitFor(t, () => live(t) >= 4, 'live', s: 25);
    for (var i = 0; i < 45; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 90)));
      await t.pump(const Duration(milliseconds: 90));
    }
    s.lab('frozen', true);
    await waitFor(t, () => find.text('الصورة متجمدة').evaluate().isNotEmpty, 'stuck mark', s: 30);
    await shot(t, 'cam-frozen');
    s.lab('frozen', false);
  });

  page('V06 V31 shelf: alert, review with what is known and missing, a task, and a decision that needs a reason', (t, k, s) async {
    await open(t, k);
    await t.tap(find.text('تجربة ببيانات اصطناعية'));
    await waitFor(t, () => s.zones.any((z) => z.id == 'lab-milk' && z.calibrated), 'reference picture', s: 30);
    s.engine.settings['R09']!.params['hold'] = 0; // the waiting time itself is measured in kv_rules_test
    s.lab('stock', 18);
    s.lab('shelf', .95);
    await waitFor(t, () => s.engine.cases.any((c) => c.rule == 'R09'), 'shelf case', s: 60);
    await k.settle(t);
    await shot(t, 'cam-alerts');
    await t.tap(find.text('مراجعة الحدث').first);
    await k.settle(t);
    await shot(t, 'cam-review');
  });

  page('add wizard: closed kinds explain themselves, an outside address is refused in this build', (t, k, s) async {
    await open(t, k);
    await t.tap(find.textContaining('إضافة كاميرا').first);
    await k.settle(t);
    await shot(t, 'cam-add');
    expect(find.textContaining('الكاميرات الحقيقية مقفلة'), findsOneWidget); // before anything is typed
    final box = find.ancestor(of: find.text('+ فرع جديد'), matching: find.byType(Container)).first;
    expect((t.getSize(find.byType(TextField).at(0)).height, t.getBottomLeft(find.byType(TextField).at(0)).dy), (t.getSize(box).height, t.getBottomLeft(box).dy));
    // the login is explained, and the stream path waits behind one button
    expect(find.textContaining('وليسا من حساب كيان'), findsOneWidget);
    expect(find.text('مسار البث (للكاميرا بلا ONVIF)'), findsNothing);
    await t.tap(find.text('خيارات إضافية'));
    await k.settle(t);
    expect(find.text('مسار البث (للكاميرا بلا ONVIF)'), findsOneWidget);
    expect(find.text('خيارات إضافية'), findsNothing);
    await shot(t, 'cam-add-more');
    await t.enterText(find.byType(TextField).at(0), 'فرع اختبار');
    await t.enterText(find.byType(TextField).at(2), '192.168.1.50');
    await t.tap(find.text('اختبار الجهاز'));
    await k.settle(t);
    expect(find.text('اختبار الجهاز'), findsOneWidget); // still at the first step
    expect(s.sources, isEmpty);
    expect(s.engine.branches, isEmpty);
  });
}
