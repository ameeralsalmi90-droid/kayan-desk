// Defaults: the window opens maximized the first time only, and the screens in dark at a full-screen size.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);

  void screen(WidgetTester t, Kd k, {bool maximized = false}) {
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('window_manager'), (c) async {
      k.windowCalls.add(c.method);
      if (c.method == 'isMaximized') return maximized;
      if (c.method.startsWith('is')) return false;
      if (c.method == 'getBounds') return {'x': 560.0, 'y': 220.0, 'width': 800.0, 'height': 600.0};
      return null;
    });
    m.setMockMethodCallHandler(const MethodChannel('flutter/windowsize'), (c) async => c.method != 'getWindowInfo'
        ? null
        : {
            'frame': [560.0, 220.0, 800.0, 600.0],
            'scaleFactor': 1.0,
            'screen': {
              'frame': [0.0, 0.0, 1920.0, 1080.0],
              'visibleFrame': [0.0, 0.0, 1920.0, 1040.0],
              'scaleFactor': 1.0
            }
          });
    k.windowCalls.clear();
  }

  int times(Kd k) => k.windowCalls.where((c) => c == 'maximize').length;

  testWidgets('maximized the first time, then as the user left it', (t) async {
    final k = Kd();
    await k.start(t);
    screen(t, k);
    await t.runAsync(kdGrowWindowOnce);
    expect(times(k), 1);
    final saved = jsonDecode(k.flutterLocal[windowFramePrefix + WindowType.Main.name]!);
    expect(saved['isMaximized'], true);
    expect([saved['width'], saved['height']], [1040, 720], reason: 'the size after restore down');
    // the user made it smaller and opened the program again
    await t.runAsync(kdGrowWindowOnce);
    expect(times(k), 1);
    await k.stop(t);
  });

  testWidgets('already maximized: left alone, and not forced later', (t) async {
    final k = Kd();
    await k.start(t);
    screen(t, k, maximized: true);
    await t.runAsync(kdGrowWindowOnce);
    screen(t, k);
    await t.runAsync(kdGrowWindowOnce);
    expect(times(k), 0);
    await k.stop(t);
  });

  testWidgets('customer edition: the small window is not touched', (t) async {
    final k = Kd();
    k.e.on['isIncomingOnly'] = (_) => true;
    await k.start(t);
    screen(t, k);
    await t.runAsync(kdGrowWindowOnce);
    expect(times(k), 0);
    await k.stop(t);
  });

  void shot(String name, Future<void> Function(WidgetTester t, Kd k) go) => testWidgets('dark, full screen: $name', (t) async {
        final k = Kd();
        await k.start(t, dark: true, size: const Size(1920, 1040), dpr: 1);
        await go(t, k);
        debugDisableShadows = false;
        t.binding.reassembleApplication();
        await k.settle(t);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/def_$name.png'));
        debugDisableShadows = true;
        await k.stop(t);
      });
  shot('home', (t, k) async {});
  shot('general', (t, k) async {
    DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.general);
    await k.settle(t);
  });
  shot('safety', (t, k) async {
    DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.safety);
    await k.settle(t);
  });
}
