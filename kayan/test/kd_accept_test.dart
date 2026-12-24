// Acceptance tests of the new home (UI01-UI13), on the real page over the stand-in engine. Made-up devices only.
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:uuid/uuid.dart';

import 'kd_harness.dart';

Finder label(String s) => find.bySemanticsLabel(s);
Finder tip(String s) => find.byTooltip(s);


Finder idBox() => find.descendant(
    of: find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('RawAutocomplete<')), matching: find.byType(TextField));

/// Parameters of every session window the program asked for.
List<Map<String, dynamic>> opened(Kd k) => [
      for (final w in k.windows)
        if (w.$2 == 'createWindow') jsonDecode(w.$3 is String ? w.$3 : (w.$3 as Map).values.last)
    ];

Future<void> typeId(WidgetTester t, String s) async {
  await t.showKeyboard(idBox());
  await t.enterText(idBox(), s);
  await t.pump(const Duration(milliseconds: 100));
}

Rect px(WidgetTester t, Finder f) {
  final r = t.getRect(f);
  return Rect.fromLTRB(r.left * 1.5, r.top * 1.5, r.right * 1.5, r.bottom * 1.5);
}

void near(Rect r, double x, double y, double w, double h, String what) {
  expect([(r.left - x).abs(), (r.top - y).abs(), (r.width - w).abs(), (r.height - h).abs()].every((e) => e <= 4), true,
      reason: '$what: expected $x,$y,$w,$h got ${r.left},${r.top},${r.width},${r.height}');
}

