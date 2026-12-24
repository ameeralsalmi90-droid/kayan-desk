// Former functions that the picture does not show: they must still work from the new home.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  void ui(String name, Future<void> Function(WidgetTester t, Kd k) run) => testWidgets(name, (t) async {
        final k = Kd();
        await run(t, k);
        await k.stop(t);
      });
  Future<void> press(WidgetTester t, Kd k, Finder f, {int buttons = kPrimaryButton}) async {
    await t.tap(f, buttons: buttons);
    await k.settle(t);
  }

  Future<void> listMenu(WidgetTester t, Kd k, String item) async {
    await press(t, k, find.byTooltip('خيارات القائمة'));
    await press(t, k, find.text(item).last);
  }

  List<String> order(WidgetTester t) {
    final n = names.where((n) => find.text(n).evaluate().isNotEmpty).toList();
    n.sort((a, b) => t.getTopLeft(find.text(a)).dy.compareTo(t.getTopLeft(find.text(b)).dy));
    return n;
  }

  ui('dragging a tab changes and keeps the order', (t, k) async {
    await k.start(t);
    final fav = find.text('المفضلة'), book = find.text('دفتر العناوين');
    expect(t.getCenter(fav).dx > t.getCenter(book).dx, true);
    final g = await t.startGesture(t.getCenter(book), kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(18, 0));
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.pump(const Duration(milliseconds: 300));
    await g.up();
    await k.settle(t);
    expect(t.takeException(), isNull);
    expect(t.getCenter(fav).dx < t.getCenter(book).dx, true);
    expect(k.flutterLocal[kOptionPeerTabOrder], isNotEmpty);
  });

  ui('sorting, refresh and small tiles', (t, k) async {
    k.flutterLocal[kKdOnlineTop] = 'N'; // sorting alone; connected first is in kd_daily_test
    k.favs = List.of(ids);
    await k.start(t);
    await press(t, k, find.text('المفضلة'));
    await listMenu(t, k, 'ترتيب حسب: ${translate(PeerSortType.remoteId)}');
    expect(order(t), List.of(names)..sort()); // the program sorts by the given name, then the ID
    await listMenu(t, k, 'ترتيب حسب: ${translate(PeerSortType.remoteHost)}');
    expect(order(t), names);
    await listMenu(t, k, 'ترتيب حسب: ${translate(PeerSortType.status)}');
    expect(order(t).take(3).toSet(), {names[0], names[1], names[3]});
    await press(t, k, find.text('الجلسات الأخيرة'));
    final n = k.e.of('mainLoadRecentPeers').length;
    await listMenu(t, k, translate('Refresh'));
    expect(k.e.of('mainLoadRecentPeers').length > n, true);
    await listMenu(t, k, 'مربعات صغيرة');
    expect(k.flutterLocal[kOptionPeerCardUiType], '${PeerUiType.tile.index}');
    expect(find.textContaining(names[0]), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  ui('several devices: shift, select all, favourites, delete after a question', (t, k) async {
    k.flutterLocal[kKdOnlineTop] = 'N'; // the order these steps were written for
    await k.start(t);
    await listMenu(t, k, 'تحديد عدة أجهزة');
    await press(t, k, find.text(names[1]));
    gFFI.peerTabModel.setShiftDown(true); // main.dart does this on the key
    await press(t, k, find.text(names[3]));
    gFFI.peerTabModel.setShiftDown(false);
    await k.settle(t);
    expect(gFFI.peerTabModel.selectedPeers.map((p) => p.id).toSet(), {ids[1], ids[2], ids[3]});
    await press(t, k, find.byTooltip(translate('Add to Favorites')).first);
    expect(k.favs.toSet(), {ids[0], ids[1], ids[2], ids[3]});
    expect(gFFI.peerTabModel.multiSelectionMode, false);
    await t.pump(const Duration(seconds: 4));
    await listMenu(t, k, 'تحديد عدة أجهزة');
    await press(t, k, find.text(names[4]));
    await press(t, k, find.byTooltip(translate('Select All')));
    expect(gFFI.peerTabModel.selectedPeers.length, 5);
    await press(t, k, find.byTooltip(translate('Delete')).first);
    expect(k.e.of('mainRemovePeer'), isEmpty, reason: 'asks first');
    await press(t, k, find.text(translate('OK')).last);
    expect(k.e.of('mainRemovePeer').map((a) => a['id']).toSet(), ids.toSet());
  });

  testWidgets('the customer edition (incoming only) keeps its own small window', (t) async {
    final k = Kd();
    k.e.on['isIncomingOnly'] = (_) => true;
    await k.start(t, size: const Size(570, 960), dpr: 1.5);
    expect(kdNewUi(), false);
    expect(find.byType(KdTopBar), findsNothing);
    expect(find.byType(KdDeviceCard), findsNothing);
    await k.stop(t);
  });

  ui('the shield opens the protection details', (t, k) async {
    await k.start(t);
    await press(t, k, find.byTooltip('تفاصيل حماية هذا الجهاز'));
    expect(find.text('حماية هذا الجهاز'), findsOneWidget);
  });

  ui('a program that is not installed still says so above the cards', (t, k) async {
    k.e.on['mainIsInstalled'] = (_) => false;
    k.e.on['mainIsInstalledDaemon'] = (_) => false;
    await k.start(t);
    expect(find.text(translate('Install')), findsWidgets);
    expect(t.getTopLeft(find.text(translate('Install')).first).dy < t.getTopLeft(find.byType(KdDeviceCard)).dy, true);
    expect(t.takeException(), isNull);
  });
}
