// The plan and the room: nothing changes while the plan is only compared; once KAYAN switches it on, losing the licence
// never opens more, and the free parts go on.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kb_lab.dart';
import 'kd_harness.dart';
import 'kd_wall_test.dart' show Eng;

void main() {
  setUpAll(loadFonts);
  tearDown(() {
    kbPlans = null;
    kvLabAllowed = false;
  });

  test('switched on once, it stays on without a licence: paid parts closed, free parts open', () async {
    kvLabAllowed = true;
    final keep = KvMemorySecrets(), p = KbPlans(secrets: keep, device: 'pc-1', url: 'http://127.0.0.1:9');
    expect((p.enforce, p.has('room'), await p.take('desk', 'x')), (false, true, null)); // only compared
    keep.put('plans/enforce', '1');
    expect((p.enforce, p.has('room'), p.has('live_local')), (true, false, true));
    expect((await p.take('desk', 'x'), await p.take('cameras', 'a'), await p.take('cameras', 'b')), (KbWhy.plan, null, KbWhy.full));
    p.dispose();
  });

  for (final on in [false, true]) {
    testWidgets('room with the plan ${on ? 'switched on: it says why and offers the plans' : 'only compared: as before'}', (t) async {
      KdWall.reset();
      kvLabAllowed = true;
      final keep = KvMemorySecrets(), k = Kd(), e = Eng(k);
      if (on) keep.put('plans/enforce', '1');
      kbPlans = KbPlans(secrets: keep, device: 'pc-1', url: 'http://127.0.0.1:9');
      k.local[kKdWall] = '["123456781"]';
      await k.start(t);
      await t.tap(find.text('غرفة المتابعة'));
      await k.settle(t);
      expect(KdWall.one.tiles.single.state, on ? KdWallState.plan : isNot(KdWallState.plan));
      expect(find.text('غير مشمول في باقة هذا الفرع'), on ? findsOneWidget : findsNothing);
      expect(e.log.isEmpty, on);
      await k.stop(t);
      await k.settle(t);
      KdWall.reset();
      await t.pump(const Duration(seconds: 61));
    });
  }
}
