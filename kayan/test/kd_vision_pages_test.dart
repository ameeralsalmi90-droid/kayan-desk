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

  for (final (p, n) in [(KvPage.overview, 'overview'), (KvPage.records, 'records'), (KvPage.rules, 'rules'), (KvPage.devices, 'devices'), (KvPage.privacy, 'privacy'), (KvPage.analytics, 'analytics')]) {
    page('page $n opens, at every size, without overflow', (t, k, s) async {
      await startLab(t, s);
      if (p != KvPage.privacy) kvLabBoards(s);
      s.lab('day');
      s.lab('sale');
      kvGo.value = p;
      await open(t, k);
      await k.settle(t);
      expect(find.byType(switch (p) { KvPage.overview => KvOverview, KvPage.records => KvRecords, KvPage.rules => KvRulesPage, KvPage.devices => KvDevicesPage, KvPage.privacy => KvPrivacyPage, _ => KvAnalyticsPage }), findsOneWidget);
      await shot(t, 'cam-$n');
      for (final (w, h, d) in [(1366.0, 768.0, 1.0), (1366.0, 768.0, 1.25), (1920.0, 1080.0, 1.5)]) {
        t.view.physicalSize = Size(w, h);
        t.view.devicePixelRatio = d;
        await k.settle(t);
      }
      await shot(t, 'cam-$n-150');
    });
  }

  page('English, light: rules and live', (t, k, s) async {
    await startLab(t, s);
    await open(t, k);
    await waitFor(t, () => live(t) >= 3, 'live', s: 25);
    await shot(t, 'cam-live-en');
    kvGo.value = KvPage.rules;
    await k.settle(t);
    await shot(t, 'cam-rules-en');
  }, dark: false, lang: 'en', size: const Size(1366, 768));

}
