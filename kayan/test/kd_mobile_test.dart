// The phone's pages (connection, chat, share screen, settings) at phone sizes. The machine that tests is no phone:
// tests run with KD_ANDROID=1 over a copy whose isAndroid_ reads it (see ~/kd-ui-run/mobile.sh).
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/pages/server_page.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'kd_harness.dart';

void main() {
  final phone = Platform.environment['KD_ANDROID'] == '1';
  setUpAll(loadFonts);

  Future<Kd> open(WidgetTester t, {required bool dark, bool en = false, Size size = const Size(390, 844), double textScale = 1}) async {
    final k = Kd();
    if (en) k.local['lang'] = 'en';
    k.local['theme'] = dark ? 'dark' : 'light';
    k.e.on['isCustomClient'] = (_) => true;
    k.e.on['mainGetBuildinOption'] = (a) => const {'hide-server-settings', 'hide-proxy-settings', 'hide-websocket-settings', 'hide-network-settings'}.contains(a['key']) ? 'Y' : '';
    isTest = true;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    for (final c in ['mChannel', 'com.llfbandit.app_links/messages']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (call) async => call.method.startsWith('check') || call.method.startsWith('get') ? false : null);
    }
    for (final c in ['uni_links/events', 'uni_links/messages']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    platformFFI.setBindingForTesting(k.e);
    Get.reset();
    await initGlobalFFI();
    final ffi = gFFI;
    addTearDown(() {
      for (final p in [ffi.recentPeersModel, ffi.favoritePeersModel, ffi.lanPeersModel]) {
        p.dispose();
      }
    });
    stateGlobal.isPortrait.value = true; // the phone upright, as the app itself finds out
    gFFI.serverModel.serverPasswd.text = 'demo26';
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: gFFI.ffiModel),
        ChangeNotifierProvider.value(value: gFFI.imageModel),
        ChangeNotifierProvider.value(value: gFFI.cursorModel),
        ChangeNotifierProvider.value(value: gFFI.canvasModel),
        ChangeNotifierProvider.value(value: gFFI.peerTabModel),
      ],
      child: GetMaterialApp(
        navigatorKey: globalKey,
        debugShowCheckedModeBanner: false,
        theme: MyTheme.lightTheme,
        darkTheme: MyTheme.darkTheme,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: HomePage(),
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        locale: kdLocale(),
        supportedLocales: const [Locale('ar'), Locale('en', 'US')],
        navigatorObservers: [BotToastNavigatorObserver()],
        builder: (context, child) => BotToastInit()(context,
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child ?? Container())),
      ),
    ));
    await k.settle(t);
    return k;
  }

  Future<void> page(WidgetTester t, Kd k, int i) async {
    (navigationBarKey.currentWidget as BottomNavigationBar).onTap!(i);
    await k.settle(t);
  }

  for (final (name, dark, en, size, scale) in [
    ('dark', true, false, const Size(390, 844), 1.0),
    ('light', false, false, const Size(390, 844), 1.0),
    ('small-en', true, true, const Size(320, 568), 1.0),
    ('large-text', true, false, const Size(360, 740), 1.3),
  ]) {
    testWidgets('every page, $name', skip: !phone, (t) async {
      final k = await open(t, dark: dark, en: en, size: size, textScale: scale);
      expect((navigationBarKey.currentWidget as BottomNavigationBar).items.length, 4);
      for (final (i, p) in ['connect', 'chat', 'share', 'settings'].indexed) {
        await page(t, k, i);
        expect(find.textContaining('RustDesk'), findsNothing, reason: '$p shows the old name');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('mobile/$name-$p.png'));
      }
      await t.drag(find.byType(Scrollable).last, const Offset(0, -4000));
      await k.settle(t);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('mobile/$name-about.png'));
      await k.stop(t);
    });
  }

  testWidgets('the warning before the first share', skip: !phone, (t) async {
    final k = await open(t, dark: true);
    await page(t, k, 2);
    showScamWarning(t.element(find.byType(ServerPage)), gFFI.serverModel);
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('mobile/warning.png'));
    await k.stop(t);
  });
}
