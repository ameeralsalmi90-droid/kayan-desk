// KAYAN DESK plans and accounts: my subscription, what do I need, limits and devices, users. The service works out every
// price and every right; this window only asks. It exists in a laboratory build only, until KAYAN opens the service.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_people_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart' show KvWindowsSecrets, kvLabAllowed;
import 'package:url_launcher/url_launcher.dart';

/// Where this Windows user's KAYAN DESK keeps the settings of cameras and plans. Tests point it at their own folder.
String Function() kdDataFolder = () => '${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}${Platform.pathSeparator}KayanDesk${Platform.pathSeparator}kayan${kvLabAllowed ? '-lab' : ''}';

/// The plans of this computer, or null where the service is not part of the build. Made on the first question.
KbPlans? kbGet() => kbPlans ?? (KbPlans.available ? kbStart() : null);
KbPlans? Function() kbStart = () {
  final s = KvWindowsSecrets();
  var id = s.get('plans/id');
  if (id == null) s.put('plans/id', id = 'kd-${KbPlans.newKey()}'); // its own number: the support ID stays out of it
  return kbOpen(id, Directory(kdDataFolder()));
};
bool kdPlansReady() => kbGet() != null;

enum KdPlansTab { mine, choose, limits, users }

Future<void> kdPlansOpen(BuildContext context, [KdPlansTab tab = KdPlansTab.mine]) async {
  final p = kbGet();
  if (p == null) return kvSay(const KbError('off'));
  await showDialog(context: context, builder: (_) => Dialog(insetPadding: const EdgeInsets.all(18), backgroundColor: Colors.transparent, child: KdPlansWindow(p, tab)));
}

String kbName(KbPlans p, String key) {
  final n = p.catalog?['names']?[key];
  return n == null ? key : kdT(n[0], n[1]);
}

String kbFeature(KbPlans p, String key) {
  final n = p.catalog?['featureNames']?[key];
  return n == null ? key : kdT(n[0], n[1]);
}

String kbSar(num v) => kdT('${kvMoney(v)} ريال', 'SAR ${kvMoney(v)}');
DateTime kbAt(Object? ms) => DateTime.fromMillisecondsSinceEpoch((ms as num).toInt());

/// Runs one step, says what went wrong, and never leaves the button looking alive while it works.
class KbAct extends StatefulWidget {
  final String icon, text;
  final bool main;
  final Future<void> Function() run;
  const KbAct(this.icon, this.text, this.run, {Key? key, this.main = false}) : super(key: key);
  @override
  State<KbAct> createState() => _KbActState();
}

class _KbActState extends State<KbAct> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => Opacity(
      opacity: busy ? .5 : 1,
      child: KdBtn(
          icon: widget.icon,
          text: widget.text,
          main: widget.main,
          onTap: () async {
            if (busy) return;
            setState(() => busy = true);
            try {
              await widget.run();
            } catch (e) {
              kvSay(e);
            }
            if (mounted) setState(() => busy = false);
          }));
}

class KdPlansWindow extends StatefulWidget {
  final KbPlans p;
  final KdPlansTab tab;
  const KdPlansWindow(this.p, this.tab, {Key? key}) : super(key: key);
  @override
  State<KdPlansWindow> createState() => _KdPlansWindowState();
}

class _KdPlansWindowState extends State<KdPlansWindow> {
  late KdPlansTab tab = widget.tab;
  bool asked = false;
  KbPlans get p => widget.p;

  @override
  void initState() {
    super.initState();
    p.refresh().catchError((_) {}).whenComplete(() => mounted ? setState(() => asked = true) : null);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: p,
      builder: (context, _) {
        final c = KdColors.of(context), w = p.who, owner = w?['member']['role'] == 'owner', people = (w?['perms'] as List?)?.contains('manage_members') ?? false;
        final tabs = [
          (KdPlansTab.mine, kdT('اشتراكي', 'My plan')),
          (KdPlansTab.choose, kdT('الباقات والأسعار', 'Plans and prices')),
          if (owner || !p.signedIn) (KdPlansTab.limits, kdT('الأجهزة والحدود', 'Computers and limits')),
          if (people || !p.signedIn) (KdPlansTab.users, kdT('المستخدمون والصلاحيات', 'Users and rights')),
        ];
        final at = tabs.any((t) => t.$1 == tab) ? tab : KdPlansTab.mine;
        final needs = !p.signedIn && at != KdPlansTab.choose && !(at == KdPlansTab.mine && p.linked);
        return kvTheme(context, Container(
          constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 860),
          decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.border)),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(height: 3.5, decoration: const BoxDecoration(gradient: kdBrandLine)),
            Container(
                color: c.bar,
                padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
                child: Row(children: [
                  Expanded(
                      child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    for (final (k, t) in tabs)
                      Semantics(
                          button: true,
                          selected: at == k,
                          child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => setState(() => tab = k),
                              child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: at == k ? kdBtnBox(8) : null,
                                  child: Text(t, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: at == k ? Colors.white : c.ink))))),
                    if (kvLabAllowed) KvPill(kdT('مختبر: لا دفع حقيقي', 'Laboratory: no real payment'), kdCardGold),
                  ])),
                  if (w != null) ...[
                    Flexible(flex: 0, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 230), child: Text('${w['member']['display']} · ${w['org']['name']}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.muted)))),
                    TextButton(onPressed: p.signOut, child: Text(kdT('خروج', 'Sign out'))),
                  ],
                  KdIconButton(icon: '<path d="M5 5l14 14M19 5L5 19"/>', label: kdT('إغلاق', 'Close'), color: c.ink, size: 15, onTap: () => Navigator.pop(context)),
                ])),
            Expanded(
                child: !asked && p.catalog == null
                    ? const Center(child: CircularProgressIndicator())
                    : needs
                        ? KdSignIn(p)
                        : switch (at) {
                            KdPlansTab.mine => KdMine(p, () => setState(() => tab = KdPlansTab.choose)),
                            KdPlansTab.choose => p.catalog == null ? Center(child: KvWhy(const KbError('offline'), again: () => p.refresh().catchError(kvSay))) : KdChoose(p, () => setState(() => tab = KdPlansTab.mine)),
                            KdPlansTab.limits => KdLimits(p),
                            KdPlansTab.users => KdPeople(p),
                          }),
          ]),
        ));
      });
}

// ---------- signing in, or choosing a password with a code ----------
class KdSignIn extends StatefulWidget {
  final KbPlans p;
  const KdSignIn(this.p, {Key? key}) : super(key: key);
  @override
  State<KdSignIn> createState() => _KdSignInState();
}

class _KdSignInState extends State<KdSignIn> {
  final org = TextEditingController(), user = TextEditingController(), pass = TextEditingController(), code = TextEditingController(), again = TextEditingController();
  bool join = false;
  @override
  void initState() {
    super.initState();
    org.text = widget.p.org ?? '';
  }

