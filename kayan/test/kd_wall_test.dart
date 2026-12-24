// The monitoring room: live screens of several devices on the real page, over the stand-in engine. Made-up devices only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/main.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

import 'kd_harness.dart';

/// Sessions of the stand-in engine, with the settings it would save per device.
class Eng {
  final Kd k;
  final Map<String, StreamController<EventToUI>> out = {}; // by session
  final Map<String, String> idOf = {};
  final Map<String, Map<String, String>> saved = {}; // by device
  final Map<String, Set<String>> toggles = {};
  final List<String> log = [];
  Eng(this.k) {
    final on = k.e.on;
    String sid(a) => '${a['sessionId']}';
    Map<String, String> conf(a) => saved.putIfAbsent(idOf[sid(a)]!, () => {'q': 'best', 'f': '24'});
    on['sessionAddSync'] = (a) {
      idOf[sid(a)] = a['id'];
      log.add('add ${a['id']}');
      return '';
    };
    on['sessionStart'] = (a) {
      log.add('start ${a['id']} ${(toggles[a['id']] ?? {}).toList()..sort()}');
      return (out[sid(a)] = StreamController<EventToUI>()).stream;
    };
    on['sessionClose'] = (a) {
      log.add('close ${idOf[sid(a)]}');
      idOf.remove(sid(a));
      return Future<void>.value();
    };
    on['peerGetSessionsCount'] =
        (a) => a['connType'] == 0 ? idOf.values.where((x) => x == a['id']).length + (elsewhere.contains(a['id']) ? 1 : 0) : 0;
    on['sessionGetToggleOptionSync'] = (a) => toggles[idOf[sid(a)]]?.contains(a['arg']) ?? false;
    on['sessionToggleOption'] = (a) {
      final s = toggles.putIfAbsent(idOf[sid(a)]!, () => {});
      s.contains(a['value']) ? s.remove(a['value']) : s.add(a['value']);
      return Future<void>.value();
    };
    on['sessionSetFlutterOption'] = (a) {
      k.peerFlutter.putIfAbsent(idOf[sid(a)]!, () => {})[a['k']] = a['v'];
      return Future<void>.value();
    };
    on['sessionGetImageQuality'] = (a) => Future<String?>.value(conf(a)['q']);
    on['sessionGetOption'] = (a) => Future<String?>.value(a['arg'] == 'custom-fps' ? conf(a)['f'] : '');
    on['sessionSetImageQuality'] = (a) {
      conf(a)['q'] = a['value'];
      return Future<void>.value();
    };
    on['sessionSetCustomFps'] = (a) {
      conf(a)['f'] = '${a['fps']}';
      return Future<void>.value();
    };
    on['sessionPeerOption'] = (a) {
      if (a['name'] == 'custom-fps') conf(a)['f'] = a['value'];
      return Future<void>.value();
    };
  }
  final Set<String> elsewhere = {};

  KdWallTile tile(String id) => KdWall.one.tiles.firstWhere((t) => t.id == id);
  void say(String id, Map<String, dynamic> evt) =>
      out['${tile(id).ffi!.sessionId}']!.add(EventToUI.event(jsonEncode(evt)));
  void box(String id, String type, String title, String text) =>
      say(id, {'name': 'msgbox', 'type': type, 'title': title, 'text': text, 'link': '', 'hasRetry': 'false'});

  Future<void> live(WidgetTester t, String id, int seed) async {
    say(id, {
      'name': 'peer_info', 'version': '1.5.5', 'username': 'u', 'hostname': 'PC', 'platform': 'Windows', 'sas_enabled': 'false',
      'current_display': '0', 'features': '{}', 'resolutions': '{"resolutions":[]}', 'platform_additions': '',
      'displays': jsonEncode([{'x': 0, 'y': 0, 'width': 1920, 'height': 1080, 'cursor_embedded': 0, 'original_width': 1920, 'original_height': 1080, 'scaled_width': 1920}]),
    });
    say(id, {'name': 'cursor_position', 'x': '900', 'y': '500'});
    await k.settle(t);
    final f = tile(id).ffi!;
    await t.runAsync(() async {
      await f.imageModel.update(await picture(seed));
      await f.onEvent2UIRgba();
    });
    say(id, {'name': 'cursor_position', 'x': '900', 'y': '500'});
    await k.settle(t);
  }
}

