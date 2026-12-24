// Runs the program's real main page (DesktopTabPage) over the stand-in engine, with made-up devices only.
import 'dart:convert';
import 'dart:io';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'kd_fake_engine.dart';

const names = ['جهاز الإدارة', 'كاشير 01', 'مكتب المحاسبة', 'كاشير 02', 'جهاز المستودع'];
const ids = ['987654321', '456789123', '321987654', '654321987', '789123456'];

Map<String, dynamic> peer(int i) => i < 5
    ? {'id': ids[i], 'alias': names[i], 'hostname': 'PC-${i + 1}', 'username': 'user', 'platform': 'Windows', 'tags': []}
    : {'id': '${200000000 + i}', 'alias': '', 'hostname': 'TEST-$i', 'username': '', 'platform': i.isEven ? 'Windows' : 'Linux', 'tags': []};

class Kd {
  final FakeEngine e = FakeEngine();
  final Map<String, String> local = {}, flutterLocal = {}, options = {};
  final Map<String, Map<String, String>> peerFlutter = {};
  List<String> favs = [ids[0], ids[1]];
  List<Map<String, dynamic>> recent;
  Set<String> online;
  int status = 1;
  String? clipboard;
  void Function()? _free;
  final List<(int, String, dynamic)> windows = []; // messages that open session windows
  final List<String> windowCalls = [];
  final List<(String, dynamic)> between = []; // messages between the program's windows
  int sounds = 0;

  static final Map<String, dynamic> _ar = jsonDecode(File('test/kd_ar.json').readAsStringSync());
  static Map<String, dynamic> get arabic => _ar;

  Kd({int count = 5, Set<String>? online, this.status = 1})
      : recent = [for (var i = 0; i < count; i++) peer(i)],
        online = online ?? {ids[0], ids[1], ids[3]} {
    final now = DateTime.now().millisecondsSinceEpoch;
    const min = 60000;
    final ago = [5000, 5 * min + 5000, 26 * 60 * min, 60 * min + 5000, 26 * 60 * min];
    for (var i = 0; i < 5; i++) {
      peerFlutter[ids[i]] = {'kd-last': '${now - ago[i]}'};
    }
    final on = e.on;
    on['translate'] = (a) => local['lang'] == 'en' ? a['name'] : (_ar[a['name']] ?? a['name']);
    on['mainGetLocalOption'] = (a) => local[a['key']] ?? '';
    on['mainSetLocalOption'] = (a) {
      local[a['key']] = a['value'];
      return Future<void>.value();
    };
    on['getLocalFlutterOption'] = (a) => flutterLocal[a['k']] ?? '';
    on['setLocalFlutterOption'] = (a) {
      flutterLocal[a['k']] = a['v'];
      return Future<void>.value();
    };
    on['mainGetOption'] = (a) => Future.value(options[a['key']] ?? '');
    on['mainGetOptionSync'] = (a) => options[a['key']] ?? '';
    on['mainSetOption'] = (a) {
      options[a['key']] = a['value'];
      return Future<void>.value();
    };
    on['mainIsInstalled'] = (_) => true;
    on['mainIsInstalledDaemon'] = (_) => true;
    on['mainIsProcessTrusted'] = (_) => true;
    on['mainGetMyId'] = (_) => Future.value('123456789');
    on['mainGetConnectStatus'] = (_) => Future.value('{"status_num":$status,"video_conn_count":0}');
    on['mainGetFav'] = (_) => Future.value(List<String>.from(favs));
    on['mainStoreFav'] = (a) {
      favs = List<String>.from(a['favs']);
      return Future<void>.value();
    };
    on['mainGetPeerFlutterOptionSync'] = (a) => peerFlutter[a['id']]?[a['k']] ?? '';
    on['getDoubleClickTime'] = (_) => 500;
    on['mainHandleRelayId'] = (a) => Future<String>.value(a['id']);
    on['mainGetLangs'] = (_) => Future.value('[["ar","العربية"],["en","English"]]');
    on['mainPeerHasPassword'] = (_) => Future.value(false);
    on['mainGetAppNameSync'] = (_) => 'KayanDesk';
    on['mainLoadRecentPeers'] = (_) => send(LoadEvent.recent, recent);
    on['mainLoadFavPeers'] = (_) => send(LoadEvent.favorite, recent.where((p) => favs.contains(p['id'])).toList());
    on['mainLoadLanPeers'] = (_) => send(LoadEvent.lan, const []);
    on['queryOnlines'] = (a) => answer(List<String>.from(a['ids']));
  }