  @override
  void dispose() {
    for (final t in [org, user, pass, code, again]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    if (join) {
      if (pass.text != again.text) throw kdT('كلمتا المرور غير متطابقتين', 'The passwords are not the same');
      final j = await widget.p.join(org.text.trim(), code.text.trim(), pass.text);
      user.text = j;
    }
    await widget.p.signIn(org.text.trim(), user.text.trim().toLowerCase(), pass.text);
    pass.clear();
    again.clear();
  }

  @override
  Widget build(BuildContext context) => Center(
      child: SingleChildScrollView(
          child: SizedBox(
              width: 380,
              child: KvCard(
                  title: join ? kdT('الدخول لأول مرة', 'First sign-in') : kdT('دخول حساب المنشأة', 'Company sign-in'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    KvField(org, kdT('رمز المنشأة', 'Company code'), ltr: true, width: 340),
                    const SizedBox(height: 8),
                    join ? KvField(code, kdT('رمز الدعوة من مدير الحساب', 'Invitation code from your manager'), ltr: true, width: 340) : KvField(user, kdT('اسم المستخدم', 'User name'), ltr: true, width: 340),
                    const SizedBox(height: 8),
                    KvField(pass, join ? kdT('اختر كلمة مرور (10 أحرف فأكثر)', 'Choose a password (10 or more)') : kdT('كلمة المرور', 'Password'), ltr: true, secret: true, width: 340, onDone: (_) => _go().catchError(kvSay)),
                    if (join) ...[const SizedBox(height: 8), KvField(again, kdT('أعد كتابتها', 'Write it again'), ltr: true, secret: true, width: 340)],
                    const SizedBox(height: 12),
                    KbAct(KdIcons.shield, join ? kdT('حفظ والدخول', 'Save and sign in') : kdT('دخول', 'Sign in'), _go, main: true),
                    TextButton(onPressed: () => setState(() => join = !join), child: Text(join ? kdT('لدي حساب', 'I have an account') : kdT('لدي رمز دعوة', 'I have an invitation code'))),
                    Text(kdT('الدعم والاتصال عن بعد يعملان دون هذا الحساب.', 'Support and remote control work without this account.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
                  ])))));
}

// ---------- my plan ----------
class KdMine extends StatelessWidget {
  final KbPlans p;
  final VoidCallback onChange;
  const KdMine(this.p, this.onChange, {Key? key}) : super(key: key);

  static String status(String s) => switch (s) {
        'active' => kdT('نشط', 'Active'), 'ended' => kdT('منتهٍ', 'Ended'), 'pending' => kdT('بانتظار تأكيد الدفع', 'Waits for payment'), 'paid' => kdT('تم التحقق وجارٍ تطبيق المزايا', 'Paid, being applied'), 'applied' => kdT('مطبّق', 'Applied'), //
        'failed' => kdT('فشل الدفع', 'Payment failed'), 'cancelled' => kdT('ملغى', 'Cancelled'), 'scheduled' => kdT('مجدول', 'Scheduled'), 'refunded' => kdT('مسترد', 'Refunded'), 'disputed' => kdT('متنازع عليه', 'Disputed'),
        _ => s
      };
  static String source(String k) => switch (k) { 'subscription' => kdT('اشتراك', 'Subscription'), 'trial' => kdT('تجربة', 'Trial'), 'contract' => kdT('مشمولة في عقدك', 'In your contract'), 'code' => kdT('كود تفعيل', 'Activation code'), _ => kdT('حق سابق', 'Earlier right') };

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), me = p.me, l = p.license;
    if (me == null) {
      // somebody who is not the owner, or a computer without anyone signed in: what works here, no money
      final r = p.rights;
      return ListView(padding: const EdgeInsets.all(14), children: [
        KvCard(
            title: kdT('مزايا هذا الجهاز', 'What works on this computer'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l == null ? kdT('هذا الجهاز غير مرتبط بفرع. تعمل المزايا المجانية كاملة: الاتصال والدعم وكاميرا محلية واحدة.', 'This computer is not linked to a branch. Everything free works: remote control, support and one local camera.') : '${l.orgName} · ${l.branchName}', style: TextStyle(fontSize: 14, height: 1.6, color: c.ink)),
              if (l != null) _limits(c, r.desk, r.cameras, r.analytics, const {}),
              if (l != null && !p.reachable) KvPill(kdT('يعمل دون اتصال حتى ${kvDay(l.offline)}', 'Works offline until ${kvDay(l.offline)}'), kvAmber),
              if (p.signedIn) Text(kdT('تفاصيل الأسعار والدفع لمالك الحساب.', 'Prices and payment are for the account owner.'), style: TextStyle(fontSize: 12.5, color: c.muted)),
            ])),
        if (!p.signedIn) Padding(padding: const EdgeInsets.only(top: 10), child: KdSignIn(p)),
      ]);
    }
    final sub = me['sub'], trials = Map<String, dynamic>.from(me['trials'] ?? {}), now = kbAt(me['now']);
    final live = sub != null && sub['status'] == 'active';
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (!p.reachable) Padding(padding: const EdgeInsets.only(bottom: 8), child: KvPill(const KbError('offline').text(kdIsAr()), kvAmber)),
      KvCard(
          title: me['name'],
          end: [KvPill(sub == null ? kdT('مجاني', 'Free') : status(sub['status']), live ? kvGreen : kvGrey)],
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                sub == null
                    ? kdT('الوظائف الأساسية مجانية ودائمة. اختر باقة عند الحاجة فقط.', 'The basic functions are free for good. Choose a plan only when you need one.')
                    : live
                        ? kdT('${sub['term'] == 'annual' ? 'سنوي' : 'شهري'} · ينتهي ${kvDay(kbAt(sub['end']))} · باقي ${kbAt(sub['end']).difference(now).inDays} يوم', '${sub['term'] == 'annual' ? 'Annual' : 'Monthly'} · ends ${kvDay(kbAt(sub['end']))} · ${kbAt(sub['end']).difference(now).inDays} days left')
                        : kdT('انتهى في ${kvDay(kbAt(sub['end']))}. عادت المزايا المجانية، وإعداداتك محفوظة.', 'Ended on ${kvDay(kbAt(sub['end']))}. The free functions are back and your settings are kept.'),
                style: TextStyle(fontSize: 14, height: 1.6, color: c.ink)),
            if (sub?['change'] != null)
              KvRow(kdT('تغيير مجدول في ${kvDay(kbAt(sub['change']['at']))}', 'Change planned for ${kvDay(kbAt(sub['change']['at']))}'), sub: kbSar(sub['change']['total']), end: [KbAct(KdIcons.history, kdT('إلغاء التغيير', 'Cancel the change'), () async { await p.post('/bill/change/cancel', {}); await p.refresh(); })]),
            if (sub?['next'] != null) KvPill(kdT('جُدّدت الفترة القادمة حتى ${kvDay(kbAt(sub['next']['end']))}', 'The next period is paid until ${kvDay(kbAt(sub['next']['end']))}'), kvGreen),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              KdBtn(icon: KdIcons.grid, main: true, text: live ? kdT('تعديل الباقة', 'Change the plan') : kdT('اختيار باقة', 'Choose a plan'), onTap: onChange),
              if (sub != null && sub['next'] == null && kbAt(sub['end']).difference(now).inDays <= 30) KbAct(KdIcons.history, kdT('تجديد الآن', 'Renew now'), () => _renew(context, sub)),
              if (live) KvSwitch(kdT('تجديد تلقائي', 'Renew by itself'), sub['auto'] == true, (v) => _auto(context, sub, v)),
              KdBtn(icon: KdIcons.target, text: kdT('كود تفعيل', 'Activation code'), onTap: () => _redeem(context)),
              KdBtn(icon: KdIcons.paste, text: kdT('الفواتير', 'Invoices'), onTap: () => _invoices(context)),
            ]),
          ])),
      const SizedBox(height: 8),
      LayoutBuilder(
          builder: (context, b) => Wrap(spacing: 8, runSpacing: 8, children: [
                for (final x in me['branches'])
                  SizedBox(
                      width: b.maxWidth > 760 ? (b.maxWidth - 8) / 2 : b.maxWidth,
                      child: KvCard(
                          title: x['name'],
                          end: [KvPill(x['plan'] == null ? kdT('مجاني', 'Free') : kbName(p, x['plan']), x['plan'] == null ? kvGrey : kdCardGold)],
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _limits(c, x['limits']['desk'], x['limits']['cameras'], x['limits']['analytics'], x['usage'] ?? {}),
                            for (final s in x['sources']) Text('• ${source(s['kind'])}: ${(s['items'] as List).map((i) => kbName(p, i)).join(' + ')}${s['until'] == null ? '' : kdT('، حتى ${kvDay(kbAt(s['until']))}', ', until ${kvDay(kbAt(s['until']))}')}', style: TextStyle(fontSize: 12.5, height: 1.6, color: c.muted)),
                          ]))),
              ])),
      const SizedBox(height: 8),
      KvCard(
          title: kdT('تجربة المزايا (${p.catalog?['trialDays'] ?? 14} يوماً)', 'Try the features (${p.catalog?['trialDays'] ?? 14} days)'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(kdT('دون بطاقة ودون خصم تلقائي. يبدأ العد من أول تشغيل ناجح للميزة، على فرع واحد، مرة لكل منتج.', 'No card and no automatic charge. The days start when the feature first works, for one branch, once per product.'), style: TextStyle(fontSize: 12.5, height: 1.5, color: c.muted)),
            for (final (f, t, k) in [('DESK', kdT('غرفة المتابعة', 'Monitoring room'), 'DESK_BUSINESS'), ('VISION', kdT('الكاميرات الذكية', 'Smart cameras'), 'VISION_SMART')])
              () {
                final x = trials[f], over = x != null && (x['stopped'] != null || (x['end'] != null && kbAt(x['end']).isBefore(now)));
                return KvRow(t, sub: x == null ? kdT('متاحة', 'Available') : over ? kdT('استُخدمت', 'Used') : x['start'] == null ? kdT('جاهزة، تبدأ عند أول تشغيل', 'Ready, starts at the first use') : kdT('جارية حتى ${kvDay(kbAt(x['end']))}', 'Running until ${kvDay(kbAt(x['end']))}'), end: [
                  if (x == null) for (final b in (me['branches'] as List).take(4)) KbAct(KdIcons.target, b['name'], () async { await p.post('/bill/trial', {'product': k, 'branch': b['id']}); await p.refresh(); }),
                  if (x != null && !over) KbAct(KdIcons.eyeOff, kdT('إيقاف', 'Stop'), () async { await p.post('/bill/trial/stop', {'family': f}); await p.refresh(); }),
                ]);
              }(),
          ])),
      if ((me['orders'] as List).isNotEmpty) ...[
        const SizedBox(height: 8),
        KvCard(
            title: kdT('آخر الطلبات', 'Latest orders'),
            child: Column(children: [
              for (final o in (me['orders'] as List).reversed.take(6))
                KvRow('${kbSar(o['total'])} · ${kvDay(kbAt(o['made']))}', sub: '${kdT('مرجع', 'Reference')} ${o['ref'] ?? o['id']}', end: [
                  KvPill(status(o['status']), o['status'] == 'applied' ? kvGreen : o['status'] == 'failed' ? kvRed : kvAmber),
                  if (o['status'] == 'pending') KdBtn(icon: KdIcons.arrow, text: kdT('متابعة الدفع', 'Go on'), onTap: () => kbPay(context, p, o)),
                  if (o['status'] == 'pending') KbAct(KdIcons.eyeOff, kdT('إلغاء', 'Cancel'), () async { await p.post('/bill/order/cancel', {'id': o['id']}); await p.refresh(); }),
                ]),
            ])),
      ],
      for (final n in (me['notices'] as List).reversed.take(3)) Padding(padding: const EdgeInsets.only(top: 6), child: KvPill(kdT('تذكير (داخل البرنامج): باقي ${n['days']} يوم على نهاية ${n['kind'] == 'sub' ? 'الاشتراك' : 'التجربة'}', 'Reminder (in the program): ${n['days']} days left'), kvAmber)),
    ]);
  }

  static Widget _limits(KdColors c, int desk, int cams, int ana, Map use) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(spacing: 16, runSpacing: 4, children: [
        for (final (k, n, t) in [('desk', desk, kdT('شاشات المتابعة', 'Room screens')), ('cameras', cams, kdT('الكاميرات', 'Cameras')), ('analytics', ana, kdT('قنوات التحليل', 'Analysis channels'))])
          Text('$t: ${use[k] == null ? '' : '${use[k]['used']} / '}$n', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink)),
      ]));

  Future<void> _renew(BuildContext context, Map sub) => kvDialog(context, kdT('تجديد الاشتراك', 'Renew'), width: 420, (context, set) => Text(kdT('يُجدَّد الاشتراك بالسعر المتفق عليه: ${kbSar(sub['change']?['total'] ?? (sub['monthly'] as num) * (sub['term'] == 'annual' ? (p.catalog?['annualMonths'] ?? 10) : 1))}، وتبدأ الفترة الجديدة من نهاية الحالية.', 'It renews at the agreed price: ${kbSar(sub['change']?['total'] ?? (sub['monthly'] as num) * (sub['term'] == 'annual' ? (p.catalog?['annualMonths'] ?? 10) : 1))}. The new period begins when this one ends.'), style: const TextStyle(height: 1.7)), actions: (context, set) => [
        KbAct(KdIcons.shield, kdT('أوافق وأتابع الدفع', 'I agree, go to payment'), main: true, () async {
          final o = await p.post('/bill/renew', {'accept': true, 'method': 'mada'});
          await p.refresh();
          if (!context.mounted) return;
          final top = Navigator.of(context).context;
          Navigator.pop(context);
          await kbPay(top, p, o);
        })
      ]);

  Future<void> _auto(BuildContext context, Map sub, bool on) async {
    Future<void> set(bool v) async {
      await p.post('/bill/auto', {'on': v, 'accept': v});
      await p.refresh();
    }

    if (!on) return set(false).catchError(kvSay);
    await kvDialog(context, kdT('التجديد التلقائي', 'Renew by itself'), width: 420, (context, s) => Text(kdT('يُنشأ طلب التجديد قبل يوم من نهاية الفترة. يمكنك إيقافه في أي وقت من هنا.', 'The renewal order is made one day before the end. You can switch this off here at any time.'), style: const TextStyle(height: 1.7)), actions: (context, s) => [KbAct(KdIcons.shield, kdT('أوافق', 'I agree'), main: true, () async { await set(true); if (context.mounted) Navigator.pop(context); })]);
  }

  Future<void> _redeem(BuildContext context) {
    final t = TextEditingController();
    var b = '${p.me!['branches'][0]['id']}';
    return kvDialog(context, kdT('كود تفعيل', 'Activation code'), width: 420, (context, set) => Wrap(spacing: 8, runSpacing: 8, children: [KvField(t, kdT('الكود', 'Code'), ltr: true, width: 210), KvDrop<String>(label: kdT('الفرع', 'Branch'), value: b, items: {for (final x in p.me!['branches']) x['id']: x['name']}, onPick: (v) => set(() => b = v))]), actions: (context, set) => [KbAct(KdIcons.target, kdT('تفعيل', 'Activate'), main: true, () async { await p.post('/bill/redeem', {'code': t.text, 'branch': b}); await p.refresh(); if (context.mounted) Navigator.pop(context); })]);
  }

  Future<void> _invoices(BuildContext context) async {
    try {
      final l = await p.get('/bill/invoices') as List;
      if (!context.mounted) return;
      await kvDialog(context, kdT('الفواتير التجريبية', 'Laboratory invoices'), (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (l.isEmpty) Text(kdT('لا توجد فواتير', 'No invoices')),
            for (final i in l.reversed) KvRow('${i['no']} · ${kbSar(i['gross'])}', sub: kdT('الصافي ${kvMoney(i['net'])} · الضريبة ${kvMoney(i['vat'])} · الفترة ${kvDay(kbAt(i['period'][0]))} - ${kvDay(kbAt(i['period'][1]))}', 'Net ${kvMoney(i['net'])} · VAT ${kvMoney(i['vat'])} · period ${kvDay(kbAt(i['period'][0]))} - ${kvDay(kbAt(i['period'][1]))}')),
            Text(kdT('ليست فواتير ضريبية.', 'These are not tax invoices.'), style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
          ]));
    } catch (e) {
      kvSay(e);
    }
  }
}

