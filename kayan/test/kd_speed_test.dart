// UI11: 0, 5, 100 and 1000 made-up devices, new home against the former one (debug build, so compare, don't quote).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  testWidgets('warm up', (t) async {
    for (final c in [true, false]) {
      final k = Kd(count: 100);
      await k.start(t, classic: c);
      await k.stop(t);
    }
  });
  for (final n in [0, 5, 100, 1000]) {
    testWidgets('UI11 $n devices', (t) async {
      final out = <String>[];
      final ms = <bool, List<int>>{};
      for (final classic in [true, false]) {
        final k = Kd(count: n);
        k.flutterLocal['peer-card-ui-type'] = '2';
        final w = Stopwatch()..start();
        await k.start(t, classic: classic);
        final open = w.elapsedMilliseconds;
        w.reset();
        peerSearchText.value = 'TEST-99';
        await k.settle(t);
        final search = w.elapsedMilliseconds;
        peerSearchText.value = '';
        await k.settle(t);
        w.reset();
        final list = find.byType(Scrollable).last;
        for (var i = 0; i < 20 && n > 5; i++) {
          await t.drag(list, const Offset(0, -300), warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 16));
        }
        final scroll = w.elapsedMilliseconds;
        expect(t.takeException(), isNull);
        if (!classic && n == 1000) expect(find.byType(KdIconButton).evaluate().length < 120, true, reason: 'only visible rows are built');
        ms[classic] = [open, search, scroll];
        out.add('${classic ? 'former' : 'new'} open $open search $search scroll $scroll ms, rss ${ProcessInfo.currentRss ~/ 1048576} MB');
        await k.stop(t);
      }
      debugPrint('TIMING $n: ${out.join(' || ')}');
    });
  }
}
