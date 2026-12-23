// The permanent password: set, switched on and off in the full edition; not offered in the customer edition.
// Made-up password, stand-in engine: what is checked is what the screens send to the engine.
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  final sent = <String>[];

  Future<Kd> open(WidgetTester t, {bool client = false}) async {
    sent.clear();
    final k = Kd();
    var saved = '';
    k.options['verification-method'] = 'use-temporary-password'; // how a fresh device starts
    k.e.on['mainIsInstalled'] = (_) => false; // the security page is not behind the lock
    k.e.on['mainMaxEncryptLen'] = (_) => 128;
    k.e.on['mainGetBuildinOption'] = (a) => client && a['key'] == 'disable-change-permanent-password' ? 'Y' : '';
    k.e.on['mainGetCommon'] = (a) => Future.value('${a['key'].toString().endsWith('permanent-password-set') && saved.isNotEmpty}');
    k.e.on['mainSetPermanentPasswordWithResult'] = (a) {
      sent.add(a['password']);
      saved = a['password'];
      return Future.value(true);
    };
    await k.start(t, size: const Size(1560, 2700), dpr: 1.5);
    DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.safety);
    await k.settle(t);
    await t.runAsync(() => gFFI.serverModel.updatePasswordModel());
    await k.settle(t);
    return k;
  }

  final setButton = find.ancestor(of: find.text(translate0('Set permanent password')), matching: find.byType(ElevatedButton));

  testWidgets('full edition: set it, use it, use both, back to one-time', (t) async {
    final k = await open(t);
    expect(setButton, findsOneWidget);
    expect(t.widget<ElevatedButton>(setButton).onPressed, isNull, reason: 'off until its owner turns it on');

    await t.tap(find.text(translate0('Use permanent password')));
    await k.settle(t);
    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
    expect(fields, findsNWidgets(2));

    // a weak one, then two that differ: refused, nothing sent
    await t.enterText(fields.at(0), 'abc');
    await t.enterText(fields.at(1), 'abc');
    await t.pump();
    await t.tap(find.text(translate0('OK')));
    await k.settle(t);
    expect(sent, isEmpty);
    await t.enterText(fields.at(0), 'Demo-Only-7071');
    await t.enterText(fields.at(1), 'Demo-Only-7072');
    await t.pump();
    await t.tap(find.text(translate0('OK')));
    await k.settle(t);
    expect(sent, isEmpty);
    expect(k.options['verification-method'], 'use-temporary-password');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pass_dialog.png'));

    await t.enterText(fields.at(1), 'Demo-Only-7071');
    await t.pump();
    await t.tap(find.text(translate0('OK')));
    await k.settle(t);
    expect(sent, ['Demo-Only-7071']);
    expect(k.options['verification-method'], 'use-permanent-password');
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.widget<ElevatedButton>(setButton).onPressed, isNotNull);

    await t.tap(find.text(translate0('Use both passwords')));
    await k.settle(t);
    expect(k.options['verification-method'], 'use-both-passwords');
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/pass_set.png'));
    await t.tap(find.text(translate0('Use one-time password')));
    await k.settle(t);
    expect(k.options['verification-method'], 'use-temporary-password');
    await k.stop(t);
  });

  testWidgets('customer edition: no button to set one', (t) async {
    final k = await open(t, client: true);
    expect(setButton, findsNothing);
    await k.stop(t);
  });
}

String translate0(String s) => (Kd.arabic[s] ?? s) as String;