/// The payment page of the laboratory. It never asks for a card number; the service alone says that something was paid.
Future<void> kbPay(BuildContext context, KbPlans p, Map order) {
  var o = order;
  final card = ['mada', 'apple_pay', 'visa', 'mastercard'].contains(o['method']);
  return kvDialog(context, kdT('الدفع (محاكاة)', 'Payment (simulated)'), width: 460, (context, set) {
    final c = KdColors.of(context), s = o['status'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(kbSar(o['total']), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: c.ink)),
      Text('${kdT('مرجع', 'Reference')}: ${o['ref'] ?? o['id']}', style: TextStyle(fontSize: 12.5, color: c.muted)),
      const SizedBox(height: 8),
      Align(alignment: AlignmentDirectional.centerStart, child: KvPill(KdMine.status(s), s == 'applied' ? kvGreen : s == 'failed' ? kvRed : kvAmber)),
      const SizedBox(height: 8),
      Text(
          switch (s) {
            'applied' => kdT('تم. المزايا متاحة الآن على الأجهزة المرتبطة دون إعادة تثبيت. لا تبدأ أي مشاهدة من تلقاء نفسها.', 'Done. The features are there now on the linked computers without a new installation. No viewing starts by itself.'),
            'failed' || 'cancelled' => kdT('لم يُخصم شيء ولم تتغير باقتك.', 'Nothing was charged and your plan did not change.'),
            _ => card ? kdT('هذه صفحة مزوّد دفع مصطنعة. لا تُطلب بيانات بطاقة ولا يُخصم مبلغ.', 'This stands in for a payment provider. No card details are asked for and nothing is charged.') : kdT('ينتظر الطلب مطابقة الإدارة. باقتك الحالية كما هي.', 'The order waits until KAYAN matches it. Your current plan stays as it is.')
          },
          style: TextStyle(fontSize: 13.5, height: 1.6, color: c.ink)),
      if (o['why'] != null) Text(kdT('السبب: رفض المزوّد العملية', 'Reason: the provider refused'), style: const TextStyle(color: kvRed)),
    ]);
  }, actions: (context, set) {
    Future<void> pay(String r) async {
      final n = await p.post('/bill/sim/pay', {'id': o['id'], 'result': r});
      await p.refresh();
      if (context.mounted) set(() => o = n);
    }

    return [
      if (o['status'] == 'pending' && card) ...[
        KbAct(KdIcons.eyeOff, kdT('محاكاة رفض', 'Play a refusal'), () => pay('failed')),
        KbAct(KdIcons.target, kdT('محاكاة دفع ناجح', 'Play a payment'), () => pay('paid'), main: true),
      ],
      if (o['status'] == 'pending' || o['status'] == 'paid') KbAct(KdIcons.refresh, kdT('الاستعلام عن الطلب', 'Ask about the order'), () async { final n = await p.get('/bill/order?id=${Uri.encodeQueryComponent(o['id'])}'); if (context.mounted) set(() => o = n); }),
      TextButton(onPressed: () => Navigator.pop(context), child: Text(kdT('إغلاق', 'Close'))),
    ];
  });
}