void main() {
  setUpAll(loadFonts);
  void ui(String name, Future<void> Function(WidgetTester t, Kd k) run) => testWidgets(name, (t) async {
        final k = Kd();
        await run(t, k);
        await k.stop(t);
      });

  ui('UI01 main edges at the opening size 1040 x 720 (150 %), five full rows', (t, k) async {
    await k.start(t);
    near(px(t, find.byType(KdTopBar)), 0, 0, 1560, 81, 'top bar');
    near(px(t, find.byType(KdDeviceCard)), 953, 109, 588, 360, 'device card');
    near(px(t, find.byType(KdPanel).first), 19, 109, 917, 360, 'connect panel');
    near(px(t, find.byType(KdModeBar)), 48, 229, 860, 96, 'mode tiles');
    near(px(t, find.byType(KdConnectButton)), 48, 357, 232, 72, 'connect button');
    near(px(t, find.byType(KdPanel).at(1)), 19, 496, 1522, 507, 'devices panel');
    near(px(t, find.byType(KdListHeader)), 39, 592, 1482, 48, 'column header');
    near(px(t, find.byType(KdFooter)), 0, 1026, 1560, 54, 'footer');
    final list = px(t, find.byType(ListView).last);
    for (final n in names) {
      final r = px(t, find.text(n));
      expect(r.top > 640 && r.bottom < list.bottom, true, reason: n);
    }
  });

  ui('UI02 language, theme and tab changes keep the typed text and never connect', (t, k) async {
    await k.start(t);
    await typeId(t, '555666777');
    await t.tap(find.text('نقل الملفات'));
    await t.pump();
    await t.tap(find.text('أجهزتي'));
    await k.settle(t);
    await t.tap(find.text('غرفة المتابعة'));
    await k.settle(t);
    await t.tap(find.text('الاتصال'));
    await k.settle(t);
    expect(t.widget<TextField>(idBox()).controller!.text, '555\u00A0666\u00A0777');
    await t.tap(find.byType(KdLanguageButton));
    await k.settle(t);
    await t.tap(find.text('English').last);
    await k.settle(t);
    expect(k.local['lang'], 'en');
    expect(find.text('Remote control'), findsOneWidget);
    expect(t.widget<TextField>(idBox()).controller!.text, '555\u00A0666\u00A0777');
    expect(t.widget<KdModeBar>(find.byType(KdModeBar)).value, 2);
    MyTheme.changeDarkMode(ThemeMode.dark);
    await k.settle(t);
    expect(t.widget<TextField>(idBox()).controller!.text, '555\u00A0666\u00A0777');
    expect(opened(k), isEmpty);
  });

  ui('UI03 short, long and mixed IDs, paste, raw copy, one request per press', (t, k) async {
    await k.start(t);
    await t.tap(tip('نسخ المعرّف'));
    await t.pump();
    expect(k.clipboard, '123456789');
    for (final (text, id) in [('12345', '12345'), ('1234567890123', '1234567890123'), ('my-pc_01', 'my-pc_01'), ('192.168.0.5:21118', '192.168.0.5:21118')]) {
      k.clipboard = '  $text \n';
      await t.tap(tip('لصق المعرّف'));
      await k.settle(t);
      expect(opened(k), isEmpty, reason: 'pasting must not connect');
      expect(t.widget<TextField>(idBox()).controller!.text.replaceAll('\u00A0', ''), id);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(find.byType(KdConnectButton), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 50));
      await t.pump(const Duration(seconds: 2));
      await k.settle(t);
      expect(opened(k).map((e) => e['id']), [id], reason: 'exactly one request');
      k.windows.clear();
    }
  });

  ui('UI03c new device lists keep the typing position', (t, k) async {
    await k.start(t);
    await typeId(t, 'lhb');
    await k.send(LoadEvent.recent, []);
    await k.settle(t);
    expect(t.widget<TextField>(idBox()).controller!.selection, const TextSelection.collapsed(offset: 3));
  });

  ui('UI08 menus open beside what was pressed', (t, k) async {
    await k.start(t);
    await t.tap(tip('المزيد من طرق الاتصال'));
    await k.settle(t);
    expect((t.getRect(find.text('نفق TCP')).center.dx - t.getRect(find.byType(KdConnectButton)).center.dx).abs() < 160, true);
    await t.tapAt(const Offset(600, 640));
    await k.settle(t);
  });

  ui('UI03b an empty field only takes the focus', (t, k) async {
    await k.start(t);
    await t.tap(find.descendant(of: find.byType(KdConnectButton), matching: find.text('اتصال')));
    await k.settle(t);
    expect(opened(k), isEmpty);
    expect(t.widget<TextField>(idBox()).focusNode!.hasFocus, true);
  });

  ui('UI04 control, view only and files each open their own path', (t, k) async {
    await k.start(t);
    for (final (mode, type, view) in [('تحكم عن بعد', WindowType.RemoteDesktop, null), ('مشاهدة فقط', WindowType.RemoteDesktop, true), ('نقل الملفات', WindowType.FileTransfer, null)]) {
      await typeId(t, '555666777');
      await t.tap(find.text(mode));
      await t.pump();
      await t.tap(find.descendant(of: find.byType(KdConnectButton), matching: find.text('اتصال')));
      await t.pump(const Duration(seconds: 2));
      await k.settle(t);
      final w = opened(k).single;
      expect(w['type'], type.index, reason: mode);
      expect(w['kdViewOnly'], view, reason: mode);
      k.windows.clear();
    }
    k.e.on['peerGetSessionsCount'] = (_) => 1;
    await t.tap(find.text('مشاهدة فقط'));
    await t.tap(find.descendant(of: find.byType(KdConnectButton), matching: find.text('اتصال')));
    await t.pump(const Duration(seconds: 2));
    expect(opened(k), isEmpty, reason: 'an open control session is never handed out as view only');
  });

  group('UI04 view only is confirmed before the session starts', () {
    late Kd k;
    late bool on;
    late List<String> log;
    final sid = const Uuid().v4obj();
    Stream<EventToUI> go() {
      log.add('start');
      return const Stream.empty();
    }

    setUp(() {
      k = Kd();
      on = false;
      log = [];
      platformFFI.setBindingForTesting(k.e);
      k.e.on['sessionGetToggleOptionSync'] = (_) => on;
      k.e.on['sessionToggleOption'] = (a) async {
        await Future.delayed(const Duration(milliseconds: 5));
        on = !on;
        log.add('toggle $on');
      };
      k.e.on['sessionSetFlutterOption'] = (a) {
        (k.peerFlutter['x'] ??= {})[a['k']] = a['v'];
        return Future<void>.value();
      };
    });
    test('switched on first, then started', () async {
      await kdViewOnlyStart(FFI(sid), sid, 'x', true, go)!.drain();
      expect(log, ['toggle true', 'start']);
      expect(k.peerFlutter['x']!['kd-view-once'], 'Y');
    });
    test('the next control session gets control back', () async {
      k.peerFlutter['x'] = {'kd-view-once': 'Y'};
      on = true;
      await kdViewOnlyStart(FFI(sid), sid, 'x', false, go)!.drain();
      expect(log, ['toggle false', 'start']);
      expect(k.peerFlutter['x']!['kd-view-once'], '');
    });
    test('a view only saved by the user is left alone', () async {
      on = true;
      expect(kdViewOnlyStart(FFI(sid), sid, 'x', false, go), isNull);
      await kdViewOnlyStart(FFI(sid), sid, 'x', true, go)!.drain();
      expect(log, ['start']);
      expect(k.peerFlutter['x']?['kd-view-once'], isNull);
    });
  });

  testWidgets('UI04 if view only cannot be switched on, nothing starts', (t) async {
    final k = Kd();
    await k.start(t);
    var started = false;
    k.e.on['sessionGetToggleOptionSync'] = (_) => false;
    final sid = const Uuid().v4obj();
    await t.runAsync(() => kdViewOnlyStart(gFFI, sid, 'x', true, () {
          started = true;
          return const Stream.empty();
        })!
            .drain());
    await k.settle(t);
    expect(started, false);
    expect(find.textContaining('تعذر تفعيل وضع المشاهدة'), findsOneWidget);
    gFFI.dialogManager.dismissAll();
    await k.settle(t);
    await k.stop(t);
  });

  ui('UI05 the password is hidden, shown for 15 s, and hidden again on blur', (t, k) async {
    final sem = t.ensureSemantics();
    await k.start(t);
    final st = t.state<KdDeviceCardState>(find.byType(KdDeviceCard));
    Finder secret() => find.textContaining('demo26');
    expect(secret(), findsNothing);
    expect(find.bySemanticsLabel(RegExp('demo26')), findsNothing);
    await t.tap(tip('إظهار كلمة المرور مؤقتاً'));
    await t.pump();
    expect(secret(), findsOneWidget);
    await t.pump(const Duration(seconds: 16));
    expect(secret(), findsNothing);
    await t.tap(tip('إظهار كلمة المرور مؤقتاً'));
    await t.pump();
    st.onWindowBlur();
    await t.pump();
    expect(secret(), findsNothing);
    await t.tap(tip('إظهار كلمة المرور مؤقتاً'));
    await t.pump();
    await t.tap(find.text('أجهزتي'));
    await k.settle(t);
    await t.tap(find.text('الاتصال'));
    await k.settle(t);
    expect(secret(), findsNothing);
    await t.tap(tip('نسخ كلمة المرور'));
    await t.pump(const Duration(milliseconds: 300));
    expect(k.clipboard, 'demo26');
    expect(secret(), findsNothing, reason: 'not in the success message');
    await t.tap(tip('كلمة مرور جديدة'));
    expect(k.e.of('mainUpdateTemporaryPassword').length, 1);
    sem.dispose();
  });

  ui('UI05b approval by click shows the real state and no password', (t, k) async {
    k.options['approve-mode'] = 'click';
    await k.start(t);
    await gFFI.serverModel.updatePasswordModel();
    await k.settle(t);
    expect(find.textContaining('بموافقتك على كل طلب'), findsOneWidget);
    expect(tip('كلمة مرور جديدة'), findsNothing);
    expect(k.e.of('mainUpdateTemporaryPassword'), isEmpty);
  });

  ui('UI07 favourites, search, selection, rename, views, right click', (t, k) async {
    k.flutterLocal[kKdOnlineTop] = 'N'; // the order these steps were written for
    await k.start(t);
    // star
    await t.tap(find.descendant(of: find.byType(ListView).last, matching: tip('اضافة للمفضلة')).first, warnIfMissed: false);
    await k.settle(t);
    expect(k.favs.length, 3);
    await t.tap(find.text('المفضلة'));
    await k.settle(t);
    expect(find.text(names[2]), findsOneWidget);
    expect(find.text(names[4]), findsNothing);
    await t.tap(find.text('الجلسات الأخيرة'));
    await k.settle(t);
    // search by name and by a grouped ID
    final search = find.descendant(of: find.byType(KdSearchField), matching: find.byType(TextField));
    await t.enterText(search, 'كاشير');
    await k.settle(t);
    expect(find.text(names[1]), findsOneWidget);
    expect(find.text(names[0]), findsNothing);
    await t.enterText(search, '321 987');
    await k.settle(t);
    expect(find.text(names[2]), findsOneWidget);
    await t.enterText(search, 'لا شيء');
    await k.settle(t);
    expect(find.text('لا يوجد جهاز يطابق بحثك'), findsOneWidget);
    await t.tap(find.text('مسح البحث'));
    await k.settle(t);
    expect(find.text(names[0]), findsOneWidget);
    // right click and the dots open the same menu; rename goes to the engine
    await t.tap(find.text(names[1]), buttons: kSecondaryMouseButton);
    await k.settle(t);
    expect(find.text('اعادة تسمية'), findsOneWidget);
    await t.ensureVisible(find.text('اعادة تسمية'));
    await k.settle(t);
    await t.tap(find.text('اعادة تسمية'));
    await k.settle(t);
    await t.enterText(find.byType(TextField).last, 'كاشير تجريبي');
    await t.tap(find.text('موافق').last);
    await k.settle(t);
    expect(k.e.of('mainSetPeerAlias').single['alias'], 'كاشير تجريبي');
    // several devices
    await t.tap(tip('خيارات القائمة'));
    await k.settle(t);
    await t.tap(find.text('تحديد عدة أجهزة'));
    await k.settle(t);
    await t.tap(find.text(names[0]));
    await k.settle(t);
    await t.tap(find.text(names[3]));
    await k.settle(t);
    expect(gFFI.peerTabModel.selectedPeers.map((p) => p.id).toSet(), {ids[0], ids[3]});
    gFFI.peerTabModel.setMultiSelectionMode(false);
    await k.settle(t);
    // views are kept
    await t.tap(tip('بطاقات'));
    await k.settle(t);
    expect(k.flutterLocal[kOptionPeerCardUiType], '${PeerUiType.grid.index}');
    expect(find.text('اسم الجهاز'), findsNothing);
    expect(find.textContaining(names[0]), findsOneWidget);
    await t.tap(find.byWidgetPredicate((w) => w is KdIconButton && w.icon == KdIcons.list));
    await k.settle(t);
    expect(k.flutterLocal[kOptionPeerCardUiType], '${PeerUiType.list.index}');
    expect(find.text('اسم الجهاز'), findsOneWidget);
  });

  ui('UI07b the view, tab and stars are the same after reopening', (t, k) async {
    k.flutterLocal[kOptionPeerCardUiType] = '${PeerUiType.grid.index}';
    k.flutterLocal[kOptionPeerTabIndex] = '1';
    await k.start(t);
    expect(peerCardUiType.value, PeerUiType.grid);
    expect(gFFI.peerTabModel.currentTab, 1);
    expect(find.textContaining(names[0]), findsOneWidget);
    expect(find.textContaining(names[4]), findsNothing);
  });

  ui('UI07c the row button and a double click both connect once', (t, k) async {
    await k.start(t);
    await t.tap(find.descendant(of: find.byType(ListView).last, matching: find.text('اتصال')).first);
    await t.pump(const Duration(seconds: 1));
    await k.settle(t);
    expect(opened(k).map((e) => e['id']), [ids[0]]);
    k.windows.clear();
    await t.tap(find.text(names[2]));
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.text(names[2]));
    await t.pump(const Duration(seconds: 1));
    await k.settle(t);
    expect(opened(k).map((e) => e['id']), [ids[2]]);
  });

  List<String> texts() => find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList();
  Future<Set<String>> menuTexts(WidgetTester t, Kd k, Future<void> Function() open) async {
    final before = texts();
    await open();
    await k.settle(t);
    final after = texts();
    before.forEach(after.remove);
    return after.toSet();
  }

  testWidgets('UI08 the device menu has every entry the former design had', (t) async {
    final sets = <Set<String>>[];
    for (final classic in [true, false]) {
      final k = Kd();
      k.flutterLocal[kOptionPeerCardUiType] = '${PeerUiType.list.index}';
      await k.start(t, classic: classic);
      final m = await menuTexts(t, k, () => classic
          ? t.tap(find.byIcon(Icons.more_vert).at(2)) // the former design had the dots only
          : t.tap(find.text(names[2]), buttons: kSecondaryMouseButton));
      sets.add(m);
      await t.tapAt(const Offset(3, 300));
      await k.settle(t);
      await k.stop(t);
    }
    debugPrint('device menu: ${sets[1].join(' | ')}');
    expect(sets[0].length > 6, true, reason: '${sets[0]}');
    expect(sets[1], sets[0]);
  });

  testWidgets('UI08 the connect menu has every entry of the former arrow menu', (t) async {
    final sets = <Set<String>>[];
    for (final classic in [true, false]) {
      final k = Kd();
      await k.start(t, classic: classic);
      final m = await menuTexts(
          t, k, () => t.tap(classic ? find.byIcon(IconFont.more).first : tip('المزيد من طرق الاتصال')));
      sets.add(m);
      await t.tapAt(const Offset(3, 300));
      await k.settle(t);
      await k.stop(t);
    }
    debugPrint('connect menu: ${sets[1].join(' | ')}');
    expect(sets[0].length >= 4, true, reason: '${sets[0]}');
    expect(sets[1], sets[0]);
  });

  ui('UI08 settings open and close from the gear; the way back is there', (t, k) async {
    await k.start(t);
    await t.tap(tip('الاعدادات'));
    await k.settle(t);
    expect(find.byType(DesktopSettingPage), findsOneWidget);
    final back = find.text('التصميم السابق للشاشة الرئيسية');
    await t.scrollUntilVisible(back, 150,
        scrollable: find.descendant(of: find.byType(DesktopSettingPage), matching: find.byType(Scrollable)).last);
    await t.ensureVisible(back);
    await k.settle(t);
    await t.tap(back);
    await k.settle(t);
    expect(k.local[kKdClassicUi], 'Y');
    expect(find.byType(KdTopBar), findsNothing);
    await t.tap(back);
    await k.settle(t);
    expect(k.local[kKdClassicUi], isNot('Y'));
    expect(find.byType(KdTopBar), findsOneWidget);
    await t.tap(find.text('الاتصال').first);
    await k.settle(t);
    await t.tap(tip('الاعدادات'));
    await k.settle(t);
    await t.tap(tip('إغلاق الإعدادات'));
    await k.settle(t);
    expect(find.byType(DesktopSettingPage), findsNothing);
    await t.tap(find.text('تحقق من هوية المتصل قبل منح الإذن'));
    await k.settle(t);
    expect(find.text('حماية هذا الجهاز'), findsOneWidget);
    gFFI.dialogManager.dismissAll();
    await k.settle(t);
  });

  ui('UI09 support and monitoring say what they are and send nothing', (t, k) async {
    await k.start(t);
    final n = k.e.calls.length;
    await t.tap(find.text('طلب دعم كيان'));
    await k.settle(t);
    await t.enterText(find.byType(TextField).at(find.byType(TextField).evaluate().length - 2), 'فرع تجريبي');
    await t.pump();
    await t.tap(find.text('نسخ الطلب'));
    await k.settle(t);
    expect(k.clipboard, contains('فرع تجريبي'));
    expect(k.clipboard, isNot(contains('demo26')));
    expect(k.clipboard, isNot(contains('123456789')));
    expect(find.textContaining('لا يُرسل البرنامج'), findsOneWidget);
    gFFI.dialogManager.dismissAll();
    await k.settle(t);
    await t.tap(find.text('غرفة المتابعة'));
    await k.settle(t);
    expect(find.textContaining('أضف الأجهزة التي تريد مشاهدة'), findsOneWidget); // empty: nothing is watched
    expect(opened(k), isEmpty);
    const quiet = {'translate', 'mainGetLocalOption', 'getLocalFlutterOption', 'mainGetMyId', 'mainGetError', 'mainGetOption', 'mainGetConnectStatus', 'mainIsUsingPublicServer', 'mainGetOptionSync', 'mainGetPeerFlutterOptionSync', 'queryOnlines', 'mainGetBuildinOption'};
    final extra = k.e.calls.skip(n).map((c) => c.$1).where((c) => !quiet.contains(c) && !c.startsWith('is') && !c.startsWith('mainIs')).toSet();
    debugPrint('engine calls besides reads: $extra');
    expect(extra.where((c) => c.toLowerCase().contains('http') || c.startsWith('session')), isEmpty);
  });

  ui('UI09b my devices keeps its own search and tab', (t, k) async {
    await k.start(t);
    final search = find.descendant(of: find.byType(KdSearchField), matching: find.byType(TextField));
    await t.enterText(search, 'كاشير');
    await k.settle(t);
    await t.tap(find.text('أجهزتي'));
    await k.settle(t);
    expect(t.widget<TextField>(search).controller!.text, '');
    expect(find.text(names[0]), findsOneWidget);
    await t.tap(find.text('الاتصال'));
    await k.settle(t);
    expect(t.widget<TextField>(search).controller!.text, 'كاشير');
    expect(find.text(names[0]), findsNothing);
  });

  for (final (status, text) in [(0, 'جارٍ التهيئة'), (-1, 'غير متصل بالخادم')]) {
    testWidgets('UI10 service state $status is said plainly and devices are not called offline', (t) async {
      final k = Kd(status: status);
      await k.start(t);
      expect(find.text(text), findsOneWidget);
      expect(find.text('الحالة غير معروفة'), findsNWidgets(5));
      expect(find.text('غير متصل'), findsNothing);
      k.status = 1; // back again without a restart
      await t.pump(const Duration(seconds: 2));
      await k.settle(t);
      expect(find.text('جاهز'), findsOneWidget);
      expect(find.text('متصل'), findsNWidgets(3));
      await k.stop(t);
    });
  }

  ui('UI10b a stopped service can be started from the card', (t, k) async {
    k.options[kOptionStopService] = 'Y';
    await k.start(t);
    await t.pump(const Duration(seconds: 2));
    await k.settle(t);
    expect(find.text('الخدمة متوقفة'), findsOneWidget);
    await t.tap(find.text('تشغيل'));
    await k.settle(t);
    expect(k.options[kOptionStopService], isNot('Y'));
  });

  testWidgets('UI10c an empty list explains itself, and the button is free again after a try', (t) async {
    final k = Kd(count: 0);
    await k.start(t);
    expect(find.byType(KdEmpty), findsOneWidget);
    await typeId(t, '555666777');
    await t.tap(find.descendant(of: find.byType(KdConnectButton), matching: find.text('اتصال')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('جارٍ الاتصال…'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await k.settle(t);
    expect(find.text('جارٍ الاتصال…'), findsNothing);
    await k.stop(t);
  });

  ui('UI13 the window bar: drag, double click, minimize, maximize, close', (t, k) async {
    await k.start(t);
    k.windowCalls.clear();
    const empty = Offset(400 / 1.5 + 20, 24);
    await t.dragFrom(empty, const Offset(40, 20));
    await t.pump(const Duration(seconds: 1));
    expect(k.windowCalls, contains('startDragging'));
    await t.tapAt(empty);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(empty);
    await k.settle(t);
    expect(k.windowCalls.where((c) => c == 'maximize').length, 1);
    await t.tap(tip('تصغير'));
    await t.pump();
    expect(k.windowCalls, contains('minimize'));
    await t.tap(find.byIcon(IconFont.close).first);
    await t.pump();
    expect(k.windowCalls, contains('close'));
  });

  test('last connection reads like a person would say it', () {
    platformFFI.setBindingForTesting(Kd().e);
    final now = DateTime(2026, 12, 23, 10, 0);
    String at(DateTime d) => kdAgo(d.millisecondsSinceEpoch, now: now);
    expect(kdAgo(0), 'غير مسجّل');
    expect(at(DateTime(2026, 12, 23, 9, 59, 30)), 'الآن');
    expect(at(DateTime(2026, 12, 23, 9, 58)), 'منذ دقيقتين');
    expect(at(DateTime(2026, 12, 23, 9, 49)), 'منذ 11 دقيقة');
    expect(at(DateTime(2026, 12, 23, 9, 0)), 'منذ ساعة');
    expect(at(DateTime(2026, 12, 22, 23, 0)), 'أمس');
    expect(at(DateTime(2026, 12, 20, 9, 0)), 'منذ 3 أيام');
    expect(at(DateTime(2026, 11, 2, 9, 0)), '2026-11-02');
  });
}
