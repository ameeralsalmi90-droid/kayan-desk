// The update notice: a newer version, nothing when current or offline, and "updated" once after an update.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  final next = find.textContaining('يتوفر الإصدار'), done = find.textContaining('تم التحديث إلى');

  Future<Kd> open(WidgetTester t, String latest, {String seen = '', Size size = const Size(1560, 1080)}) async {
    kdLatestVersion = () async => latest;
    final k = Kd();
    if (seen.isNotEmpty) k.flutterLocal['kd-seen-version'] = seen;
    await k.start(t, dark: true, size: size);
    await t.pump(const Duration(seconds: 21));
    await k.settle(t);
    return k;
  }

  test('versions are compared as numbers', () {
    expect(kdNewer('1.0.12', '1.0.9'), true);
    expect(kdNewer('1.0.9', '1.0.12'), false);
    expect(kdNewer('1.0.11', '1.0.11'), false);
    expect(kdNewer('2.0.0', '1.9.9'), true);
  });
  testWidgets('newer: one line in the bar', (t) async {
    final k = await open(t, '9.0.0');
    expect(next, findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/upd_new.png'));
    await k.stop(t);
  });
  testWidgets('header mark: shown for a newer version, opens About', (t) async {
    final k = await open(t, '9.0.0');
    final mark = find.byType(KdNewVersionMark);
    expect(find.descendant(of: mark, matching: find.text('تحديث 9.0.0')), findsOneWidget);
    await t.tap(find.descendant(of: mark, matching: find.byType(InkWell)));
    await k.settle(t);
    expect(find.text('البحث عن إصدار جديد'), findsOneWidget);
    await k.stop(t);
  });
  for (final w in [2880.0, 1560.0, 1500.0, 1380.0, 1300.0, 1240.0, 1120.0, 1050.0, 1000.0, 800.0, 720.0, 660.0]) {
    testWidgets('header mark fits at ${w ~/ 1.5}', (t) async {
      final k = await open(t, '9.0.0', size: Size(w, 1080));
      expect(find.descendant(of: find.byType(KdNewVersionMark), matching: find.byType(KdIcon)), findsOneWidget);
      if (w == 1300) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/upd_narrow.png'));
      await k.stop(t);
    });
  }
  for (final w in [1120.0, 1050.0]) {
    testWidgets('no mark, same width ${w ~/ 1.5}', (t) async {
      final k = await open(t, '', size: Size(w, 1080));
      await k.stop(t);
    });
  }
  for (final (name, latest, seen, dpr) in [('new', '9.0.0', '', 1.5), ('done', '', '1.0.0', 1.5), ('none', '', '', 1.0)]) {
    testWidgets('customer edition: $name', (t) async {
      kdLatestVersion = () async => latest;
      final k = Kd();
      k.e.on['isIncomingOnly'] = (_) => true;
      if (seen.isNotEmpty) k.flutterLocal['kd-seen-version'] = seen;
      await k.start(t, size: Size(380 * dpr, 640 * dpr), dpr: dpr);
      await t.pump(const Duration(seconds: 21));
      await k.settle(t);
      // the program sets its own window size: look at the page in exactly that window
      Future<void> fit() async {
        await t.pump(const Duration(milliseconds: 400));
        final home = getIncomingOnlyHomeSize();
        t.view.physicalSize = home * dpr;
        await k.settle(t);
        final foot = t.getRect(find.text('English'));
        expect(foot.bottom <= home.height, true, reason: 'footer $foot in $home');
        expect(home.height - foot.bottom < 40, true, reason: 'no empty space: $foot in $home');
        expect(t.takeException(), isNull);
      }

      await fit();
      expect(find.text('جاهز'), findsOneWidget, reason: 'the footer shows the real status');
      expect(find.text('غير متصل'), findsNothing);
      if (name == 'none') {
        for (final (n, text) in [(0, 'جارٍ الاتصال'), (-1, 'غير متصل'), (1, 'جاهز')]) {
          k.e.on['mainGetConnectStatus'] = (_) => Future.value('{"status_num":$n,"video_conn_count":0}');
          await t.pump(const Duration(milliseconds: 1100));
          await k.settle(t);
          expect(find.text(text), findsOneWidget, reason: 'status $n');
        }
      }
      if (name == 'done') {
        final before = getIncomingOnlyHomeSize().height;
        final gold = matchesGoldenFile('shots/upd_customer_done.png');
        await expectLater(find.byType(MaterialApp), gold);
        await t.tap(done);
        await k.settle(t);
        await fit();
        expect(getIncomingOnlyHomeSize().height < before, true, reason: 'the window gives the space back');
      }
      expect(find.textContaining('يتوفر الإصدار 9.0.0'), name == 'new' ? findsOneWidget : findsNothing);
      expect(find.textContaining('تم التحديث إلى الإصدار'), findsNothing);
      expect(t.takeException(), isNull);
      if (name == 'new') await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/upd_customer_$name.png'));
      await k.stop(t);
    });
  }
  testWidgets('newer, narrow window: no overflow', (t) async {
    final k = await open(t, '9.0.0', size: const Size(1200, 900));
    expect(next, findsOneWidget);
    await k.stop(t);
  });
  for (final v in ['', kdVersion, '0.9.0']) {
    testWidgets('nothing to say for "$v"', (t) async {
      final k = await open(t, v);
      expect(next, findsNothing);
      expect(done, findsNothing);
      expect(find.descendant(of: find.byType(KdNewVersionMark), matching: find.byType(KdIcon)), findsNothing);
      expect(k.flutterLocal['kd-seen-version'], kdVersion);
      await k.stop(t);
    });
  }
  testWidgets('after an update: said once, hidden by a click', (t) async {
    final k = await open(t, kdVersion, seen: '1.0.1');
    expect(done, findsOneWidget);
    expect(k.flutterLocal['kd-seen-version'], kdVersion);
    await t.tap(done);
    await k.settle(t);
    expect(done, findsNothing);
    await k.stop(t);
  });
}