// ---------- what do I need ----------
class KbNeed {
  int desk, cameras, analytics;
  final Map<String, bool> more;
  KbNeed([this.desk = 0, this.cameras = 0, this.analytics = 0, Iterable<String> on = const []]) : more = {for (final k in keys) k: on.contains(k)};
  static const keys = ['pos', 'archive', 'supervisors', 'network', 'tasks', 'plus'];
  KbNeed copy() => KbNeed(desk, cameras, analytics, [for (final e in more.entries) if (e.value) e.key]);
  Map toJson() => {'desk': desk, 'cameras': cameras, 'analytics': analytics, ...more};
  static KbNeed of(Map j) => KbNeed(j['desk'], j['cameras'], j['analytics'], [for (final k in keys) if (j[k] == true) k]);
}

const kbPresets = <(String, String, int, int, int, List<String>)>[
  ('دعم فقط', 'Support only', 0, 0, 0, []),
  ('بقالة', 'Grocery', 1, 4, 0, ['pos', 'archive', 'network']),
  ('مقهى', 'Cafe', 2, 6, 1, ['pos', 'archive', 'network', 'tasks']),
  ('سوبرماركت', 'Supermarket', 4, 16, 2, ['pos', 'archive', 'network', 'tasks']),
  ('سلسلة فروع', 'Chain', 8, 16, 4, ['pos', 'archive', 'supervisors', 'network', 'tasks', 'plus']),
];

class KdChoose extends StatefulWidget {
  final KbPlans p;
  final VoidCallback onDone;
  const KdChoose(this.p, this.onDone, {Key? key}) : super(key: key);
  @override
  State<KdChoose> createState() => _KdChooseState();
}

