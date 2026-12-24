// Daily use: the time of the last connection, names, connected first, the held update, and the way to the other parts.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  tearDown(() {
    kdListHover = false;
    kdOrderReset();
    kdHeldVersion.value = '';
    kdVisionOn.value = false;
    kdReadHeld = () => '';
    kdLatestVersion = () async => '';
  });
  Future<Kd> open(WidgetTester t, {Size size = const Size(2000, 1280), void Function(Kd k)? before, int count = 5}) async {
    final k = Kd(count: count);
    before?.call(k);
    k.flutterLocal['peer-card-ui-type'] = '2';
    await k.start(t, dark: true, size: size);
    await k.settle(t);
    return k;
  }

  // names from top to bottom, as they stand in the window
  List<String> order(WidgetTester t, List<String> of) {
    final y = {for (final n in of) n: t.getCenter(find.text(n).first).dy};
    return [...of]..sort((a, b) => y[a]!.compareTo(y[b]!));
  }

  testWidgets('when, not how long ago', (t) async {
    final k = await open(t);
    final now = DateTime(2026, 12, 24, 14, 30);
    String at(DateTime d) => kdWhen(d.millisecondsSinceEpoch, now: now);
    expect(kdWhen(0), 'غير مسجّل');
    expect(at(DateTime(2026, 12, 24, 14, 29, 40)), 'الآن');
    expect(at(DateTime(2026, 12, 24, 14, 5)), 'اليوم 2:05 م');
    expect(at(DateTime(2026, 12, 24, 0, 7)), 'اليوم 12:07 ص');
    expect(at(DateTime(2026, 12, 23, 23, 59)), 'أمس 11:59 م');
    expect(at(DateTime(2026, 12, 20, 12, 0)), 'الأحد 12:00 م');
    expect(at(DateTime(2026, 12, 17, 12, 0)), '2026-12-17');
    await k.stop(t);
  });

  testWidgets('last connection: the new place wins, the old one still counts, removal clears it', (t) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final k = await open(t, before: (k) {
      k.flutterLocal['kd-last:${ids[2]}'] = '$now';
      k.peerFlutter.remove(ids[3]);
    });
    expect(kdLastConnected(ids[2]), now);
    expect(kdLastConnected(ids[0]), greaterThan(0));
    expect(kdLastConnected(ids[3]), 0);
    await kdForgetLast(ids[2]);
    expect(k.flutterLocal['kd-last:${ids[2]}'], '');
    await k.stop(t);
  });

  testWidgets('connected first; nothing moves under the pointer', (t) async {
    final k = await open(t);
    expect(order(t, names), [names[0], names[1], names[3], names[2], names[4]]);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/daily_list.png'));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.text(names[1])));
    await k.settle(t);
    expect(kdListHover, true);
    k.online = {ids[4]};
    await k.answer(ids);
    await k.settle(t);
    expect(order(t, names), [names[0], names[1], names[3], names[2], names[4]], reason: 'held while pointed at');
    await mouse.moveTo(Offset.zero);
    await k.settle(t);
    expect(order(t, names).first, names[4]);
    await mouse.removePointer();
    await k.stop(t);
  });

  testWidgets('narrow columns: no time is cut, in both languages', (t) async {
    for (final en in [false, true]) {
      final k = await open(t, size: const Size(1200, 900), before: (k) {
        if (en) k.local['lang'] = 'en';
        final n = DateTime.now();
        for (var i = 0; i < 5; i++) {
          k.peerFlutter[ids[i]] = {'kd-last': '${DateTime(n.year, n.month, n.day - i, 0, 38).millisecondsSinceEpoch}'};
        }
      });
      expect([for (final p in t.allRenderObjects.whereType<RenderParagraph>()) if (p.didExceedMaxLines) p.text.toPlainText()], isEmpty);
      await k.stop(t);
    }
  });

  testWidgets('switched off: the order of the sessions stays', (t) async {
    final k = await open(t, before: (k) => k.flutterLocal[kKdOnlineTop] = 'N');
    expect(order(t, names), names);
    await k.stop(t);
  });

  testWidgets('a device without a name offers one', (t) async {
    final set = <String, String>{};
    final k = await open(t, count: 6, before: (k) => k.e.on['mainSetPeerAlias'] = (a) {
          set[a['id']] = a['alias'];
          k.recent[5]['alias'] = a['alias'];
          return Future<void>.value();
        });
    final pen = find.byTooltip('تسمية الجهاز');
    expect(pen, findsOneWidget);
    await t.tap(pen);
    await k.settle(t);
    await t.enterText(find.byType(TextField).last, ' كاشير فرع الشمال ');
    await t.tap(find.text(translate('OK')).last);
    await k.settle(t);
    expect(set, {'200000005': 'كاشير فرع الشمال'});
    expect(find.text('كاشير فرع الشمال'), findsOneWidget);
    expect(pen, findsNothing);
    await k.stop(t);
  });

  testWidgets('update held by a session', (t) async {
    kdReadHeld = () => '9.0.0';
    final k = await open(t);
    expect(find.textContaining('الإصدار 9.0.0 جاهز'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/daily_held.png'));
    for (final bad in ['', '0.0.1', kdVersion, 'x; 9.9.9', '9.9']) {
      kdReadHeld = () => bad;
      kdLookHeld();
      expect(kdHeldVersion.value, '', reason: bad);
    }
    await k.stop(t);
  });

  testWidgets('More leads to the cameras, and goes once nothing is left to offer', (t) async {
    final k = await open(t);
    await t.tap(find.text('المزيد'));
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/daily_more.png'));
    expect(kdVisionOn.value, false, reason: 'off until chosen');
    await t.tap(find.text('كاميرات المراقبة'));
    await k.settle(t);
    expect(kdVisionOn.value, true);
    expect(kdTop.value, 3);
    expect(find.text('المزيد'), kdMoreItems().isEmpty ? findsNothing : findsOneWidget);
    await kdVisionSet(false);
    await k.stop(t);
  });

  // every width in small steps, in both languages, with and without the update mark
  for (final en in [false, true]) {
    testWidgets('the bar fits at every width ${en ? 'English' : 'Arabic'}', (t) async {
      final k = await open(t, before: (k) {
        if (en) k.local['lang'] = 'en';
      });
      for (final cams in [false, true]) {
        for (final next in ['', '1.0.188']) {
          kdVisionOn.value = cams;
          kdNextVersion.value = next;
          for (var w = 440.0; w <= 1500; w += 12) {
            t.view.physicalSize = Size(w * 1.5, 1080);
            await t.pump(const Duration(milliseconds: 60));
            expect(t.takeException(), isNull, reason: '$w cameras $cams update "$next"');
          }
        }
      }
      kdVisionOn.value = false;
      kdNextVersion.value = '';
      await k.settle(t);
      await k.stop(t);
    });
  }

  for (final w in [2880.0, 1560.0, 1500.0, 1380.0, 1300.0, 1240.0, 1120.0, 1050.0, 1000.0, 800.0, 720.0, 660.0]) {
    testWidgets('the bar fits at ${w ~/ 1.5}, cameras on and off', (t) async {
      final k = await open(t, size: Size(w, 1080));
      expect(t.takeException(), isNull);
      kdVisionOn.value = true;
      await k.settle(t);
      expect(t.takeException(), isNull);
      kdVisionOn.value = false;
      await k.settle(t);
      await k.stop(t);
    });
  }
}