// a made-up desktop: a window with a few rows
Future<ui.Image> picture(int seed) {
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  final hue = HSLColor.fromAHSL(1, (seed * 67) % 360, .45, .42).toColor();
  c.drawRect(const Rect.fromLTWH(0, 0, 480, 270), Paint()..color = hue);
  c.drawRect(Rect.fromLTWH(40.0 + seed * 12, 30, 330, 190), Paint()..color = Colors.white);
  c.drawRect(Rect.fromLTWH(40.0 + seed * 12, 30, 330, 18), Paint()..color = const Color(0xFF552966));
  for (var i = 0; i < 6; i++) {
    c.drawRect(Rect.fromLTWH(54.0 + seed * 12, 62.0 + i * 24, 120.0 + (i * 53 + seed * 31) % 170, 9), Paint()..color = const Color(0xFFCBB8D0));
  }
  c.drawRect(const Rect.fromLTWH(0, 256, 480, 14), Paint()..color = const Color(0xFF20202A));
  return r.endRecording().toImage(480, 270);
}

void main() {
  setUpAll(loadFonts);
  void wall(String name, Future<void> Function(WidgetTester t, Kd k, Eng e) run, {List<String> on = const []}) =>
      testWidgets(name, (t) async {
        KdWall.reset();
        final k = Kd();
        final e = Eng(k);
        if (on.isNotEmpty) k.local[kKdWall] = jsonEncode(on);
        await run(t, k, e);
        await k.stop(t);
        await k.settle(t);
        KdWall.reset();
        await t.pump(const Duration(seconds: 61));
      });
  Future<void> room(WidgetTester t, Kd k) async {
    await t.tap(find.text('غرفة المتابعة'));
    await k.settle(t);
  }

  wall('empty room explains itself, adding devices starts their screens and is remembered', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    expect(find.textContaining('أضف الأجهزة التي تريد'), findsOneWidget);
    expect(e.log, isEmpty);
    await t.tap(find.text('إضافة أجهزة').first);
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-add.png'));
    await t.tap(find.byType(FilterChip).at(0));
    await t.tap(find.byType(FilterChip).at(1));
    await t.enterText(find.byType(TextField).last, '555 666 777');
    await k.settle(t);
    await t.tap(find.text('إضافة (3)'));
    await k.settle(t);
    expect(jsonDecode(k.local[kKdWall]!).toSet(), {ids[0], ids[1], '555666777'});
    expect(e.log.where((x) => x.startsWith('start')).length, 3);
    // every one of them began as view only and without sound
    for (final x in e.log.where((x) => x.startsWith('start'))) {
      expect(x, contains('[disable-audio, view-only]'));
    }
  });

  wall('live pictures side by side, enlarge and back', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    for (var i = 0; i < 4; i++) {
      await e.live(t, ids[i], i);
    }
    e.box(ids[4], 'input-password', 'Password Required', '');
    e.box('555666777', 'error', 'Connection Error', 'Remote desktop is offline');
    await k.settle(t);
    expect(find.text('مباشر الآن: 4 من 6'), findsOneWidget);
    expect(find.byType(RawImage), findsNWidgets(4));
    expect(e.saved[ids[0]], {'q': 'low', 'f': '5'});
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-six.png'));
    await t.tap(find.byType(KdWallPicture).first, warnIfMissed: false);
    await k.settle(t);
    expect(find.byType(KdWallScreen), findsOneWidget);
    expect(e.saved[ids[0]], {'q': 'balanced', 'f': '15'});
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-big.png'));
    await t.tap(find.text('كل الشاشات'));
    await k.settle(t);
    expect(find.byType(KdWallScreen), findsNWidgets(6));
    expect(e.saved[ids[0]], {'q': 'low', 'f': '5'});
    // no window, no input, no clipboard from here
    expect(k.windows, isEmpty);
    expect(k.e.calls.map((c) => c.$1).where((c) => c == 'sessionSendMouse' || c == 'sessionInputKey' || c == 'sessionHandleFlutterKeyEvent'), isEmpty);
  }, on: [...ids, '555666777']);

  wall('password is asked in the tile, remembered, and a wrong one is said', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    e.box(ids[0], 'input-password', 'Password Required', '');
    await k.settle(t);
    await t.tap(find.text('كلمة السر'));
    await k.settle(t);
    await t.enterText(find.byType(TextField).last, 'secret-1');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-password.png'));
    await t.tap(find.text(translate('OK')));
    await k.settle(t);
    final l = k.e.of('sessionLogin').single;
    expect([l['password'], l['remember']], ['secret-1', true]);
    e.box(ids[0], 're-input-password', 'Wrong Password', '');
    await k.settle(t);
    expect(find.text('كلمة السر غير صحيحة.'), findsOneWidget);
    // it never tries again by itself after asking a person
    e.box(ids[0], 'error', 'Connection Error', 'Timeout');
    await k.settle(t);
    await t.pump(const Duration(seconds: 90));
    expect(k.e.of('sessionReconnect'), isEmpty);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  }, on: [ids[0]]);

  wall('a lost device is tried again by itself, a refusal is not', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await e.live(t, ids[0], 0);
    e.box(ids[0], 'error', 'Connection Error', 'Reset by the peer');
    e.box(ids[1], 'error', 'Connection Error', 'Closed manually by the peer');
    await k.settle(t);
    await t.pump(const Duration(seconds: 6));
    expect(k.e.of('sessionReconnect').length, 1);
    expect(find.text('أُغلقت المشاهدة من الجهاز نفسه.'), findsOneWidget);
    await e.live(t, ids[0], 0);
    expect(e.tile(ids[0]).state, KdWallState.live);
  }, on: [ids[0], ids[1]]);

  wall('control takes the screen over with the user\'s own settings, and it returns afterwards', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await e.live(t, ids[0], 0);
    await t.tap(find.bySemanticsLabel('فتح للتحكم: ${names[0]}'));
    await k.settle(t);
    expect(e.log.last, 'close ${ids[0]}');
    expect(e.saved[ids[0]], {'q': 'best', 'f': '24'});
    expect(e.toggles[ids[0]], {'view-only'}); // the mark turns it off when the control session starts
    expect(k.peerFlutter[ids[0]]!['kd-view-once'], 'Y');
    expect(k.windows.where((w) => w.$2 == 'createWindow').length, 1);
    e.elsewhere.add(ids[0]);
    await t.pump(const Duration(seconds: 3));
    expect(e.tile(ids[0]).state, KdWallState.busy);
    e.elsewhere.clear();
    await t.pump(const Duration(seconds: 3));
    await k.settle(t);
    expect(e.log.last, startsWith('start ${ids[0]}'));
  }, on: [ids[0]]);

  wall('leaving the page or hiding the window stops the screens after half a minute', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await e.live(t, ids[0], 0);
    await t.tap(find.text('الاتصال'));
    await k.settle(t);
    await t.pump(const Duration(seconds: 20));
    expect(KdWall.one.running, true);
    await t.pump(const Duration(seconds: 12));
    await k.settle(t);
    expect(KdWall.one.running, false);
    expect(e.idOf, isEmpty);
    expect(e.saved[ids[0]], {'q': 'best', 'f': '24'});
    await room(t, k);
    expect(KdWall.one.running, true);
    for (final l in windowManager.listeners) {
      l.onWindowMinimize();
    }
    await t.pump(const Duration(seconds: 31));
    await k.settle(t);
    expect(e.idOf, isEmpty);
  }, on: [ids[0]]);

  wall('full screen hides the bar and Esc brings it back', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await t.tap(find.bySemanticsLabel('ملء الشاشة'));
    await k.settle(t);
    expect(find.byType(KdTopBar), findsNothing);
    expect(k.windowCalls, contains('setFullScreen'));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-full.png'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await k.settle(t);
    expect(find.byType(KdTopBar), findsOneWidget);
  }, on: ids);

  wall('screens at a time: only the shown ones stream, pages turn, the choice is remembered', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    Set<String> streaming() => e.idOf.values.toSet();
    String at(int i) => '${300000000 + i}';
    expect(streaming().length, 11);
    await t.tap(find.text('4'));
    await k.settle(t);
    expect(k.local[kKdWallPer], '4');
    expect(find.byType(KdWallScreen), findsNWidgets(4));
    expect(streaming(), {for (var i = 0; i < 4; i++) at(i)});
    expect(find.text('1 / 3'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-per4.png'));
    await t.tap(find.bySemanticsLabel('الشاشات التالية'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown); // quickly past the second page
    await k.settle(t);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(streaming(), {for (var i = 8; i < 11; i++) at(i)});
    await t.tap(find.text('1'));
    await k.settle(t);
    expect(streaming(), {at(8)});
    await t.tap(find.text('الكل'));
    await k.settle(t);
    expect(streaming().length, 11);
    expect(find.bySemanticsLabel('الشاشات التالية'), findsNothing);
  }, on: [for (var i = 0; i < 11; i++) '${300000000 + i}']);

  for (final w in [960.0, 1200.0]) {
    wall('narrow window $w keeps every button', (t, k, e) async {
      k.local[kKdWallPer] = '4';
      await k.start(t, size: Size(w, 900), dpr: 1.5);
      kdTop.value = 2;
      await k.settle(t);
      expect(t.takeException(), isNull);
      expect(find.bySemanticsLabel('إيقاف البث'), findsOneWidget);
      expect(find.text('الكل'), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-w${w.toInt()}.png'));
    }, on: [for (var i = 0; i < 11; i++) '${300000000 + i}']);
  }

  wall('green streams, orange is online without a picture, grey is not online', (t, k, e) async {
    await k.start(t); // the first, second and fourth devices are online
    await room(t, k);
    await e.live(t, ids[0], 0);
    expect(e.tile(ids[0]).light, KdWallLight.live);
    expect(e.tile(ids[1]).light, KdWallLight.ready);
    expect(e.tile(ids[2]).light, KdWallLight.away);
    e.box(ids[2], 'input-password', 'Password Required', ''); // it answered, so it is reachable
    await k.settle(t);
    expect(e.tile(ids[2]).light, KdWallLight.ready);
    k.online.add(ids[4]);
    await t.pump(const Duration(seconds: 16));
    await k.settle(t);
    expect(e.tile(ids[4]).light, KdWallLight.ready);
    expect(find.byTooltip('${formatID(ids[4])}\nمتصل بالإنترنت، ولا يُعرض بثه'), findsOneWidget);
  }, on: ids);

  Set<String> streaming(Eng e) => e.idOf.values.toSet();

  wall('groups: a part of the room at a time, remembered, changed and deleted', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await t.tap(find.text('كل الأجهزة'));
    await k.settle(t);
    await t.tap(find.text('مجموعة جديدة…'));
    await k.settle(t);
    await t.enterText(find.byType(TextField).last, 'الكاشيرات');
    await t.tap(find.widgetWithText(FilterChip, names[1]));
    await t.tap(find.widgetWithText(FilterChip, names[3]));
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-group-new.png'));
    await t.tap(find.text('حفظ'));
    await k.settle(t);
    expect(streaming(e), {ids[1], ids[3]});
    expect(k.local[kKdWallGroup], 'الكاشيرات');
    await t.tap(find.text('الكاشيرات'));
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-groups.png'));
    // the program opened again: same group
    await t.tapAt(const Offset(20, 600));
    await k.settle(t);
    KdWall.one.load();
    expect(KdWall.one.scope.map((x) => x.id), [ids[1], ids[3]]);
    // a removed device leaves its groups too, and deleting a group keeps the devices
    KdWall.one.remove(ids[1]);
    expect(KdWall.one.current!.ids, {ids[3]});
    KdWall.one.dropGroup(KdWall.one.current!);
    await k.settle(t);
    expect(KdWall.one.group, '');
    expect(KdWall.one.tiles.length, 4);
    expect(jsonDecode(k.local[kKdWallGroups]!), isEmpty);
  }, on: ids);

  wall('pages turn by themselves, without asking a device\'s owner again', (t, k, e) async {
    k.local[kKdWallPer] = '1';
    await k.start(t);
    await room(t, k);
    await t.tap(find.bySemanticsLabel('خيارات الغرفة'));
    await k.settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-options.png'));
    await t.tap(find.text('10'));
    await k.settle(t);
    expect(k.local[kKdWallAuto], '10');
    e.box(ids[0], 'wait-remote-accept-nook', '', '');
    await t.pump(const Duration(seconds: 10));
    await k.settle(t);
    expect(streaming(e), {ids[1]});
    // an enlarged screen stays; it goes on afterwards
    await e.live(t, ids[1], 1);
    KdWall.one.enlarge(ids[1]);
    await t.pump(const Duration(seconds: 25));
    expect(KdWall.one.page, 1);
    KdWall.one.enlarge(null);
    await t.pump(const Duration(seconds: 10));
    await k.settle(t);
    expect(KdWall.one.page, 0);
    expect(streaming(e), isEmpty);
    expect(find.textContaining('يحتاج كلمة سر أو قبولاً'), findsOneWidget);
    await t.tap(find.text('اتصال').last);
    await k.settle(t);
    expect(streaming(e), {ids[0]});
    await t.tap(find.bySemanticsLabel(RegExp('إيقاف التنقل التلقائي')));
    await t.pump(const Duration(seconds: 30));
    expect(KdWall.one.page, 0);
    expect(KdWall.one.auto, 0);
  }, on: [ids[0], ids[1]]);

  wall('a lost device flashes, says since when, sounds if wanted, and is found from another page', (t, k, e) async {
    k.local[kKdWallSound] = 'Y';
    await k.start(t);
    await room(t, k);
    await e.live(t, ids[0], 0);
    await e.live(t, ids[1], 1);
    // a short break is no alarm
    e.box(ids[0], 'error', 'Connection Error', 'Reset by the peer');
    await t.pump(const Duration(seconds: 6));
    await e.live(t, ids[0], 0);
    await t.pump(const Duration(seconds: 12));
    expect([e.tile(ids[0]).alarm, k.sounds], [false, 0]);
    // a long one is
    e.box(ids[1], 'error', 'Connection Error', 'Reset by the peer');
    await t.pump(const Duration(seconds: 11));
    await k.settle(t);
    expect([e.tile(ids[1]).alarm, k.sounds], [true, 1]);
    expect(find.text('انقطع: 1'), findsOneWidget);
    expect(find.textContaining('انقطع الآن'), findsOneWidget);
    await t.pump(const Duration(seconds: 9)); // the flashing ends, the frame stays
    await t.pump(const Duration(seconds: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-lost.png'));
    // from another page
    KdWall.one.setPer(1);
    await k.settle(t);
    k.online.remove(ids[3]);
    await t.pump(const Duration(seconds: 16));
    await k.settle(t);
    expect(e.tile(ids[3]).alarm, true);
    await t.tap(find.byTooltip('انقطع: 1'));
    await k.settle(t);
    expect(KdWall.one.shown.single.alarm, true);
    // back online: the alarm ends
    k.online.add(ids[3]);
    await t.pump(const Duration(seconds: 16));
    await k.settle(t);
    expect(e.tile(ids[3]).alarm, false);
    // leaving and coming back does not sound for what happened meanwhile
    final s = k.sounds;
    kdTop.value = 0;
    await t.pump(const Duration(seconds: 31));
    k.online.remove(ids[3]);
    kdTop.value = 2;
    await k.settle(t);
    expect(k.sounds, s);
  }, on: ids);

  wall('drag a screen onto another place', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    final a = t.getCenter(find.byKey(ValueKey(ids[0]))), b = t.getCenter(find.byKey(ValueKey(ids[4])));
    final g = await t.startGesture(a, kind: ui.PointerDeviceKind.mouse);
    await g.moveBy(const Offset(30, 10));
    await t.pump();
    await g.moveTo(b);
    await t.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-drag.png'));
    await g.up();
    await k.settle(t);
    expect(jsonDecode(k.local[kKdWall]!), [ids[1], ids[2], ids[3], ids[4], ids[0]]);
    expect(e.log.where((x) => x.startsWith('close')), isEmpty); // the streams go on
  }, on: ids);

  wall('saves a picture named after the device, or says why not', (t, k, e) async {
    final dir = Directory.systemTemp.createTempSync('kdwall');
    KdWall.picturesFolder = dir.path;
    var can = 'false';
    String? action;
    k.e.on['sessionGetCommonSync'] = (a) => can;
    k.e.on['sessionTakeScreenshot'] = (a) {
      Future.microtask(() => e.say(ids[0], {'name': 'screenshot', 'msg': ''}));
      return Future<void>.value();
    };
    k.e.on['sessionHandleScreenshot'] = (a) {
      action = a['action'];
      return Future<String>.value('');
    };
    await k.start(t);
    await room(t, k);
    await e.live(t, ids[0], 0);
    await t.tap(find.bySemanticsLabel('حفظ صورة: ${names[0]}'));
    await k.settle(t);
    expect(find.textContaining('حدّث KAYAN DESK'), findsOneWidget);
    expect(action, isNull);
    can = 'true';
    await t.pump(const Duration(seconds: 6));
    await t.tap(find.bySemanticsLabel('حفظ صورة: ${names[0]}'));
    await k.settle(t);
    expect(action, matches(RegExp('^0:.*KAYAN DESK.${names[0]} ' r'\d{4}-\d\d-\d\d \d\d-\d\d-\d\d\.png$')));
    expect(find.textContaining('حُفظت الصورة'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    KdWall.picturesFolder = null;
    dir.deleteSync(recursive: true);
  }, on: [ids[0]]);

  wall('own window: the page hands the room over, answers it, and takes it back', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    expect(streaming(e).length, 2);
    await t.tap(find.bySemanticsLabel('فتح في نافذة مستقلة'));
    await k.settle(t);
    final made = jsonDecode(k.windows.firstWhere((w) => w.$2 == 'createWindow').$3);
    expect(made['type'], WindowType.KdWall.index);
    expect(made['names'][ids[1]], names[1]);
    expect(streaming(e), isEmpty); // the other window streams now, not both
    expect(find.textContaining('مفتوحة في نافذتها المستقلة'), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-away.png'));
    await KdWall.one.fromWindow('kd_wall_ask', jsonEncode([ids[0]]));
    await k.settle(t);
    expect(k.between.where((m) => m.$1 == 'kd_wall_online').last.$2, contains(ids[0]));
    // control from anywhere first asks the room's window to step aside
    await KdWall.yieldTo(ids[0]);
    expect(k.between.last, ('kd_wall_yield', ids[0]));
    await t.tap(find.text('إعادتها إلى هنا'));
    await k.settle(t);
    expect(k.between.last.$1, 'kd_wall_hide');
    k.local[kKdWall] = jsonEncode([ids[1]]); // changed over there
    await KdWall.one.fromWindow('kd_wall_closed', '');
    await k.settle(t);
    expect(streaming(e), {ids[1]});
  }, on: [ids[0], ids[1]]);

  wall('own window: streams, knows the names, and stops when closed', (t, k, e) async {
    await k.start(t);
    await t.pumpWidget(const SizedBox());
    KdWall.reset();
    kWindowType = WindowType.KdWall;
    kWindowId = 1;
    addTearDown(() {
      kWindowType = null;
      kWindowId = null;
      kdWallNames = {};
    });
    await t.pumpWidget(GetMaterialApp(
        navigatorKey: globalKey,
        debugShowCheckedModeBanner: false,
        theme: MyTheme.lightTheme,
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: KdWallWindow(params: const {'names': {'700000001': 'فرع العليا'}})));
    await k.settle(t);
    expect(streaming(e), {ids[0], '700000001'});
    expect(find.text('فرع العليا'), findsOneWidget);
    expect(k.between.where((m) => m.$1 == 'kd_wall_ask').last.$2, jsonEncode([ids[0], '700000001']));
    await e.live(t, ids[0], 0);
    await expectLater(find.byType(KdWallWindow), matchesGoldenFile('shots/wall-window.png'));
    await t.tap(find.bySemanticsLabel('إغلاق'));
    await k.settle(t);
    expect(streaming(e), isEmpty);
    expect(k.between.map((m) => m.$1), containsAll(['kd_wall_closed', kWindowEventHide]));
    kWindowType = null;
  }, on: [ids[0], '700000001']);

  wall('stop, and remove a device', (t, k, e) async {
    await k.start(t);
    await room(t, k);
    await t.tap(find.text('إيقاف البث'));
    await k.settle(t);
    expect(e.idOf, isEmpty);
    expect(find.text('البث متوقف'), findsNWidgets(2));
    await t.tap(find.bySemanticsLabel('إزالة من الغرفة: ${names[0]}'));
    await k.settle(t);
    expect(jsonDecode(k.local[kKdWall]!), [ids[1]]);
    expect(find.byType(KdWallScreen), findsOneWidget);
  }, on: [ids[0], ids[1]]);

  for (final (n, w, h, dpr, dark, lang) in [
    (16, 1560.0, 1080.0, 1.5, false, 'ar'),
    (9, 2880.0, 1620.0, 1.5, true, 'ar'),
    (4, 1200.0, 900.0, 1.5, false, 'en'),
  ]) {
    wall('$n screens fit at ${w}x$h $lang', (t, k, e) async {
      if (lang == 'en') k.local['lang'] = 'en';
      await k.start(t, size: Size(w, h), dpr: dpr, dark: dark);
      kdTop.value = 2;
      await k.settle(t);
      expect(find.byType(KdWallScreen), findsNWidgets(n));
      expect(t.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wall-$n.png'));
    }, on: [for (var i = 0; i < n; i++) '${300000000 + i}']);
  }

  test('columns give the largest pictures', () {
    expect(kdWallColumns(1, const Size(1000, 550)), 1);
    expect(kdWallColumns(2, const Size(1000, 550)), 2);
    expect(kdWallColumns(4, const Size(1000, 550)), 2);
    expect(kdWallColumns(6, const Size(1040, 624)), 3);
    expect(kdWallColumns(9, const Size(1000, 550)), 3);
    expect(kdWallColumns(16, const Size(1000, 550)), 4);
  });
}