class _KdChooseState extends State<KdChoose> {
  final needs = <String, KbNeed>{}, plans = <String, String?>{}, once = <String, Set<String>>{}, on = <String>{};
  final coupon = TextEditingController();
  String branch = '';
  int same = 1; // identical branches of somebody who has not signed in
  bool annual = false, busy = false;
  Map? q; // the offer, or the estimate
  Object? err;
  Timer? _wait;
  int _turn = 0;
  KbPlans get p => widget.p;
  bool get owner => p.me != null;
  List get branches => p.me?['branches'] ?? const [];
  KbNeed get n => needs.putIfAbsent(branch, KbNeed.new);

  @override
  void initState() {
    super.initState();
    for (final b in branches) {
      needs[b['id']] = b['need'] != null ? KbNeed.of(b['need']) : KbNeed();
    }
    branch = branches.isEmpty ? '' : branches.first['id'];
    on.add(branch);
    annual = p.me?['sub']?['term'] == 'annual' && p.me?['sub']?['status'] == 'active';
    _ask();
  }

  @override
  void dispose() {
    _wait?.cancel();
    coupon.dispose();
    super.dispose();
  }

  void _change(void Function() f) {
    _turn++; // an answer still on its way belongs to the choice before this one
    setState(() {
      f();
      busy = true;
    });
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 250), _ask);
  }

  Future<void> _ask() async {
    final t = ++_turn;
    setState(() => busy = true);
    Map? r;
    Object? e;
    try {
      r = owner
          ? await p.post('/bill/quote', {
              'branches': [for (final b in on) {'branch': b, 'need': needs[b]!.toJson(), if (plans[b] != null) 'plan': plans[b], if (once[b]?.isNotEmpty ?? false) 'once': once[b]!.toList()}],
              'term': annual ? 'annual' : 'monthly',
              if (coupon.text.trim().isNotEmpty) 'coupon': coupon.text.trim(),
            })
          : await p.estimate([{'n': same, 'need': n.toJson(), if (plans[branch] != null) 'plan': plans[branch]}], annual ? 'annual' : 'monthly');
    } catch (x) {
      e = x;
    }
    if (!mounted || t != _turn) return; // an older answer never covers a newer question
    setState(() {
      busy = false;
      q = r;
      err = e;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, b) {
        final wide = b.maxWidth > 860, left = _needs(context), right = _offer(context);
        return ListView(padding: const EdgeInsets.all(12), children: wide ? [Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 5, child: left), const SizedBox(width: 10), Expanded(flex: 4, child: right)])] : [left, const SizedBox(height: 10), right]);
      });

  Widget _count(String t, int v, int max, void Function(int) set) {
    final c = KdColors.of(context);
    return SizedBox(
        width: 172,
        child: KvLabel(
            t,
            Container(
                height: 34,
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.fieldBorder)),
                child: Row(children: [
                  IconButton(padding: EdgeInsets.zero, iconSize: 16, tooltip: kdT('إنقاص', 'Less'), onPressed: v > 0 ? () => _change(() => set(v - 1)) : null, icon: const Icon(Icons.remove)),
                  Expanded(child: Text('$v', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink))),
                  IconButton(padding: EdgeInsets.zero, iconSize: 16, tooltip: kdT('زيادة', 'More'), onPressed: v < max ? () => _change(() => set(v + 1)) : null, icon: const Icon(Icons.add)),
                ]))));
  }

  Widget _needs(BuildContext context) {
    final c = KdColors.of(context), lim = p.catalog!['limits'];
    void fit() {
      if (n.analytics > n.cameras) n.analytics = n.cameras;
      if (n.cameras == 0) n.more['archive'] = n.more['network'] = false;
      plans[branch] = null;
    }

    return KvCard(
        title: kdT('ماذا تحتاج في الفرع؟', 'What does the branch need?'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (branches.isNotEmpty) ...[
            Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final b in branches)
                FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(b['name'], style: TextStyle(fontWeight: b['id'] == branch ? FontWeight.w700 : FontWeight.w400)),
                    selected: on.contains(b['id']),
                    side: b['id'] == branch ? const BorderSide(color: kdCardGold, width: 1.6) : null,
                    onSelected: (_) => _change(() {
                          final id = '${b['id']}';
                          if (branch != id) {
                            branch = id;
                            on.add(id);
                          } else if (on.length > 1) {
                            on.remove(id);
                            branch = on.first;
                          }
                        })),
              if (on.length < branches.length) TextButton(onPressed: () => _change(() { for (final b in branches) { needs[b['id']] = n.copy(); on.add(b['id']); } }), child: Text(kdT('نفس الاختيار لكل الفروع', 'Same for every branch'))),
            ]),
            const SizedBox(height: 8),
          ] else ...[
            _count(kdT('عدد الفروع المتشابهة', 'Branches like this'), same, 999, (v) => same = math.max(1, v)),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 6, runSpacing: 6, children: [for (final x in kbPresets) ActionChip(visualDensity: VisualDensity.compact, label: Text(kdT(x.$1, x.$2)), onPressed: () => _change(() { needs[branch] = KbNeed(x.$3, x.$4, x.$5, x.$6); plans[branch] = null; }))]),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, children: [
            _count(kdT('شاشات حاسوب في المتابعة', 'Computer screens to watch'), n.desk, lim['desk'], (v) { n.desk = v; fit(); }),
            _count(kdT('كاميرات للعرض', 'Cameras to show'), n.cameras, lim['cameras'], (v) { n.cameras = v; fit(); }),
            _count(kdT('كاميرات للتحليل الذكي', 'Cameras to analyse'), n.analytics, math.min(lim['analytics'], n.cameras), (v) { n.analytics = v; fit(); }),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 2, children: [
            for (final (k, t) in [
              ('pos', kdT('تنبيهات الكاشير', 'Till alerts')), ('archive', kdT('استرجاع التسجيلات', 'Playback')), ('network', kdT('عرض عبر الشبكة أو مسجل', 'Network or recorder')), //
              ('supervisors', kdT('مشرفو الفروع والتقارير', 'Supervisors and reports')), ('tasks', kdT('المهام والتصعيد', 'Tasks and escalation')), ('plus', kdT('حساسات وموازين وقواعد بالعربية', 'Sensors, scales, Arabic rules')),
            ])
              KvSwitch(t, n.more[k]!, (k == 'archive' || k == 'network') && n.cameras == 0 ? null : (v) => _change(() { n.more[k] = v; plans[branch] = null; })),
          ]),
          if (owner) ...[
            const Divider(height: 18),
            KvLabel(kdT('خدمات تجهيز اختيارية، مرة واحدة', 'Optional set-up services, once'), Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in ['REMOTE_CAMERAS', 'REMOTE_DESK', 'CALIBRATION', 'FULL_BRANCH'])
                FilterChip(visualDensity: VisualDensity.compact, label: Text('${kbName(p, k)} · ${kbSar(p.catalog!['once'][k])}'), selected: once[branch]?.contains(k) ?? false, onSelected: (v) => _change(() { final s = once.putIfAbsent(branch, () => {}); if (!v) { s.remove(k); return; } if (k == 'FULL_BRANCH') s.clear(); else s.remove('FULL_BRANCH'); s.add(k); }))
            ])),
          ],
          const SizedBox(height: 6),
          Text(kdT('أكثر من ${lim['desk']} شاشة أو ${lim['cameras']} كاميرا أو ${lim['analytics']} قنوات تحليل للفرع: اطلب عرضاً خاصاً من كيان.', 'More than ${lim['desk']} screens, ${lim['cameras']} cameras or ${lim['analytics']} analysis channels in a branch: ask KAYAN for a special offer.'), style: TextStyle(fontSize: 12, color: c.muted)),
        ]));
  }

  static String ready(String s) => switch (s) {
        'available' => kdT('متاح تقنياً', 'Technically ready'), 'setup' => kdT('يحتاج إعداداً', 'Needs set-up'), 'incompatible' => kdT('غير متوافق', 'Not compatible'), 'permit' => kdT('بانتظار إذن', 'Needs a permit'), //
        'not_installed' => kdT('الميزة غير مثبتة', 'Not installed'), 'upgrade' => kdT('تحتاج ترقية', 'Needs a plan'), _ => kdT('لم يُفحص بعد', 'Not checked yet')
      };

  Widget _offer(BuildContext context) {
    final c = KdColors.of(context), x = q;
    final top = Row(children: [
      ChoiceChip(visualDensity: VisualDensity.compact, label: Text(kdT('شهري', 'Monthly')), selected: !annual, onSelected: (_) => _change(() => annual = false)),
      const SizedBox(width: 6),
      ChoiceChip(visualDensity: VisualDensity.compact, label: Text(kdT('سنوي: ادفع 10 أشهر من 12', 'Annual: pay 10 of 12 months')), selected: annual, onSelected: (_) => _change(() => annual = true)),
      const Spacer(),
      if (busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
    ]);
    if (x == null) return KvCard(title: kdT('الأوفر لاحتياجك', 'Best value for you'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, const SizedBox(height: 10), if (err != null) KvWhy(err!, again: _ask)]));
    final lines = (x['lines'] ?? x['groups']) as List, l = lines.firstWhere((l) => l['branch'] == branch, orElse: () => lines.first);
    final block = (x['blockers'] as List?) ?? const [], schedule = x['kind'] == 'schedule';
    final fits = [for (final o in l['options']) if (o['ok'] == true) o], free = l['total'] == 0;
    return KvCard(
        title: kdT('الأوفر لاحتياجك', 'Best value for you'),
        end: [KvPill(kdT('شامل الضريبة', 'VAT included'), kvGreen)],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          top,
          const SizedBox(height: 10),
          // the price of the choice before this one is neither read as this one's nor ordered
          IgnorePointer(key: const ValueKey('offer'), ignoring: busy, child: AnimatedOpacity(duration: const Duration(milliseconds: 120), opacity: busy ? .25 : 1, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(kbName(p, l['plan']), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.accentText)),
          for (final i in l['items']) Text('• ${kbName(p, i['key'])}${i['qty'] > 1 ? ' × ${i['qty']}' : ''}: ${kbSar(i['total'])}', style: TextStyle(fontSize: 13, height: 1.6, color: c.ink)),
          if ((l['covered'] as List?)?.isNotEmpty ?? false) KvPill(kdT('مشمول سابقاً ولن يُحسب مرة ثانية: ${(l['covered'] as List).map((k) => kbName(p, k)).join('، ')}', 'Already yours, not charged again: ${(l['covered'] as List).map((k) => kbName(p, k)).join(', ')}'), kvGreen),
          if (l['total'] > l['bestTotal']) KvPill(kdT('الأوفر ${kbName(p, l['best'])} بـ ${kbSar(l['bestTotal'])}', 'Cheaper: ${kbName(p, l['best'])} at ${kbSar(l['bestTotal'])}'), kvAmber),
          const SizedBox(height: 8),
          for (final o in fits)
            KvRow(kbName(p, o['id']), on: o['id'] == l['plan'], sub: o['id'] == l['best'] ? kdT('الأقل سعراً ويغطي كل اختياراتك', 'Lowest price that covers it all') : kdT('أعلى بـ ${kbSar(o['total'] - l['bestTotal'])}', '${kbSar(o['total'] - l['bestTotal'])} more'), end: [Text(kbSar(o['total']), style: TextStyle(fontWeight: FontWeight.w500, color: c.ink))], onTap: () => _change(() => plans[branch] = o['id'])),
          if (owner) ..._ready(c),
          const Divider(height: 18),
          if (!owner) ...[
            _sum(c, kdT('الإجمالي${annual ? ' السنوي' : ' الشهري'} لـ $same فرع', 'Total, ${annual ? 'per year' : 'per month'}, $same ${same == 1 ? 'branch' : 'branches'}'), x['total'], big: true),
            _sum(c, kdT('الصافي', 'Net'), x['net']),
            _sum(c, kdT('الضريبة', 'VAT'), x['vat']),
            Text(kdT('للطلب، سجّل دخول مالك الحساب من تبويب «اشتراكي».', 'To order, the account owner signs in under "My plan".'), style: TextStyle(fontSize: 12.5, color: c.muted)),
          ] else ...[
            if (schedule) Text(kdT('يُطبَّق عند نهاية الفترة الحالية ${kvDay(kbAt(x['start']))}. تبقى حقوقك كاملة حتى ذلك الوقت.', 'It applies when this period ends, ${kvDay(kbAt(x['start']))}. Your rights stay until then.'), style: TextStyle(fontSize: 13, height: 1.6, color: c.ink)),
            if ((x['lower'] as List).isNotEmpty) KvPill(kdT('ستنقص حدود أو مزايا عند التطبيق. التفاصيل في المراجعة.', 'Some limits or features will go down. See the review.'), kvAmber),
            _sum(c, schedule ? kdT('المستحق الآن', 'Due now') : kdT('الدفعة الأولى', 'First payment'), x['total'], big: true),
            _sum(c, kdT('التجديد في ${kvDay(kbAt(x['renewal']['at']))}', 'Renewal on ${kvDay(kbAt(x['renewal']['at']))}'), x['renewal']['total']),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [KvField(coupon, kdT('رمز خصم', 'Discount code'), ltr: true, onDone: (_) => _ask()), TextButton(onPressed: _ask, child: Text(kdT('تطبيق', 'Apply')))]),
            const SizedBox(height: 8),
            if (block.isNotEmpty) Text(kdT('لا يمكن الطلب قبل جاهزية البنود المعلّمة أعلاه. الترقية لا تصلح مشكلة تقنية؛ أزل البند أو جهّزه أولاً.', 'It cannot be ordered until the marked parts are ready. A bigger plan does not repair a technical problem; remove the part or set it up first.'), style: const TextStyle(fontSize: 13, height: 1.6, color: kvRed)),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (block.isEmpty && (schedule || x['payable'] == true)) KdBtn(icon: KdIcons.shield, main: true, text: kdT('مراجعة وموافقة', 'Review and agree'), onTap: () => _review(x)),
              KbAct(KdIcons.paste, kdT('طباعة العرض', 'Print the offer'), () => _print(x)),
            ]),
            if (block.isEmpty && free && !schedule && x['payable'] != true) Text(kdT('هذا الاختيار مجاني ومتاح لك الآن، ولا يحتاج طلباً.', 'This is free and already yours. There is nothing to order.'), style: TextStyle(fontSize: 13, color: c.muted)),
          ],
          if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(kvE(err!), style: const TextStyle(color: kvRed))),
          ]))),
        ]));
  }

  List<Widget> _ready(KdColors c) {
    final b = branches.firstWhere((b) => b['id'] == branch, orElse: () => null), r = b?['ready'] as Map?;
    if (r == null) return [];
    final want = [if (n.desk > 0) 'room', if (n.more['supervisors']!) 'supervisors', if (n.more['pos']!) 'pos_guard', if (n.cameras > 0) n.cameras > 1 || n.more['network']! ? 'live_grid' : 'live_local', if (n.more['archive']!) 'playback', if (n.analytics > 0) 'place_rules'];
    if (want.isEmpty) return [];
    return [
      const SizedBox(height: 8),
      Text(kdT('فحص الجاهزية قبل الشراء', 'Readiness before buying'), style: TextStyle(fontSize: 12.5, color: c.muted)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [for (final f in want) KvPill('${kbFeature(p, f)}: ${ready(r[f]['state'])}', switch (r[f]['state']) { 'available' => kvGreen, 'upgrade' => kdCardGold, _ => kvRed })]),
    ];
  }

  Widget _sum(KdColors c, String t, num v, {bool big = false}) => Padding(padding: const EdgeInsets.symmetric(vertical: 1), child: Row(children: [Expanded(child: Text(t, style: TextStyle(fontSize: big ? 14.5 : 13, color: big ? c.ink : c.muted))), Text(kbSar(v), style: TextStyle(fontSize: big ? 18 : 13.5, fontWeight: big ? FontWeight.w700 : FontWeight.w500, color: c.ink))]));

  Future<void> _print(Map x) async {
    final html = await p.get('/bill/print?id=${Uri.encodeQueryComponent(x['id'])}&lang=${kdIsAr() ? 'ar' : 'en'}', text: true) as String;
    final f = File('${kdDataFolder()}${Platform.pathSeparator}offer.html')..parent.createSync(recursive: true);
    f.writeAsStringSync(html);
    await kbShow(f.uri);
  }

  Future<void> _review(Map x) {
    var ok = false, auto = false, method = 'mada';
    final key = KbPlans.newKey(), schedule = x['kind'] == 'schedule'; // one key for this window: pressing twice is one order
    return kvDialog(context, kdT('المراجعة والموافقة', 'Review and agree'), width: 620, (context, set) {
      final c = KdColors.of(context);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final l in x['lines']) KvRow('${l['name']}: ${kbName(p, l['plan'])}', sub: [for (final i in l['items']) '${kbName(p, i['key'])}${i['qty'] > 1 ? ' × ${i['qty']}' : ''}'].join(' + '), end: [Text(kbSar(l['sum']))]),
        for (final o in x['once']) KvRow(kbName(p, o['key']), sub: kdT('مرة واحدة', 'Once'), end: [Text(kbSar(o['total']))]),
        if (x['coupon'] != null) KvRow(kdT('خصم', 'Discount'), end: [Text('- ${kbSar(x['coupon']['off'])}')]),
        for (final l in x['lower']) KvRow(l['from'] == null ? kdT('تتوقف: ${kbFeature(p, l['what'])}', 'Ends: ${kbFeature(p, l['what'])}') : kdT('ينقص ${_what(l['what'])} من ${l['from']} إلى ${l['to']}', '${_what(l['what'])} goes from ${l['from']} to ${l['to']}'), lead: const Icon(Icons.south, size: 14, color: kvAmber)),
        const Divider(),
        _sum(c, kdT('المستحق الآن', 'Due now'), x['total'], big: true),
        _sum(c, kdT('منه ضريبة', 'VAT in it'), x['vat']),
        _sum(c, kdT('المدة: ${kvDay(kbAt(x['start']))} - ${kvDay(kbAt(x['end']))} · التجديد', 'Period ${kvDay(kbAt(x['start']))} - ${kvDay(kbAt(x['end']))} · renewal'), x['renewal']['total']),
        const SizedBox(height: 8),
        if (!schedule)
          KvLabel(kdT('طريقة الدفع (محاكاة)', 'How to pay (simulated)'), Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (k, t) in [('mada', kdT('مدى', 'mada')), ('apple_pay', 'Apple Pay'), ('visa', 'Visa'), ('mastercard', 'Mastercard'), ('bank', kdT('تحويل بنكي', 'Bank transfer')), ('reseller', kdT('موزع', 'Reseller')), ('maintenance', kdT('عقد الصيانة', 'Maintenance contract'))])
              ChoiceChip(visualDensity: VisualDensity.compact, label: Text(t), selected: method == k, onSelected: (_) => set(() => method = k))
          ])),
        CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: auto, onChanged: (v) => set(() => auto = v!), title: Text(kdT('جدّد الاشتراك تلقائياً (اختياري، ويمكن إيقافه في أي وقت)', 'Renew by itself (optional, can be switched off at any time)'))),
        CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: ok, onChanged: (v) => set(() => ok = v!), title: Text(kdT('راجعت الفروع والمبلغ وموعد التجديد وأوافق', 'I have checked the branches, the amount and the renewal, and I agree'))),
        Text(kdT('الاشتراك لا يمنح إذن مشاهدة لأحد. الصلاحيات والتصاريح تُدار منفصلة.', 'A plan gives nobody the right to watch. Rights and permits are separate.'), style: TextStyle(fontSize: 12, color: c.muted)),
      ]);
    }, actions: (context, set) => [
          if (ok)
            KbAct(KdIcons.shield, schedule ? kdT('جدولة التغيير', 'Plan the change') : kdT('تأكيد الطلب', 'Confirm the order'), main: true, () async {
              final o = await p.post('/bill/order', {'key': key, 'quote': x['id'], 'total': x['total'], 'method': schedule ? null : method, 'autoRenew': auto, 'accept': true});
              await p.refresh();
              if (!context.mounted) return;
              final root = this.context;
              Navigator.pop(context);
              if (schedule) {
                kvSay(kdT('جُدول التغيير', 'The change is planned'));
              } else if (root.mounted) {
                await kbPay(root, p, o);
              }
              widget.onDone();
            })
        ]);
  }

  static String _what(String k) => switch (k) { 'desk' => kdT('عدد الشاشات', 'Screens'), 'cameras' => kdT('عدد الكاميرات', 'Cameras'), _ => kdT('قنوات التحليل', 'Analysis channels') };
}

