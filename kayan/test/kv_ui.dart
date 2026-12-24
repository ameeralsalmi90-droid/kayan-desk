// The cameras tab on the real main page: what its tests share.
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

Future<void> waitFor(WidgetTester t, bool Function() ok, String what, {int s = 20}) async {
  final w = Stopwatch()..start();
  while (!ok()) {
    if (w.elapsed.inSeconds > s) fail('no $what after $s s');
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> shot(WidgetTester t, String name) => expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));

late Directory dir;
int turn = 0;
void ready() {
  setUpAll(() async {
    await loadFonts();
    dir = Directory.systemTemp.createTempSync('kvui');
    kdDataFolder = () => dir.path;
    kbStart = () => null;
    kvStart = () => KvService.open(Directory('${dir.path}/vision'), secrets: KvMemorySecrets()); // never this computer's own password store
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

}

void page(String name, Future<void> Function(WidgetTester t, Kd k, KvService s) run, {bool lab = true, bool on = true, Size size = const Size(1920, 1080), double dpr = 1, bool dark = true, String lang = '', double text = 1}) => testWidgets(name, (t) async {
        HttpOverrides.global = null;
        kvLabAllowed = lab;
        kvGo.value = KvPage.live;
        KdWall.reset();
        final k = Kd();
        if (on) k.local[kKdVision] = 'Y';
        if (lang.isNotEmpty) k.local['lang'] = lang;
        final s = (await t.runAsync(() => KvService.open(Directory('${dir.path}/${turn++}'), secrets: KvMemorySecrets())))!;
        kvNow = s;
        await k.start(t, size: size, dpr: dpr, dark: dark, textScale: text);
        try {
          await run(t, k, s);
        } finally {
          await t.runAsync(() async {
            if (s.labOn) await s.stopLab();
          });
          await k.stop(t);
          kvNow = null;
          kdVisionOn.value = false;
          await t.runAsync(s.close);
          kvLabAllowed = false;
          await t.pump(const Duration(seconds: 61));
        }
      });
Future<void> open(WidgetTester t, Kd k) async {
    await t.tap(find.text(kdT('كاميرات المراقبة', 'Cameras')));
    await k.settle(t);
  }

Future<void> startLab(WidgetTester t, KvService s) async {
    await t.runAsync(s.startLab);
    await waitFor(t, () => s.sources.length == 2, 'laboratory');
  }

int live(WidgetTester t) => find.text(kdT('مباشر', 'Live')).evaluate().length;