  Future<void> send(String event, List<Map<String, dynamic>> peers) =>
      Future.microtask(() => platformFFI.tryHandle({'name': event, 'peers': jsonEncode(peers)}));
  Future<void> answer(List<String> q) => Future.microtask(() => platformFFI.tryHandle({
        'name': 'callback_query_onlines',
        'onlines': q.where(online.contains).join(','),
        'offlines': q.where((x) => !online.contains(x)).join(',')
      }));

  Future<void> start(WidgetTester t, {Size size = const Size(1560, 1080), double dpr = 1.5, bool dark = false, double textScale = 1, bool classic = false, String password = 'demo26'}) async {
    isTest = true;
    desktopType = null; // the main type starts endless timers in the models: set after they are built
    if (classic) local[kKdClassicUi] = 'Y';
    if (dark) local['theme'] = 'dark';
    kdResetUiCache();
    kdTop.value = 0;
    kdNextVersion.value = '';
    kdStatusKnown.clear();
    kdLastCache.clear();
    kdLoaded.clear();
    peerSearchText.value = '';
    peerSearchTextController.clear();
    peerCardUiType.value = PeerUiType.grid;
    stateGlobal.svcStatus.value = SvcStatus.notReady;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    final m = t.binding.defaultBinaryMessenger;
    for (final c in ['window_manager', 'flutter/windowsize', 'org.rustdesk.rustdesk/host', 'com.llfbandit.app_links/messages', 'mChannel', 'texture_rgba_renderer']) {
      m.setMockMethodCallHandler(MethodChannel(c), (call) async {
        windowCalls.add(call.method);
        if (call.method.startsWith('is')) return false;
        if (call.method == 'getBounds') return {'x': 0.0, 'y': 0.0, 'width': 1057.0, 'height': 661.0};
        return null;
      });
    }
    for (final c in ['uni_links/events', 'uni_links/messages']) {
      m.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
    m.setMockMethodCallHandler(const MethodChannel('mixin.one/flutter_multi_window'), (call) async {
      windows.add((windows.length, call.method, call.arguments));
      if (call.method == 'createWindow') return 1;
      if (call.method == 'getAllSubWindowIds') return <int>[];
      return null;
    });
    m.setMockMethodCallHandler(const MethodChannel('mixin.one/flutter_multi_window_channel'), (call) async {
      between.add((call.method, call.arguments['arguments']));
      if (call.method.startsWith('new_')) windows.add((windows.length, 'createWindow', call.arguments['arguments']));
      return null;
    });
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemSound.play' && '${call.arguments}'.contains('alert')) sounds++;
      if (call.method == 'Clipboard.setData') clipboard = call.arguments['text'];
      if (call.method == 'Clipboard.getData') return clipboard == null ? null : {'text': clipboard};
      if (call.method == 'Clipboard.hasStrings') return {'value': clipboard != null};
      return null;
    });
    platformFFI.setBindingForTesting(e);
    Get.reset();
    await initGlobalFFI();
    desktopType = DesktopType.main;
    // handlers are registered by name: free them for the next test's models
    final ffi = gFFI;
    _free = () {
      _free = null;
      for (final p in [ffi.recentPeersModel, ffi.favoritePeersModel, ffi.lanPeersModel]) {
        p.dispose();
      }
    };
    addTearDown(() => _free?.call());
    gFFI.serverModel.serverPasswd.text = password;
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
        // as on a real Windows PC (the test machine pretends to be a phone)
        theme: MyTheme.lightTheme.copyWith(visualDensity: VisualDensity.compact),
        darkTheme: MyTheme.darkTheme.copyWith(visualDensity: VisualDensity.compact),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: const DesktopTabPage(),
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate
        ],
        locale: kdLocale(),
        supportedLocales: const [Locale('ar'), Locale('en', 'US')],
        navigatorObservers: [BotToastNavigatorObserver()],
        builder: (context, child) {
          child = MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child ?? Container());
          return BotToastInit()(context, child);
        },
      ),
    ));
    await settle(t);
    await answer([for (final p in recent.take(1000)) p['id'] as String]);
    await settle(t);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> stop(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    _free?.call();
    await t.pump(const Duration(seconds: 6));
  }
}

bool _fonts = false;
Future<void> loadFonts() async {
  if (_fonts) return;
  _fonts = true;
  final list = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final f in list) {
    final loader = FontLoader(f['family']);
    for (final x in f['fonts']) {
      loader.addFont(rootBundle.load(x['asset']));
    }
    await loader.load();
  }
}

DesktopTabController tabs() => Get.find<DesktopTabController>();