/// Opens a file of ours in the browser, for printing.
Future<void> Function(Uri) kbShow = (u) async => await launchUrl(u);

// ---------- computers and limits ----------
class KdLimits extends StatelessWidget {
  final KbPlans p;
  const KdLimits(this.p, {Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), me = p.me;
    if (me == null) return Center(child: KvWhy(const KbError('owner_only')));
    final br = {for (final b in me['branches']) '${b['id']}': '${b['name']}'}, dev = [for (final d in me['devices']) if (d['revoked'] == null) d], old = [for (final d in me['devices']) if (d['revoked'] != null) d];
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final x in me['pending'])
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KvCard(
                title: kdT('طلب ربط ينتظر موافقتك', 'A computer waits for your yes'),
                child: KvRow('${x['name']} ← ${br[x['branch']]}', sub: '${x['device']}', end: [KbAct(KdIcons.shield, kdT('موافقة', 'Approve'), main: true, () async { await p.post('/bill/link/approve', {'id': x['id']}); await p.refresh(); })]))),
      KvCard(
          title: kdT('الأجهزة المرتبطة', 'Linked computers'),
          end: [KdBtn(icon: KdIcons.link, text: kdT('ربط هذا الجهاز', 'Link this computer'), onTap: () => _link(context, br, null))],
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (dev.isEmpty) Text(kdT('لا يوجد جهاز مرتبط. اربط جهاز المتابعة لتعمل عليه حدود الباقة.', 'No computer is linked. Link the monitoring computer so the plan works on it.'), style: TextStyle(color: c.muted)),
            for (final d in dev)
              KvRow('${d['name']}${d['id'] == p.device ? kdT(' (هذا الجهاز)', ' (this one)') : ''}', sub: '${br[d['branch']] ?? ''} · ${d['seen'] == null ? kdT('لم يتصل بعد', 'Not seen yet') : kvAgo(kbAt(me['now']).difference(kbAt(d['seen'])))}', end: [
                if (d['holdUntil'] != null) KvPill(kdT('تنتقل الحصة في ${kvDay(kbAt(d['holdUntil']))}', 'Share moves on ${kvDay(kbAt(d['holdUntil']))}'), kvAmber),
                if (d['id'] != p.device) TextButton(onPressed: () => _link(context, br, d), child: Text(kdT('استبدال بهذا الجهاز', 'Replace by this one'))),
                KbAct(KdIcons.eyeOff, kdT('إلغاء الربط', 'Unlink'), () async { await p.post('/bill/unlink', {'device': d['id']}); await p.refresh(); }),
              ]),
            if (old.isNotEmpty) Text(kdT('أُلغي ربط ${old.length} جهاز', '${old.length} computers were unlinked'), style: TextStyle(fontSize: 12, color: c.muted)),
          ])),
      const SizedBox(height: 8),
      for (final b in me['branches'])
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KvCard(
                title: b['name'],
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  KdMine._limits(c, b['limits']['desk'], b['limits']['cameras'], b['limits']['analytics'], b['usage']),
                  Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(kdT('اختيار ما يعمل ضمن الباقة:', 'Choose what works in the plan:'), style: TextStyle(fontSize: 12.5, color: c.muted)),
                    for (final (k, t) in [('desk', kdT('شاشات الغرفة', 'Room screens')), ('cameras', kdT('الكاميرات', 'Cameras')), ('analytics', kdT('قنوات التحليل', 'Analysis'))])
                      if (b['limits'][k] > 0) KdBtn(icon: KdIcons.gear, text: '$t${b['select'][k] == null ? '' : ' (${(b['select'][k] as List).length})'}', onTap: () => _select(context, b, k, t)),
                  ]),
                ]))),
      Text(kdT('عند نقص الحدود تختار ما يبقى يعمل. لا يُحذف شيء من إعداداتك، ولا يتأثر البيع أو الفوترة أو تسجيل الكاميرات الأصلي.', 'When limits go down you choose what keeps working. No setting is deleted, and selling, invoicing and the original camera recording are not touched.'), style: TextStyle(fontSize: 12.5, height: 1.6, color: c.muted)),
    ]);
  }

  Future<void> _link(BuildContext context, Map<String, String> br, Map? replaces) {
    var b = '${replaces?['branch'] ?? br.keys.first}';
    final name = TextEditingController(text: Platform.localHostname);
    return kvDialog(context, replaces == null ? kdT('ربط هذا الجهاز بفرع', 'Link this computer to a branch') : kdT('استبدال «${replaces['name']}»', 'Replace "${replaces['name']}"'), width: 460, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            KvDrop<String>(label: kdT('الفرع', 'Branch'), width: 190, value: b, items: br, onPick: (v) => replaces == null ? set(() => b = v) : null),
            KvField(name, kdT('اسم الجهاز', 'Name of the computer'), width: 190),
          ]),
          const SizedBox(height: 8),
          Text(replaces == null ? kdT('الربط يمنح الجهاز حدود باقة الفرع، ولا يمنحه إذن مشاهدة.', 'Linking gives the computer the limits of the branch, not a right to watch.') : kdT('يتوقف الجهاز السابق، وتنتقل الحصة إلى هذا الجهاز بعد تأكد توقفه أو انتهاء مهلة عمله دون اتصال.', 'The former computer stops, and its share moves here once it has stopped or its offline time is over.'), style: TextStyle(fontSize: 13, height: 1.6, color: KdColors.of(context).muted)),
        ]), actions: (context, set) => [
          KbAct(KdIcons.link, kdT('ربط', 'Link'), main: true, () async {
            // the owner is at this computer: the code is made, used and approved in one step. Elsewhere the code is typed.
            final r = await p.post('/bill/link', {'device': p.device, 'branch': b, if (replaces != null) 'replaces': replaces['id']});
            final id = await p.claim('${p.me!['org']}', '${r['code']}', name.text.trim());
            await p.post('/bill/link/approve', {'id': id});
            await p.refresh();
            if (context.mounted) Navigator.pop(context);
          })
        ]);
  }

  Future<void> _select(BuildContext context, Map b, String kind, String title) {
    final max = b['limits'][kind] as int, had = (b['select'][kind] as List?)?.cast<String>(), pick = {...?had};
    final all = <String, String>{
      if (kind == 'desk') ...{for (final e in kdWallKnown().entries) e.key: e.value} else for (final s in kvNow?.sources ?? const []) for (final c in s.channels) c.id: '${s.name} · ${c.name}',
      for (final x in pick) if (kind == 'desk' ? !kdWallKnown().containsKey(x) : !(kvNow?.sources ?? const []).any((s) => s.channels.any((c) => c.id == x))) x: kdT('مضاف على كمبيوتر آخر', 'Added on another computer'),
    };
    return kvDialog(context, title, width: 460, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(kdT('اختر حتى $max. المختار ${pick.length}.', 'Choose up to $max. Chosen: ${pick.length}.')),
          if (all.isEmpty) Text(kdT('لا توجد أجهزة مضافة على هذا الكمبيوتر بعد', 'No devices were added on this computer yet'), style: TextStyle(color: KdColors.of(context).muted)),
          for (final e in all.entries) CheckboxListTile(dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, title: Text(e.value), value: pick.contains(e.key), onChanged: (v) => set(() => v! ? (pick.length < max ? pick.add(e.key) : kvSay(const KbError('limit'))) : pick.remove(e.key))),
        ]), actions: (context, set) => [
          KbAct(KdIcons.target, kdT('حفظ', 'Save'), main: true, () async { await p.post('/bill/select', {'branch': b['id'], 'kind': kind, 'list': pick.toList()}); await p.refresh(); if (context.mounted) Navigator.pop(context); })
        ]);
  }
}
