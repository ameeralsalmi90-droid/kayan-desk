// Plans, limits and users in the program's own window, against the real laboratory service.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_people_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kb_lab.dart';
import 'kd_harness.dart';
import 'kv_ui.dart' show waitFor, shot;

void main() {
  late KbLab lab;
  setUpAll(() async {
    await loadFonts();
    kvLabAllowed = true;
    lab = await KbLab.start();
    kdDataFolder = () => '${lab.dir.path}/data';
  });
  tearDownAll(() async => lab.stop());

  void window(String name, Future<void> Function(WidgetTester t, Kd k, KbPlans p) run, {Size size = const Size(1366, 768), bool dark = true, String lang = ''}) => testWidgets(name, (t) async {
        HttpOverrides.global = null;
        kvLabAllowed = true;
        KdWall.reset();
        final k = Kd();
        if (lang.isNotEmpty) k.local['lang'] = lang;
        final p = KbPlans(secrets: KvMemorySecrets(), device: 'test-pc', url: lab.url);
        kbPlans = p;
        await k.start(t, size: size, dpr: 1, dark: dark);
        await run(t, k, p);
        await k.stop(t);
        kbPlans = null;
        await t.pump(const Duration(seconds: 61));
      });
  Future<void> open(WidgetTester t, Kd k, KdPlansTab tab) async {
    kdPlansOpen(t.element(find.byType(KdHomeShell)), tab);
    await k.settle(t);
  }

  Future<void> login(WidgetTester t, Kd k, KbPlans p, String org, String user) async {
    final f = find.descendant(of: find.byType(KdSignIn), matching: find.byType(TextField));
    await waitFor(t, () => f.evaluate().length >= 3, 'sign-in form');
    await t.enterText(f.at(0), org);
    await t.enterText(f.at(1), user);
    await t.enterText(f.at(2), lab.pass(org, user));
    await t.tap(find.text(kdT('دخول', 'Sign in')).last);
    await waitFor(t, () => p.who != null, 'signed in');
    await k.settle(t);
  }

  Finder pill(String s) => find.textContaining(s);

  window('calculator without an account, then need, offer, consent, payment and the new limits', (t, k, p) async {
    await open(t, k, KdPlansTab.choose);
    await waitFor(t, () => pill('الأوفر لاحتياجك').evaluate().isNotEmpty, 'offer');
    bool held() => t.widgetList<IgnorePointer>(find.byKey(const ValueKey('offer'))).firstOrNull?.ignoring ?? true;
    await waitFor(t, () => !held(), 'first answer');
    await t.tap(find.text('سوبرماركت'));
    await t.pump();
    expect(held(), isTrue, reason: 'the price of the former choice can neither be read as the new one nor ordered');
    await waitFor(t, () => find.text('149.00 ريال').evaluate().isNotEmpty && !held(), 'smart price');
    await k.settle(t);
    expect(find.text('فيجن الذكي'), findsWidgets);
    await shot(t, 'plan-public');
    await t.tap(find.text('اشتراكي'));
    await k.settle(t);
    await login(t, k, p, 'lab-a', 'owner');
    expect(find.text('متجر تجريبي أ'), findsWidgets);
    await shot(t, 'plan-mine-free');
    await t.tap(find.text('الباقات والأسعار'));
    await k.settle(t);
    await waitFor(t, () => pill('الدفعة الأولى').evaluate().isNotEmpty, 'quote');
    await t.tap(find.text('سوبرماركت'));
    await waitFor(t, () => find.text('149.00 ريال').evaluate().length >= 2, 'quote for smart');
    await shot(t, 'plan-choose');
    await t.ensureVisible(find.text('مراجعة وموافقة'));
    await t.tap(find.text('مراجعة وموافقة'));
    await k.settle(t);
    expect(find.text('تأكيد الطلب'), findsNothing); // nothing before the tick, and renewal is not ticked
    expect(t.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).map((x) => x.value), [false, false]);
    await shot(t, 'plan-review');
    await t.tap(find.byType(CheckboxListTile).last);
    await k.settle(t);
    await t.tap(find.text('تأكيد الطلب'));
    await waitFor(t, () => find.text('محاكاة رفض').evaluate().isNotEmpty, 'payment page');
    expect(p.me!['branches'][0]['limits']['cameras'], 1); // waiting gives nothing
    await t.tap(find.text('محاكاة رفض'));
    await k.settle(t);
    expect(p.me!['sub'], isNull);
    await t.tap(find.text('محاكاة دفع ناجح'));
    await waitFor(t, () => p.me!['sub'] != null, 'subscription');
    await k.settle(t);
    await shot(t, 'plan-paid');
    expect(p.me!['branches'][0]['limits'], {'desk': 4, 'cameras': 16, 'analytics': 2});
    expect(p.me!['sub']['auto'], false);
    await t.tap(find.text('إغلاق').last);
    await k.settle(t);
    await shot(t, 'plan-mine');
    await t.tap(find.text('الأجهزة والحدود'));
    await k.settle(t);
    await t.tap(find.text('ربط هذا الجهاز'));
    await k.settle(t);
    await t.enterText(find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField)), 'جهاز المتابعة');
    await t.tap(find.text('ربط'));
    await waitFor(t, () => p.license != null, 'licence');
    await k.settle(t);
    expect((p.rights.desk, p.rights.cameras, p.rights.analytics), (4, 16, 2));
    await shot(t, 'plan-limits');
  });

  window('a part that is not ready is named and cannot be ordered', (t, k, p) async {
    await open(t, k, KdPlansTab.mine);
    await login(t, k, p, 'lab-b', 'owner');
    await t.tap(find.text('الباقات والأسعار'));
    await k.settle(t);
    await t.tap(find.text('بقالة'));
    await waitFor(t, () => pill('الميزة غير مثبتة').evaluate().isNotEmpty, 'reason');
    expect(find.text('مراجعة وموافقة'), findsNothing);
    await shot(t, 'plan-blocked');
  });

  window('users: list, what a person sees, new person with a code, joining, roles and the log', (t, k, p) async {
    await open(t, k, KdPlansTab.users);
    await login(t, k, p, 'lab-a', 'owner');
    await waitFor(t, () => find.byType(KdPeople).evaluate().isNotEmpty && pill('الأشخاص').evaluate().isNotEmpty, 'people');
    await t.tap(find.text('manager').first);
    await k.settle(t);
    await shot(t, 'users');
    await t.tap(find.text('مستخدم جديد'));
    await k.settle(t);
    await shot(t, 'users-new');
    final f = find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField));
    await t.enterText(f.at(0), 'مشرف المساء');
    await t.enterText(f.at(1), 'evening');
    await t.tap(find.descendant(of: find.byType(Dialog).last, matching: find.text('فرع تجريبي 1')));
    await t.pump();
    await t.tap(find.descendant(of: find.byType(Dialog).last, matching: find.text('حفظ')));
    await waitFor(t, () => find.descendant(of: find.byType(Dialog), matching: find.byType(SelectableText)).evaluate().isNotEmpty, 'code');
    final code = t.widget<SelectableText>(find.descendant(of: find.byType(Dialog), matching: find.byType(SelectableText))).data!;
    expect(code, matches(RegExp(r'^([A-Z0-9]{4}-){2}[A-Z0-9]{4}$')));
    await shot(t, 'users-code');
    final o = KbPlans(secrets: KvMemorySecrets(), device: 'other', url: lab.url);
    await t.runAsync(() => o.join('lab-a', code, 'Invented-Pass-77'));
    await t.runAsync(() => o.signIn('lab-a', 'evening', 'Invented-Pass-77'));
    expect(o.who!['member']['branches'], ['lab-1']);
    expect(o.me, isNull); // no money for somebody who is not the owner
    o.dispose();
    await t.tap(find.descendant(of: find.byType(Dialog).last, matching: find.byType(KdIconButton)).first);
    await k.settle(t);
    await t.tap(pill('الأدوار ('));
    await k.settle(t);
    await shot(t, 'users-roles');
    await t.tap(find.text('دور جديد'));
    await k.settle(t);
    await shot(t, 'users-role-new');
    await t.enterText(find.descendant(of: find.byType(Dialog).last, matching: find.byType(TextField)).first, 'مشرف كاميرات');
    await t.tap(find.descendant(of: find.byType(Dialog).last, matching: find.text('البث المباشر')));
    await t.pump();
    await t.tap(find.descendant(of: find.byType(Dialog).last, matching: find.text('حفظ')));
    await waitFor(t, () => find.text('مشرف كاميرات').evaluate().isNotEmpty && find.text('دور جديد').evaluate().length == 1, 'role');
    await t.tap(find.text('سجل التغييرات'));
    await k.settle(t);
    expect(pill('أضاف evening'), findsOneWidget);
    await shot(t, 'users-log');
  }, size: const Size(1920, 1080));

  window('a branch manager sees no prices and no users', (t, k, p) async {
    await open(t, k, KdPlansTab.mine);
    await login(t, k, p, 'lab-a', 'manager');
    expect(find.text('المستخدمون والصلاحيات'), findsNothing);
    expect(find.text('الأجهزة والحدود'), findsNothing);
    expect(find.text('تعديل الباقة'), findsNothing);
    expect(p.me, isNull);
  });

  for (final (n, dark, lang) in [('ar', true, ''), ('en', false, 'en')]) {
    window('S29 every part at every size, $n', (t, k, p) async {
      await open(t, k, KdPlansTab.mine);
      await login(t, k, p, 'lab-a', 'owner');
      for (final (tab, ar, en) in [('mine', 'اشتراكي', 'My plan'), ('choose', 'الباقات والأسعار', 'Plans and prices'), ('limits', 'الأجهزة والحدود', 'Computers and limits'), ('users', 'المستخدمون والصلاحيات', 'Users and rights')]) {
        for (final (w, h, d) in [(1920.0, 1080.0, 1.0), (1366.0, 768.0, 1.0), (1366.0, 768.0, 1.25), (1920.0, 1080.0, 1.5)]) {
          t.view.physicalSize = Size(w, h);
          t.view.devicePixelRatio = d;
          await k.settle(t);
          await t.tap(find.text(kdT(ar, en)).first);
          await k.settle(t);
        }
        await shot(t, 'plan-$tab-$n-150');
      }
    }, dark: dark, lang: lang);
  }

  window('English, light, 1366', (t, k, p) async {
    await open(t, k, KdPlansTab.choose);
    await waitFor(t, () => pill('Best value').evaluate().isNotEmpty, 'offer');
    await t.tap(find.text('Chain'));
    await waitFor(t, () => find.text('KAYAN 360 PRO').evaluate().isNotEmpty, 'pro');
    await shot(t, 'plan-public-en');
  }, dark: false, lang: 'en');
}
