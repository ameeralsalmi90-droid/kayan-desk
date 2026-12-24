// KAYAN VISION next to the functions that were there before: what must not change, and what a customer build refuses.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';
import 'kd_wall_test.dart' show Eng;
import 'kv_ui.dart';

/// Everything the program keeps, in one comparable text. [but]: the module's own keys.
String kept(Kd k, {bool but = false}) => [
      for (final m in [k.local, k.flutterLocal, k.options])
        [for (final e in m.entries) if (!but || e.key != kKdVision) '${e.key}=${e.value}']..sort(),
      k.favs,
      [for (final r in k.recent) r['id']],
      k.peerFlutter,
    ].toString();

KvSource source(String host, {bool lab = false}) => KvSource(id: 'x', branch: 'b', name: 'x', kind: KvKind.ip, host: host, port: 554, user: 'u', lab: lab, channels: [KvChannel('x/1', '1', 'x', main: Uri.parse('rtsp://$host:554/x'))]);

void main() {
  ready();

  testWidgets('V17 S01 switched off: three tabs, no camera service, nothing written, no folder', (t) async {
    kvNow = null;
    kvLabAllowed = false;
    kdVisionOn.value = false;
    KdWall.reset();
    final k = Kd(), before = dir.listSync().length;
    await k.start(t);
    final was = kept(k);
    for (final n in ['أجهزتي', 'غرفة المتابعة', 'الاتصال']) {
      await t.tap(find.text(n).first);
      await k.settle(t);
    }
    expect(find.text('كاميرات المراقبة'), findsNothing);
    expect((kvNow, dir.listSync().length, kept(k)), (null, before, was));
    await k.stop(t);
    KdWall.reset();
    await t.pump(const Duration(seconds: 61));
  });

  page('V18 V19 a running room and the cameras do not touch each other; taking the camera right stops only the cameras', (t, k, s) async {
    final e = Eng(k);
    KdWall.one.add(['123456781']);
    await t.tap(find.text('غرفة المتابعة'));
    await k.settle(t);
    final tile = KdWall.one.tiles.single, ffi = tile.ffi, log = [...e.log];
    expect(ffi, isNotNull);
    expect(e.log.any((l) => l.startsWith('start') && l.contains('view-only')), isTrue, reason: e.log.join(' | '));
    await startLab(t, s);
    await open(t, k);
    await waitFor(t, () => live(t) >= 3, 'cameras', s: 25);
    for (final n in ['الاتصال', 'كاميرات المراقبة', 'غرفة المتابعة', 'كاميرات المراقبة']) {
      await t.tap(find.text(n).first);
      await k.settle(t);
    }
    expect(s.openStreams, greaterThan(0));
    s.switchRole('technician');
    await k.settle(t);
    expect(s.openStreams, 0);
    expect((identical(tile.ffi, ffi), e.log.toString()), (true, log.toString()), reason: 'the session of the room goes on untouched');
    s.switchRole('owner');
  });

  page('V21 on, used, off again: every other setting is as it was, and nothing starts by itself', (t, k, s) async {
    final was = kept(k, but: true);
    kdVisionSet(true);
    await k.settle(t);
    await open(t, k);
    await startLab(t, s);
    await waitFor(t, () => live(t) >= 3, 'cameras', s: 25);
    kdVisionSet(false);
    await k.settle(t);
    expect(find.text('كاميرات المراقبة'), findsNothing);
    expect(s.openStreams, 0);
    expect(kept(k, but: true), was);
    kdVisionSet(true);
    await k.settle(t);
    expect(s.openStreams, 0, reason: 'back on is not started');
    await open(t, k);
    await waitFor(t, () => find.text('لا توجد كاميرات بعد').evaluate().isNotEmpty, 'the page comes back, without the laboratory of before', s: 25);
    expect(kvNow, isNot(s));
    final again = kvNow!;
    await k.settle(t);
    kvNow = s;
    await t.runAsync(again.close);
  }, on: false);

  page('V48 a customer build: no demonstration, no laboratory, and a saved address opens nothing', (t, k, s) async {
    await open(t, k);
    expect(find.text('تجربة ببيانات اصطناعية'), findsNothing);
    expect(find.textContaining('حتى لا يُظن أنه بث حقيقي'), findsOneWidget);
    expect(live(t), 0);
    for (final x in [source('192.168.1.20'), source('192.168.1.20', lab: true), source('127.0.0.1', lab: true)]) {
      expect(() => s.view(x, x.channels.first), throwsA(isA<KvRefused>().having((e) => e.code, 'code', 'lab-only')));
    }
    expect(() => s.view(source('8.8.8.8'), source('8.8.8.8').channels.first), throwsA(isA<KvRefused>().having((e) => e.code, 'code', 'address')));
    expect(s.openStreams, 0);
    kvGuide(t.element(find.byType(KdHomeShell)));
    await k.settle(t);
    expect(find.text('إضافة مسجل واختيار قنواته'), findsOneWidget);
    await shot(t, 'cam-guide');
    final said = s.audit.lines.join(' ');
    expect(said.contains('192.168') || said.contains('rtsp') || said.contains('password'), isFalse);
  }, lab: false);
}
