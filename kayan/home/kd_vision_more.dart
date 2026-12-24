// KAYAN DESK cameras, the pages behind the picture: adding a camera, devices and health, smart rules, privacy, and
// what the shop did. Every button asks KvService, and the service decides.
import 'dart:math' as math;



import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/vision/kv_analysis.dart' show KvRect;
import 'package:flutter_hbb/kayan/vision/kv_builder.dart';
import 'package:flutter_hbb/kayan/vision/kv_business.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_engine.dart';
import 'package:flutter_hbb/kayan/vision/kv_notify.dart';
import 'package:flutter_hbb/kayan/vision/kv_ready.dart';
import 'package:flutter_hbb/kayan/vision/kv_rules.dart';
import 'package:flutter_hbb/kayan/vision/kv_scenarios.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';

const _plus = '<path d="M12 4.500v15M4.500 12h15"/>';
const _x = '<path d="M5 5l14 14M19 5L5 19"/>';

(String, Color) kvCapText(KvCap c) => switch (c) {
      KvCap.tested => (kdT('مُختبرة', 'Tested'), kvGreen),
      KvCap.partial => (kdT('جزئية', 'Partial'), kvAmber),
      KvCap.unsupported => (kdT('غير مدعومة', 'Not supported'), kvGrey),
      KvCap.untested => (kdT('لم تُختبر', 'Not tested'), kvGrey),
      KvCap.waiting => (kdT('بانتظار صلاحية', 'Needs a right'), kvAmber),
    };
const _ability = {'live': ('البث الرئيسي', 'Main stream'), 'sub': ('البث الفرعي', 'Sub stream'), 'archive': ('الأرشيف', 'Archive'), 'events': ('الأحداث', 'Events'), 'clock': ('الساعة', 'Clock')};
const _kinds = {KvKind.ip: ('كاميرا IP', 'IP camera'), KvKind.recorder: ('مسجل NVR / DVR', 'NVR / DVR recorder'), KvKind.encoder: ('كاميرا قديمة عبر مشفّر', 'Analog through an encoder'), KvKind.vendor: ('كاميرا تطبيق (Wi-Fi مغلقة)', 'App camera (closed Wi-Fi)'), KvKind.battery: ('كاميرا بطارية', 'Battery camera')};
const _uses = {KvZoneUse.till: ('كاشير', 'Till'), KvZoneUse.shelf: ('رف', 'Shelf'), KvZoneUse.queue: ('طابور', 'Queue'), KvZoneUse.service: ('خدمة', 'Service'), KvZoneUse.aisle: ('ممر', 'Aisle'), KvZoneUse.kitchen: ('مطبخ', 'Kitchen'), KvZoneUse.receiving: ('استلام', 'Receiving'), KvZoneUse.restricted: ('منطقة مقيدة', 'Restricted')};

Widget kvCaps(KvChannel c) => Wrap(spacing: 5, runSpacing: 4, children: [
      for (final a in kvAbilities)
        () {
          final v = c.caps[a];
          final (w, col) = kvCapText(v?.$1 ?? KvCap.untested);
          return Tooltip(message: [v?.$2 ?? '', if (v?.$3 != null) '${kvDay(v!.$3!)} ${kvTime(v.$3!, sec: false)}'].where((e) => e.isNotEmpty).join('\n'), child: KvPill('${kdT(_ability[a]!.$1, _ability[a]!.$2)}: $w', col));
        }()
    ]);

// ---------- add a camera: source, abilities, names ----------
Future<void> kvAddSource(BuildContext context, KvService x) async {
  final host = TextEditingController(), port = TextEditingController(text: '80'), user = TextEditingController(), pass = TextEditingController(), path = TextEditingController(), name = TextEditingController();
  final shop = TextEditingController(), prefix = TextEditingController(text: kdT('كاميرا', 'Camera')), names = <String, TextEditingController>{}, pick = <String>{};
  var kind = KvKind.recorder, step = 0, busy = false, more = false, said = '', branch = x.engine.branches.values.where((b) => !b.lab).firstOrNull?.id ?? '';
  KvSource? found;
  Object? err;
  await kvDialog(context, kdT('إضافة كاميرا أو مسجل', 'Add a camera or recorder'), width: 720, (context, set) {
    final c = KdColors.of(context), closed = kind == KvKind.vendor || kind == KvKind.battery;
    final titles = [kdT('الجهاز', 'Device'), kdT('القدرات', 'Abilities'), kdT('الأسماء والربط', 'Names and links')];
    final head = Row(children: [
      for (var i = 0; i < 3; i++) ...[
        CircleAvatar(radius: 11, backgroundColor: i <= step ? const Color(0xFF6B3580) : c.border, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: i <= step ? Colors.white : c.ink))),
        const SizedBox(width: 5),
        Flexible(child: Text(titles[i], overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: i == step ? FontWeight.w700 : FontWeight.w400, color: c.ink))),
        if (i < 2) Expanded(child: Divider(indent: 8, endIndent: 8, color: c.border)),
      ]
    ]);
    Widget body;
    if (step == 0) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // said before the fields are filled in, not after the test refuses them
        if (!kKvRealSources) ...[
          Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: kvAmber.withOpacity(0.12), borderRadius: BorderRadius.circular(8), border: Border.all(color: kvAmber.withOpacity(0.5))),
              child: Text(kdT('الكاميرات الحقيقية مقفلة في هذه النسخة حتى تكتمل الموافقات، ولن ينجح اختبار الجهاز الآن.', 'Real cameras are locked in this version until the permits are complete. Testing a device will not succeed yet.'), style: TextStyle(fontSize: 13, height: 1.5, color: c.ink))),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          KvDrop<KvKind>(label: kdT('النوع', 'Kind'), width: 210, value: kind, items: {for (final e in _kinds.entries) e.key: kdT(e.value.$1, e.value.$2)}, onPick: (v) => set(() => kind = v)),
          KvDrop<String>(label: kdT('الفرع', 'Branch'), width: 170, value: branch, items: {for (final b in x.engine.branches.values) if (!b.lab && x.myBranches.containsKey(b.id)) b.id: b.name, '': kdT('+ فرع جديد', '+ New branch')}, onPick: (v) => set(() => branch = v)),
          if (branch.isEmpty) KvField(shop, kdT('اسم الفرع', 'Branch name')),
          KvField(name, kdT('اسم الجهاز', 'Name of the device')),
        ]),
        const SizedBox(height: 10),
        if (closed)
          Text(kdT('هذا النوع لا يعطي بثاً مفتوحاً، ولا يمكن إضافته دون واجهة رسمية مرخصة من الشركة المصنّعة. يبقى تسجيله في تطبيقه كما هو.', 'This kind gives no open stream and cannot be added without the maker’s official, licensed interface. Its own app keeps recording as before.'), style: TextStyle(fontSize: 13.5, height: 1.6, color: c.ink))
        else ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            KvField(host, kdT('العنوان داخل الشبكة', 'Address in the network'), ltr: true, width: 170),
            KvField(port, kdT('المنفذ', 'Port'), ltr: true, width: 76),
            KvField(user, kdT('مستخدم للمشاهدة فقط', 'View-only user'), ltr: true),
            KvField(pass, kdT('كلمة المرور', 'Password'), ltr: true, secret: true),
          ]),
          const SizedBox(height: 6),
          Text(kdT('المستخدم وكلمة المرور من الجهاز نفسه (الكاميرا أو المسجل)، وليسا من حساب كيان.', 'The user and password are those of the device itself (camera or recorder), not of your KAYAN account.'), style: TextStyle(fontSize: 12, color: c.muted)),
          const SizedBox(height: 6),
          // few need it; a path already written is never hidden
          if (more || path.text.isNotEmpty)
            KvField(path, kdT('مسار البث (للكاميرا بلا ONVIF)', 'Stream path (camera without ONVIF)'), ltr: true, width: 230)
          else
            TextButton(onPressed: () => set(() => more = true), child: Text(kdT('خيارات إضافية', 'More options'))),
          const SizedBox(height: 6),
          Text(kdT('لا يبحث البرنامج في شبكتك ولا يجرّب كلمات مرور. تُحفظ كلمة المرور مشفّرة لحساب ويندوز هذا فقط.', 'The program never scans your network and never tries passwords. The password is kept encrypted for this Windows account only.'), style: TextStyle(fontSize: 12, color: c.muted)),
        ],
      ]);
    } else if (step == 1) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${found!.maker} ${found!.model} ${found!.firmware}'.trim(), textDirection: TextDirection.ltr, style: TextStyle(color: c.muted)),
        for (final ch in found!.channels)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                Checkbox(value: pick.contains(ch.id), onChanged: (v) => set(() => v == true ? pick.add(ch.id) : pick.remove(ch.id))),
                SizedBox(width: 110, child: Text(ch.name, overflow: TextOverflow.ellipsis)),
                Expanded(child: kvCaps(ch)),
              ])),
        const SizedBox(height: 8),
        Text(kdT('«مُختبرة» تعني أن عينة قُرئت فعلاً الآن من هذا الجهاز. مرّر على أي بند لترى السبب. فحص جاهزية الموقع يظهر بعد رسم المكان من «الأجهزة وصحة النظام».', '"Tested" means a sample was really read from this device just now. Hover for the reason. Readiness of a place is checked after you draw it, in "Devices and health".'), style: TextStyle(fontSize: 12, height: 1.6, color: c.muted)),
      ]);
    } else {
      final keep = found!.channels.where((e) => pick.contains(e.id)).toList();
      final lab = found!.lab;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          KvField(prefix, kdT('تسمية دفعة واحدة', 'Name all at once'), width: 190),
          KdBtn(icon: KdIcons.paste, text: kdT('تطبيق مع ترقيم', 'Apply, numbered'), onTap: () => set(() {
                for (var i = 0; i < keep.length; i++) {
                  names[keep[i].id]!.text = '${prefix.text.trim()} ${'${i + 1}'.padLeft(2, '0')}';
                }
              })),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [for (var i = 0; i < keep.length; i++) KvField(names[keep[i].id]!, '${branch.isEmpty ? shop.text : x.engine.branches[branch]?.name ?? ''} ← ${kdT('القناة', 'Channel')} ${i + 1}', width: 200)]),
        const SizedBox(height: 10),
        KvCard(
            title: kdT('ما الذي سيعمل؟', 'What will run?'),
            child: Text(
                kdT(
                    '• تُحفظ ${keep.length} قناة. لا يبدأ أي بث أو تحليل حتى تفتحه بنفسك.\n• البث المباشر: للمالك ومن منحته صلاحية البث في هذا الفرع. المراجعة: لمن يملك صلاحيتها.\n• ${lab ? 'جهاز مختبر: يعمل على هذا الكمبيوتر فقط.' : 'كاميرا حقيقية: لا تُفتح قبل توثيق الموافقة النظامية للفرع واعتماد كيان للطراز.'}\n• التسجيل الأصلي في الجهاز لا يتغير.',
                    '• ${keep.length} channels are saved. No stream or analysis starts until you open it.\n• Live: the owner, and those you gave the live right in this branch. Review: those with that right.\n• ${lab ? 'A laboratory device: works on this computer only.' : 'A real camera: it is not opened before the branch permit is recorded and KAYAN approved the model.'}\n• The original recording on the device is not changed.'),
                style: TextStyle(fontSize: 13, height: 1.7, color: c.ink))),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      const SizedBox(height: 14),
      body,
      if (busy) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 8), Text(said)])),
      if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(kvE(err!), style: const TextStyle(color: kvRed, height: 1.5))),
    ]);
  }, actions: (context, set) {
    String place() {
      if (branch.isNotEmpty) return branch;
      if (shop.text.trim().isEmpty) throw const KvRefused('branch', 'اكتب اسم الفرع', 'Write the branch name');
      return branch = kvId('b');
    }

    return [
      if (step > 0) TextButton(onPressed: busy ? null : () => set(() => step--), child: Text(kdT('السابق', 'Back'))),
      if (step == 0 && kind != KvKind.vendor && kind != KvKind.battery)
        KdBtn(
            icon: KdIcons.target,
            main: true,
            text: kdT('اختبار الجهاز', 'Test the device'),
            onTap: () async {
              if (busy) return;
              set(() {
                busy = true;
                err = null;
                said = '';
              });
              try {
                final b = place();
                // the name is shown only after a successful test, the branch exists only then too
                found = await x.probe(branch: b, name: name.text.trim().isEmpty ? host.text.trim() : name.text.trim(), kind: kind, host: host.text.trim(), port: int.tryParse(port.text.trim()) ?? 80, user: user.text.trim(), password: pass.text, path: path.text.trim(), step: (ar, en) => set(() => said = kdT(ar, en)));
                pick
                  ..clear()
                  ..addAll([for (final c in found!.channels) c.id]);
                names.addAll({for (final c in found!.channels) c.id: TextEditingController(text: c.name)});
                step = 1;
              } catch (e) {
                err = e;
                if (e is KvRefused && e.code == 'device') more = true; // the message asks for the stream path
              }
              if (context.mounted) set(() => busy = false);
            }),
      if (step == 1) KdBtn(icon: KdIcons.target, main: true, text: kdT('التالي', 'Next'), onTap: () => pick.isEmpty ? set(() => err = const KvRefused('none', 'اختر قناة واحدة على الأقل', 'Choose at least one channel')) : set(() { err = null; step = 2; })),
      if (step == 2)
        KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
          final f = found!;
          f.channels.removeWhere((c) => !pick.contains(c.id));
          for (final c in f.channels) {
            if (names[c.id]!.text.trim().isNotEmpty) c.name = names[c.id]!.text.trim();
          }
          if (kvTry(() {
            if (!x.engine.branches.containsKey(f.branch)) x.engine.branches[f.branch] = KvBranch(f.branch, shop.text.trim());
            x.addSource(f, pass.text);
          }, kdT('أُضيف الجهاز', 'The device was added'))) Navigator.pop(context);
        }),
    ];
  });
  pass.clear();
}

// ---------- devices and health ----------
class KvDevicesPage extends StatelessWidget {
  final KvService x;
  const KvDevicesPage(this.x, {Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    if (!x.gate.may(x.me, KvPerm.health)) return const KdPanel(child: KvWhy(KvRefused('permission', 'صحة الكاميرات غير متاحة لدورك', 'Camera health is not part of your role')));
    final edit = x.gate.may(x.me, KvPerm.devices), now = DateTime.now().toUtc();
    final src = [for (final s in x.sources) if (x.gate.may(x.me, KvPerm.health, branch: s.branch)) s];
    return ListView(padding: const EdgeInsets.all(8), children: [
      if (edit)
        KvCard(
            title: kdT('الأجزاء (كل جزء مستقل)', 'Parts (each one by itself)'),
            child: Wrap(spacing: 18, runSpacing: 4, children: [
              for (final f in kvFeatures.entries)
                if (f.key != 'lab' || kvLabAllowed) KvSwitch(kdT(f.value.$1, f.value.$2), x.features[f.key] == true, (v) => kvTry(() => x.feature(f.key, v))),
            ])),
      const SizedBox(height: 8),
      KvCard(
          title: kdT('يعمل الآن', 'Running now'),
          child: Text(kdT('${x.openStreams} بث مفتوح · ${x.watching.length} قناة تُحلَّل · الحد على هذا الجهاز ${x.budget} (البث الرئيسي أو التسجيل يُحسب 4)', '${x.openStreams} open streams · ${x.watching.length} channels analysed · limit of this computer ${x.budget} (a main stream or recording counts 4)'), style: TextStyle(fontSize: 13.5, color: c.ink))),
      const SizedBox(height: 8),
      if (src.isEmpty) KvFirst(x),
      for (final s in src)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KvCard(
                title: '${x.engine.branches[s.branch]?.name ?? ''} · ${s.name}',
                end: [
                  Text('${s.maker} ${s.model}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.muted)),
                  if (s.lab) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: KvPill(kdT('مختبر', 'Lab'), kdCardGold)),
                  if (edit && !s.lab) TextButton(onPressed: () => _remove(context, s), child: Text(kdT('إزالة', 'Remove'))),
                ],
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final ch in s.channels) ...[
                    Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      SizedBox(width: 130, child: Text(ch.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w500, color: c.ink))),
                      kvCaps(ch),
                      if (edit) ...[
                        KvSwitch(kdT('تحليل للقواعد', 'Analyse for rules'), x.watching.contains(ch.id), (v) async {
                          if (!v) return kvUnwatch(x, ch.id);
                          try {
                            await kvWatch(x, ch.id);
                          } catch (e) {
                            kvSay(e);
                          }
                        }),
                        TextButton(onPressed: () => kvDrawZone(context, x, s, ch), child: Text(kdT('+ مكان', '+ Place'))),
                      ],
                    ]),
                    for (final z in x.zones.where((z) => z.channel == ch.id && z.activeAt(now))) _zone(context, z, s, ch, edit),
                    const Divider(height: 14),
                  ],
                ]))),
      if (x.engine.conflicts.isNotEmpty) KvCard(title: kdT('تعارضات في البيانات', 'Conflicting data'), child: Text(kdT('${x.engine.conflicts.length} حدث وصل بنفس الرقم ومحتوى مختلف. لم يُستبدل أي منها.', '${x.engine.conflicts.length} events came with the same number and other content. None replaced the other.'))),
    ]);
  }

  Widget _zone(BuildContext context, KvZone z, KvSource s, KvChannel ch, bool edit) {
    final r = x.site(z);
    final off = !x.watching.contains(ch.id); // nobody asked for its analysis: that is not a fault
    final (w, col) = off ? (kdT('التحليل متوقف', 'Analysis is off'), kvGrey) : switch (r.state) { KvReady.ready => (kdT('جاهزة تقنياً', 'Technically ready'), kvGreen), KvReady.calibrate => (kdT('تحتاج معايرة', 'Needs calibration'), kvAmber), KvReady.unavailable => (kdT('غير متاحة', 'Not available'), kvRed) };
    return KvRow('${kdT(_uses[z.use]!.$1, _uses[z.use]!.$2)}: ${z.name}',
        sub: off ? kdT('شغّل «تحليل للقواعد» لقياس هذا المكان', 'Turn on "Analyse for rules" to measure this place') : r.state == KvReady.ready ? kdT('منذ ${kvDay(z.from)}', 'Since ${kvDay(z.from)}') : kdT(r.fixAr, r.fixEn),
        lead: const SizedBox(width: 12),
        end: [
          Tooltip(message: [for (final p in r.points) '${p.$1 ? '✓' : '✗'} ${kdT(p.$2, p.$3)}'].join('\n'), child: KvPill(w, col)),
          if (edit) TextButton(onPressed: () => kvTry(() => x.calibrate(z), kdT('حُفظت الصورة المرجعية', 'Reference saved')), child: Text(kdT('معايرة', 'Calibrate'))),
          if (edit) TextButton(onPressed: () => kvDrawZone(context, x, s, ch, old: z), child: Text(kdT('إعادة الرسم', 'Redraw'))),
        ]);
  }

  void _remove(BuildContext context, KvSource s) => kvDialog(context, kdT('إزالة «${s.name}»؟', 'Remove "${s.name}"?'), width: 420, (context, set) => Text(kdT('يُزال الربط وكلمة المرور من هذا الجهاز فقط. الكاميرا وتسجيلاتها لا تتغير، وتبقى الحالات السابقة.', 'Only the link and the password on this computer are removed. The camera and its recordings do not change, and earlier cases stay.'), style: const TextStyle(height: 1.6)), actions: (context, set) => [
        KdBtn(icon: _x, main: true, text: kdT('إزالة', 'Remove'), onTap: () {
          kvTry(() => x.removeSource(s));
          Navigator.pop(context);
        })
      ]);
}

/// Draws a place on the grey picture the analysis itself uses.
Future<void> kvDrawZone(BuildContext context, KvService x, KvSource s, KvChannel ch, {KvZone? old}) async {
  final name = TextEditingController(text: old?.name ?? ''), sku = TextEditingController(text: old?.subject ?? '');
  var use = old?.use ?? KvZoneUse.shelf;
  Rect? r = old == null ? null : Rect.fromLTWH(old.area.x, old.area.y, old.area.w, old.area.h);
  Offset? a;
  await kvDialog(context, old == null ? kdT('رسم مكان على «${ch.name}»', 'Draw a place on "${ch.name}"') : kdT('إعادة رسم «${old.name}»', 'Redraw "${old.name}"'), width: 700, (context, set) {
    final c = KdColors.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (old == null)
        Wrap(spacing: 8, runSpacing: 6, children: [
          KvField(name, kdT('الاسم، مثل: رف الحليب', 'Name, like: milk shelf')),
          KvDrop<KvZoneUse>(label: kdT('النوع', 'Kind'), value: use, items: {for (final e in _uses.entries) e.key: kdT(e.value.$1, e.value.$2)}, onPick: (v) => set(() => use = v)),
          KvField(sku, kdT('رمز الصنف أو رقم الكاشير', 'Item code or till number'), ltr: true),
        ]),
      const SizedBox(height: 8),
      AspectRatio(
          aspectRatio: 16 / 9,
          child: LayoutBuilder(builder: (context, b) {
            Offset at(Offset p) => Offset((p.dx / b.maxWidth).clamp(0, 1), (p.dy / b.maxHeight).clamp(0, 1));
            return Stack(fit: StackFit.expand, children: [
              KvTileView(s: x, source: s, channel: ch),
              GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => set(() { a = at(d.localPosition); r = null; }),
                  onPanUpdate: (d) => set(() => r = Rect.fromPoints(a!, at(d.localPosition))),
                  child: CustomPaint(painter: _Frame(r))),
            ]);
          })),
      const SizedBox(height: 6),
      Text(kdT('اسحب لرسم المستطيل. عند تغيير زاوية الكاميرا أعد الرسم: يبدأ مكان جديد ويبقى القديم بتاريخه.', 'Drag to draw. When the camera turns, draw again: a new place starts and the old one keeps its dates.'), style: TextStyle(fontSize: 12, color: c.muted)),
    ]);
  }, actions: (context, set) => [
        KdBtn(icon: KdIcons.target, main: true, text: old == null ? kdT('حفظ', 'Save') : kdT('حفظ ومعايرة', 'Save and calibrate'), onTap: () {
          final q = r;
          if (q == null || q.width < .03 || q.height < .03) return kvSay(kdT('ارسم المكان أولاً', 'Draw the place first'));
          if (old == null && name.text.trim().isEmpty) return kvSay(kdT('اكتب اسم المكان', 'Write a name'));
          final area = KvRect(q.left, q.top, q.width, q.height);
          if (kvTry(() => old != null
              ? x.calibrate(old, area: area)
              : x.addZone(KvZone(id: kvId('z'), branch: s.branch, channel: ch.id, name: name.text.trim(), use: use, area: area, subject: sku.text.trim(), from: DateTime.now().toUtc())))) Navigator.pop(context);
        })
      ]);
}

class _Frame extends CustomPainter {
  final Rect? r;
  const _Frame(this.r);
  @override
  void paint(Canvas canvas, Size s) {
    if (r == null) return;
    final q = Rect.fromLTRB(r!.left * s.width, r!.top * s.height, r!.right * s.width, r!.bottom * s.height);
    canvas.drawRect(q, Paint()..color = kdCardGold.withOpacity(.22));
    canvas.drawRect(q, Paint()..color = kdCardGold..style = PaintingStyle.stroke..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_Frame o) => o.r != r;
}

// ---------- rules ----------
(String, Color) kvRuleStateText(KvRuleState s) => switch (s) {
      KvRuleState.off => (kdT('معطلة', 'Off'), kvGrey),
      KvRuleState.test => (kdT('اختبار بلا إرسال', 'Silent test'), kvAmber),
      KvRuleState.alert => (kdT('تنبيه', 'Alert'), kvGreen),
      KvRuleState.task => (kdT('تنبيه ومهمة', 'Alert and task'), kvGreen),
      KvRuleState.needsPermit => (kdT('بانتظار موافقة', 'Waits for a permit'), kvAmber),
      KvRuleState.weakSource => (kdT('متوقفة لأن إشارة الجهاز ضعيفة', 'Paused: weak signal from the device'), kvRed),
    };
const kvTemplates = {
  'grocery': ('بقالة', 'Grocery', ['R01', 'R02', 'R04', 'R09', 'R21', 'R22', 'R24']),
  'market': ('سوبرماركت', 'Supermarket', ['R01', 'R02', 'R04', 'R06', 'R07', 'R08', 'R09', 'R11', 'R14', 'R19', 'R21', 'R22', 'R23', 'R24', 'R34', 'R36']),
  'food': ('مطعم ومقهى', 'Restaurant and cafe', ['R01', 'R02', 'R04', 'R17', 'R18', 'R21', 'R22', 'R24', 'R34']),
  'store': ('مستودع', 'Warehouse', ['R14', 'R19', 'R21', 'R22', 'R35', 'R36']),
};

class KvRulesPage extends StatefulWidget {
  final KvService x;
  const KvRulesPage(this.x, {Key? key}) : super(key: key);
  @override
  State<KvRulesPage> createState() => _KvRulesPageState();
}

class _KvRulesPageState extends State<KvRulesPage> {
  String code = 'R09', find = '';
  KvRuleSetting? draft;
  KvExample? shown;
  KvService get x => widget.x;

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    if (!x.gate.may(x.me, KvPerm.rules)) return const KdPanel(child: KvWhy(KvRefused('permission', 'إعداد القواعد غير متاح لدورك', 'Setting up rules is not part of your role')));
    final list = [for (final r in kvRules) if (find.isEmpty || '${r.code} ${r.ar} ${r.en}'.toLowerCase().contains(find.toLowerCase())) r];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (x.features['rules'] != true)
        Container(
            color: kvAmber.withOpacity(.16),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(children: [
              Expanded(child: Text(kdT('محرك القواعد متوقف، فلا تصدر أي تنبيهات. اختياراتك محفوظة.', 'The rule engine is off, so there are no alerts. Your choices are kept.'), style: const TextStyle(fontSize: 13))),
              TextButton(onPressed: () => kvTry(() => x.feature('rules', true)), child: Text(kdT('تشغيل القواعد', 'Switch rules on'))),
            ])),
      Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
          child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            KdBtn(icon: KdIcons.paste, main: true, text: kdT('اكتب قاعدة بالعربية', 'Write a rule in Arabic'), onTap: () => _write()),
            Text(kdT('قوالب:', 'Templates:'), style: TextStyle(fontSize: 13, color: c.muted)),
            for (final t in kvTemplates.entries) ActionChip(visualDensity: VisualDensity.compact, label: Text(kdT(t.value.$1, t.value.$2)), onPressed: () => _template(t.value.$3)),
            if (x.engine.notices.list.any((n) => n.waiting)) KvPill(kdT('${x.engine.notices.list.where((n) => n.waiting).length} بانتظار الرد', '${x.engine.notices.list.where((n) => n.waiting).length} waiting for an answer'), kvAmber),
            TextButton(onPressed: _inbox, child: Text(kdT('سجل الإشعارات والكتم', 'Notices and quiet times'))),
          ])),
      Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
            width: 330,
            child: Column(children: [
              Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 4), child: SizedBox(height: 32, child: TextField(onChanged: (v) => setState(() => find = v), style: const TextStyle(fontSize: 13.5), decoration: InputDecoration(isDense: true, hintText: kdT('بحث في ${kvRules.length} قاعدة', 'Search ${kvRules.length} rules'), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)))))),
              Expanded(
                  child: ListView(padding: const EdgeInsets.symmetric(horizontal: 6), children: [
                for (final v in x.engine.variants) KvRow(v.title, sub: '${v.code} · ${_stageText(v.stage)} · ${kdT('نسخة', 'revision')} ${v.revision}', on: code == v.id, lead: const Icon(Icons.edit_note, size: 18, color: kdCardGold), onTap: () => _pick(v.id)),
                for (final r in list)
                  () {
                    final (w, col) = kvRuleStateText(x.engine.stateOf(r.code));
                    return KvRow(kdT(r.ar, r.en), sub: '${r.code} · $w', on: code == r.code, onTap: () => _pick(r.code), lead: Icon(Icons.circle, size: 9, color: col), end: [
                      KvSwitch('', x.engine.settings[r.code]!.on, (v) => kvTry(() {
                            x.engine.change(x.me, r.code, x.engine.settings[r.code]!.copy()..on = v, v ? 'on' : 'off');
                            x.touch();
                            if (code == r.code) draft = null;
                          }), tip: kdT('${r.ar}: تشغيل أو إيقاف', '${r.en}: on or off'))
                    ]);
                  }(),
              ])),
            ])),
        Expanded(child: Padding(padding: const EdgeInsetsDirectional.only(end: 8, bottom: 8), child: kvRuleOf.containsKey(code) ? _one(c, kvRuleOf[code]!) : _own(c))),
      ])),
    ]);
  }

  void _pick(String id) => setState(() { code = id; draft = null; shown = null; });
  static String _stageText(KvStage s) => switch (s) { KvStage.draft => kdT('مسودة', 'Draft'), KvStage.silent => kdT('اختبار صامت', 'Silent test'), KvStage.pending => kdT('بانتظار الاعتماد', 'Waits for approval'), KvStage.active => kdT('مفعّلة', 'Active'), KvStage.stopped => kdT('متوقفة', 'Stopped') };

  Widget _fields(KdColors c, KvRule r, KvRuleSetting d, void Function() changed) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 8, children: [
          for (final p in r.params)
            KvField(TextEditingController(text: '${d.p(r, p.key)}'), '${kdT(p.ar, p.en)} (${kdT(p.unitAr, p.unitEn)}: ${p.min}-${p.max})', width: 210, ltr: true, onChanged: (v) {
              final n = num.tryParse(v);
              if (n != null) d.params[p.key] = n;
            }),
          KvDrop<KvMode>(label: kdT('عند التحقق', 'When it applies'), value: d.mode, items: {KvMode.test: kdT('اختبار بلا إرسال', 'Silent test'), KvMode.alert: kdT('تنبيه', 'Alert'), if (r.task.isNotEmpty) KvMode.task: kdT('تنبيه ومهمة', 'Alert and task')}, onPick: (v) { d.mode = v; changed(); }),
          KvDrop<KvPriority>(label: kdT('الأولوية', 'Priority'), width: 110, value: d.priority, items: {for (final p in KvPriority.values) p: kvPrioText(p)}, onPick: (v) { d.priority = v; changed(); }),
          KvDrop<String>(label: kdT('المسؤول', 'Responsible'), value: d.owner, items: {'': kdT('حسب الأولوية', 'By priority'), for (final e in KvNotifier.roles.entries) e.key: kdT(e.value.$1, e.value.$2)}, onPick: (v) { d.owner = v; changed(); }),
          KvDrop<String>(label: kdT('التصعيد إلى', 'Escalate to'), value: d.escalateTo, items: {'': kdT('مدير الفرع', 'Branch manager'), for (final k in ['shift_supervisor', 'owner', 'duty']) k: kdT(KvNotifier.roles[k]!.$1, KvNotifier.roles[k]!.$2)}, onPick: (v) { d.escalateTo = v; changed(); }),
          KvDrop<int>(label: kdT('بعد (دقيقة)', 'After (minutes)'), width: 90, value: d.escalate, items: {for (final m in {5, 10, 15, 30, 60, 120, d.escalate}.toList()..sort()) m: '$m'}, onPick: (v) { d.escalate = v; changed(); }),
          KvDrop<int>(label: kdT('من الساعة', 'From hour'), width: 80, value: d.fromHour, items: {for (var h = 0; h < 24; h++) h: '$h'}, onPick: (v) { d.fromHour = v; changed(); }),
          KvDrop<int>(label: kdT('إلى', 'To'), width: 80, value: d.toHour, items: {for (var h = 0; h <= 24; h++) h: '$h'}, onPick: (v) { d.toHour = v; changed(); }),
        ]),
        if (x.myBranches.length > 1) ...[
          const SizedBox(height: 8),
          KvLabel(kdT('الفروع', 'Branches'), Wrap(spacing: 6, children: [for (final b in x.myBranches.entries) FilterChip(visualDensity: VisualDensity.compact, label: Text(b.value), selected: d.branches?.contains(b.key) ?? true, onSelected: (v) { final s = d.branches ?? {...x.myBranches.keys}; v ? s.add(b.key) : s.remove(b.key); if (s.isEmpty) return; d.branches = s.length == x.myBranches.length ? null : s; changed(); })])),
        ],
        if (r.excuses.isNotEmpty) ...[
          const SizedBox(height: 8),
          KvLabel(kdT('حالات تفسّر الحدث فلا يُرفع', 'What explains it, so nothing is raised'), Wrap(spacing: 6, runSpacing: 4, children: [for (final e in r.excuses.entries) FilterChip(visualDensity: VisualDensity.compact, label: Text(kdT(e.value.$1, e.value.$2)), selected: !d.excusesOff.contains(e.key), onSelected: (v) { v ? d.excusesOff.remove(e.key) : d.excusesOff.add(e.key); changed(); })])),
        ],
      ]);

  Widget _one(KdColors c, KvRule r) {
    final d = draft ??= x.engine.settings[r.code]!.copy();
    final (w, col) = kvRuleStateText(x.engine.stateOf(r.code));
    final needs = switch (r.needs) { KvNeeds.sales => kdT('سجلات البيع', 'sales records'), KvNeeds.objects => kdT('تصريح تحليل الأماكن', 'permit to analyse places'), KvNeeds.people => kdT('تصريح عدّ الأشخاص دون هوية', 'permit to count people without identity'), KvNeeds.both => kdT('تصريح الربط بين البيع والصورة', 'permit to join sales and picture'), KvNeeds.health => kdT('حالة الأجهزة فقط', 'device state only'), KvNeeds.sensors => kdT('حساس', 'a sensor') };
    final log = [for (final h in x.engine.changes.reversed) if (h.code == r.code) h];
    return KvCard(
        fill: true,
        title: '${r.code} · ${kdT(r.ar, r.en)}',
        end: [KvPill(w, col)],
        child: ListView(children: [
          Text(kdT(r.whyAr, r.whyEn), style: TextStyle(fontSize: 13.5, height: 1.6, color: c.ink)),
          Text(kdT('الإجراء المقترح: ${r.doAr}\nتحتاج: $needs', 'Suggested action: ${r.doEn}\nNeeds: $needs'), style: TextStyle(fontSize: 12.5, height: 1.7, color: c.muted)),
          const SizedBox(height: 10),
          _fields(c, r, d, () => setState(() {})),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () { if (kvTry(() { x.engine.change(x.me, r.code, d, 'edit'); x.touch(); }, kdT('حُفظت القاعدة', 'Rule saved'))) setState(() => draft = null); }),
            Text(kdT('اختبار القاعدة:', 'Test the rule:'), style: TextStyle(color: c.muted)),
            for (final (e, t) in [(KvExample.raises, kdT('مثال يرفعها', 'Raises')), (KvExample.excused, kdT('مثال مُعذَر', 'Excused')), (KvExample.missing, kdT('معلومة ناقصة', 'Missing'))])
              ChoiceChip(visualDensity: VisualDensity.compact, label: Text(t), selected: shown == e, onSelected: (_) => setState(() => shown = shown == e ? null : e)),
          ]),
          if (shown != null) _example(c, r, d, shown!),
          if (log.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(kdT('سجل التغييرات', 'Changes'), style: TextStyle(fontWeight: FontWeight.w500, color: c.accentText)),
            for (final h in log.take(6)) KvRow('${kvDay(h.at)} ${kvTime(h.at)} · ${h.who}', sub: _diff(r, h.before, h.after), end: [TextButton(onPressed: () { if (kvTry(() { x.engine.change(x.me, r.code, KvRuleSetting.of(h.before), 'restore'); x.touch(); }, kdT('استُعيد الإعداد السابق', 'The former setting is back'))) setState(() => draft = null); }, child: Text(kdT('استعادة ما قبلها', 'Restore before it')))]),
          ],
        ]));
  }

  String _diff(KvRule r, Map a, Map b) {
    const n = {'on': ('التشغيل', 'On'), 'mode': ('النتيجة', 'Result'), 'params': ('القيم', 'Values'), 'excusesOff': ('الاستثناءات', 'Exceptions'), 'branches': ('الفروع', 'Branches'), 'fromHour': ('بداية الدوام', 'From'), 'toHour': ('نهاية الدوام', 'To'), 'priority': ('الأولوية', 'Priority'), 'owner': ('المسؤول', 'Responsible'), 'escalate': ('مهلة التصعيد', 'Escalation time'), 'escalateTo': ('التصعيد إلى', 'Escalate to')};
    final l = [for (final k in n.keys) if ('${a[k]}' != '${b[k]}') kdT(n[k]!.$1, n[k]!.$2)];
    return l.isEmpty ? kdT('دون تغيير في القيم', 'No values changed') : kdT('تغيّر: ${l.join('، ')}', 'Changed: ${l.join(', ')}');
  }

  Widget _example(KdColors c, KvRule r, KvRuleSetting d, KvExample e) {
    final s = kvScenario(r.code, e), f = r.ask(x.engine.view(r.code, 'ex', s.events, s.now, d)).toList();
    return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: KvCard(
            title: kdT('مثال مصطنع: ${s.ar}', 'Invented example: ${s.en}'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final v in s.events.take(8)) Text('• ${kvTime(v.at)}  ${kvEventText(v)}', style: TextStyle(fontSize: 12.5, height: 1.7, color: c.ink)),
              const SizedBox(height: 4),
              if (f.isEmpty) KvPill(kdT('النتيجة: لا يُرفع شيء بهذه القيم', 'Result: nothing is raised with these values'), kvGreen),
              for (final v in f) KvPill('${kdT('النتيجة', 'Result')}: ${kdT(v.ar, v.en)}${v.missing.isEmpty ? '' : ' (${v.missing})'}', v.verdict == KvVerdict.unknown ? kvGrey : kvAmber),
            ])));
  }

  Widget _own(KdColors c) {
    final v = x.engine.variants.where((v) => v.id == code).firstOrNull;
    if (v == null) return const SizedBox();
    final r = kvRuleOf[v.code]!, d = draft ??= v.setting.copy();
    void go(KvStage to) => kvTry(() { x.engine.stage(x.me, v, to); x.touch(); setState(() {}); });
    final old = [for (final h in v.history) if (h['setting'] != null) h];
    return KvCard(
        fill: true,
        title: v.title,
        end: [KvPill(_stageText(v.stage), v.stage == KvStage.active ? kvGreen : kvAmber)],
        child: ListView(children: [
          Text(kdT('نسخة خاصة من ${v.code} لهذا المكان. القاعدة العامة لا تتغير، وتُطبَّق هذه بدلاً منها هنا فقط.', 'A version of ${v.code} for this place. The general rule does not change; this one takes its place here only.'), style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 8),
          _fields(c, r, d, () => setState(() {})),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            KdBtn(icon: KdIcons.paste, text: kdT('حفظ كنسخة جديدة', 'Save as a new revision'), onTap: () { if (kvTry(() { x.engine.revise(x.me, v, d, 'edit'); x.touch(); })) setState(() => draft = null); }),
            KdBtn(icon: KdIcons.history, text: kdT('محاكاة ومقارنة', 'Simulate and compare'), onTap: () => _simulate(v, d)),
            if (v.stage == KvStage.draft) KdBtn(icon: KdIcons.eyeOff, main: true, text: kdT('بدء الاختبار الصامت', 'Start the silent test'), onTap: () => go(KvStage.silent)),
            if (v.stage == KvStage.silent) KdBtn(icon: KdIcons.target, main: true, text: kdT('طلب الاعتماد', 'Ask for approval'), onTap: () => go(KvStage.pending)),
            if (v.stage == KvStage.pending && x.gate.may(x.me, KvPerm.approve)) KdBtn(icon: KdIcons.shield, main: true, text: kdT('اعتماد وتفعيل', 'Approve and switch on'), onTap: () => go(KvStage.active)),
            if (v.stage != KvStage.stopped) KdBtn(icon: _x, text: kdT('إيقاف', 'Stop'), onTap: () => go(KvStage.stopped)) else KdBtn(icon: KdIcons.history, text: kdT('إعادتها كمسودة', 'Back to draft'), onTap: () => go(KvStage.draft)),
          ]),
          if (v.approvedBy.isNotEmpty) Text(kdT('اعتمدها ${v.approvedBy} في ${kvDay(v.approvedAt!)}', 'Approved by ${v.approvedBy} on ${kvDay(v.approvedAt!)}'), style: TextStyle(color: c.muted)),
          for (final h in old.reversed) KvRow(kdT('النسخة ${h['revision']}', 'Revision ${h['revision']}'), sub: '${h['who']} · ${kvDay(DateTime.parse(h['at']))}', end: [TextButton(onPressed: () { if (kvTry(() { x.engine.restore(x.me, v, h['revision']); x.touch(); })) setState(() => draft = null); }, child: Text(kdT('استعادة', 'Restore')))]),
        ]));
  }

  void _simulate(KvVariant v, KvRuleSetting next) {
    final ev = [for (final b in x.myBranches.keys) if (v.setting.branches?.contains(b) ?? true) ...x.engine.events(b)];
    if (ev.isEmpty) return kvSay(kdT('لا توجد أحداث محفوظة لهذا الفرع بعد', 'No events are kept for this branch yet'));
    // the last two hours: long enough to compare, short enough to answer at once
    final end = DateTime.now(), l = [for (final e in ev) if (e.branch == ev.first.branch && end.difference(e.at.toLocal()) < const Duration(hours: 2)) e];
    if (l.isEmpty) return kvSay(kdT('لا أحداث في آخر ساعتين', 'No events in the last two hours'));
    final a = kvSimulate(v.code, v.setting, l, end, step: const Duration(seconds: 15)), b = kvSimulate(v.code, next, l, end, step: const Duration(seconds: 15));
    kvDialog(context, kdT('محاكاة آخر ساعتين: قبل وبعد', 'The last two hours: before and after'), (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (t, m, n) in [
            (kdT('حالات', 'Cases'), a.cases.length, b.cases.length), (kdT('تنبيهات تُرسل', 'Notices'), a.notices, b.notices), (kdT('مهام', 'Tasks'), a.tasks, b.tasks), //
            (kdT('تصعيد', 'Escalations'), a.escalations, b.escalations), (kdT('تعذر التحقق', 'Could not verify'), a.unknown, b.unknown), (kdT('مُعذَرة', 'Excused'), a.excused.length, b.excused.length)
          ])
            KvRow(t, end: [Text('$m  ←  $n', style: const TextStyle(fontWeight: FontWeight.w700))]),
          Text(kdT('لم تُنشأ أي حالة أو مهمة أو رسالة حقيقية.', 'No real case, task or message was made.'), style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
        ]));
  }

  Future<void> _write() async {
    try {
      kvNeedPlan('arabic_rules');
    } catch (e) {
      return kvSay(e);
    }
    final t = TextEditingController();
    KvDraft? d;
    Object? err;
    await kvDialog(context, kdT('اكتب قاعدة بالعربية', 'Write a rule in Arabic'), width: 640, (context, set) {
      final c = KdColors.of(context), g = d;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KvField(t, kdT('جملة واحدة، مثل: إذا كان رف الحليب فارغاً لمدة 10 دقائق ويوجد رصيد أنشئ مهمة تعبئة', 'One Arabic sentence'), width: double.infinity, lines: 2),
        const SizedBox(height: 6),
        Align(alignment: AlignmentDirectional.centerStart, child: KdBtn(icon: KdIcons.eye, text: kdT('فهم الجملة', 'Read it'), onTap: () => set(() { err = null; d = null; try { d = kvRead(t.text, x.places, x.myBranches); } catch (e) { err = e; } }))),
        if (err != null) Text(kvE(err!), style: const TextStyle(color: kvRed)),
        if (g != null && g.code.isNotEmpty) ...[
          const Divider(),
          Text('${g.code} · ${kdT(kvRuleOf[g.code]!.ar, kvRuleOf[g.code]!.en)}', style: TextStyle(fontWeight: FontWeight.w500, color: c.ink)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            KvDrop<String>(label: kdT('المكان', 'Place'), width: 220, value: g.zone, items: {for (final p in x.places) p.id: '${x.myBranches[p.branch] ?? ''} · ${p.name}'}, onPick: (v) => set(() { final p = x.places.firstWhere((p) => p.id == v); g..zone = v..branch = p.branch..title = p.name; })),
            KvField(TextEditingController(text: g.hold == null ? '' : '${g.hold! / 60}'.replaceAll(RegExp(r'\.0$'), '')), kdT('المدة (دقيقة)', 'Time (minutes)'), width: 110, ltr: true, onChanged: (v) { final n = double.tryParse(v); if (n != null) g.hold = (n * 60).round(); }),
            KvDrop<KvMode>(label: kdT('الإجراء', 'Action'), value: g.mode, items: {KvMode.alert: kdT('تنبيه', 'Alert'), if (kvRuleOf[g.code]!.task.isNotEmpty) KvMode.task: kdT('تنبيه ومهمة', 'Alert and task')}, onPick: (v) => set(() { g.mode = v; if (v != KvMode.task) g..escalate = null..escalateTo = ''; })),
            if (g.mode == KvMode.task) KvDrop<String>(label: kdT('التصعيد إلى', 'Escalate to'), value: g.escalateTo, items: {'': kdT('دون تصعيد', 'None'), for (final r in {...KvDraft.roles.values}) r: kdT(KvNotifier.roles[r]!.$1, KvNotifier.roles[r]!.$2)}, onPick: (v) => set(() { g..escalateTo = v..escalate = v.isEmpty ? null : g.escalate ?? 1800; })),
          ]),
          for (final o in g.open) if (!(o.$1 == 'zone' && g.zone.isNotEmpty) && !(o.$1 == 'hold' && g.hold != null) && !(o.$1 == 'to' && g.escalateTo.isNotEmpty)) KvRow(kdT(o.$2, o.$3), lead: const Icon(Icons.help_outline, size: 16, color: kvAmber)),
          for (final o in g.guessed) KvRow(kdT('افترضنا: ${o.$1}', 'Assumed: ${o.$2}'), lead: const Icon(Icons.info_outline, size: 16)),
        ],
        if (g != null && g.code.isEmpty) Text(g.open.map((o) => kdT(o.$2, o.$3)).join('\n'), style: const TextStyle(color: kvAmber)),
        const SizedBox(height: 6),
        Text(kdT('تُقرأ الجملة على هذا الجهاز فقط. تبدأ مسودة، ثم اختبار صامت، ثم اعتماد، ثم تفعيل.', 'It is read on this computer only. It starts as a draft, then a silent test, an approval, and only then runs.'), style: TextStyle(fontSize: 12, color: c.muted)),
      ]);
    }, actions: (context, set) => [
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ كمسودة', 'Save as a draft'), onTap: () {
            final g = d;
            if (g == null || g.code.isEmpty) return;
            if (kvTry(() {
              final (code2, st) = KvDraft.check(g.toJson(), x.gate, x.me, x.places);
              kvClash(x.engine, code2, st);
              final v = KvVariant(kvId('v'), code2, '${kdT(kvRuleOf[code2]!.ar, kvRuleOf[code2]!.en)} · ${g.title}', st);
              x.engine.variants.add(v);
              x.audit.add(x.me.user, 'variant.new', v.id);
              x.touch();
              code = v.id;
              draft = null;
            })) {
              Navigator.pop(context);
              setState(() {});
            }
          })
        ]);
  }

  void _template(List<String> codes) => kvDialog(context, kdT('تطبيق القالب', 'Apply the template'), width: 460, (context, set) => Text(kdT('تُشغَّل ${codes.length} قاعدة في وضع «اختبار بلا إرسال» مع بقاء قيمك، ولا تتغير القواعد الأخرى. لا يحتوي أي قالب قواعد عن أداء الأشخاص.', '${codes.length} rules start as a silent test with your values; the others do not change. No template has rules about how people work.'), style: const TextStyle(height: 1.6)), actions: (context, set) => [
        KdBtn(icon: KdIcons.target, main: true, text: kdT('تطبيق', 'Apply'), onTap: () {
          kvTry(() {
            for (final c in codes) {
              final s = x.engine.settings[c]!;
              if (!s.on) x.engine.change(x.me, c, s.copy()..on = true..mode = KvMode.test, 'template');
            }
            x.touch();
          });
          Navigator.pop(context);
          setState(() => draft = null);
        })
      ]);

  void _inbox() => kvDialog(context, kdT('سجل الإشعارات', 'Notices'), width: 640, (context, set) {
        final n = x.engine.notices, c = KdColors.of(context), l = [for (final e in n.list.reversed) if (x.engine.cases.any((k) => k.id == e.caseId && x.gate.may(x.me, KvPerm.review, branch: k.branch))) e];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(kdT('الإشعارات داخل البرنامج فقط. لا يُرسل بريد ولا واتساب.', 'Notices stay inside the program. No e-mail or WhatsApp is sent.'), style: TextStyle(fontSize: 12.5, color: c.muted)),
          if (l.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(kdT('لا إشعارات', 'No notices'))),
          for (final e in l.take(60))
            KvRow(kdT(e.ar, e.en), lead: Icon(Icons.circle, size: 9, color: kvPrio(e.priority)), sub: '${kvTime(e.at)} · ${kdT(KvNotifier.roles[e.to]?.$1 ?? e.to, KvNotifier.roles[e.to]?.$2 ?? e.to)}${e.escalated ? kdT(' · صُعّد', ' · escalated') : ''}', end: [KvPill(e.cancelled ? kdT('أُلغي', 'Cancelled') : e.ackAt != null ? kdT('استُلم', 'Taken') : kdT('ينتظر', 'Waiting'), e.waiting ? kvAmber : kvGrey)]),
        ]);
      });
}

// ---------- privacy ----------
class KvPrivacyPage extends StatelessWidget {
  final KvService x;
  const KvPrivacyPage(this.x, {Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    if (!x.gate.may(x.me, KvPerm.privacy)) return const KdPanel(child: KvWhy(KvRefused('permission', 'الخصوصية والتصاريح غير متاحة لدورك', 'Privacy and permits are not part of your role')));
    final log = x.audit.lines.reversed.take(120).toList();
    final left = [
      KvCard(
          title: kdT('من يدخل إلى الكاميرات؟', 'Who may enter?'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(x.member == null ? kdT('أنت الآن: صاحب حساب ويندوز هذا، بكل الصلاحيات المحلية.', 'You are the person at this Windows account, with every local right.') : kdT('أنت الآن: ${x.member}، بصلاحياته من «المستخدمون».', 'You are ${x.member}, with the rights set in "Users".'), style: TextStyle(fontSize: 13.5, height: 1.6, color: c.ink)),
            KvSwitch(kdT('لا تُفتح الكاميرات إلا بدخول مستخدم من المنشأة', 'Cameras open only for a signed-in company user'), x.needSign, kdPlansReady() ? (v) => kvTry(() => x.setNeedSign(v)) : null),
            const SizedBox(height: 4),
            if (kdPlansReady()) KdBtn(icon: KdIcons.people, main: true, text: kdT('المستخدمون والصلاحيات', 'Users and rights'), onTap: () => kdPlansOpen(context, KdPlansTab.users)) else Text(kdT('إدارة المستخدمين تحتاج خدمة حسابات كيان، وليست مفعّلة في هذه النسخة.', 'User management needs the KAYAN account service, which is not part of this build.'), style: TextStyle(fontSize: 12.5, color: c.muted)),
            if (kvLabAllowed && x.member == null && !x.needSign) ...[
              const SizedBox(height: 8),
              KvLabel(kdT('معاينة كدور آخر (المختبر)', 'Look as another role (laboratory)'), Wrap(spacing: 6, children: [for (final r in kvRoles.entries) ChoiceChip(visualDensity: VisualDensity.compact, label: Text(kdT(r.value.$1, r.value.$2)), selected: x.role == r.key, onSelected: (_) => kvTry(() => x.switchRole(r.key)))])),
            ],
          ])),
      const SizedBox(height: 8),
      KvCard(
          title: kdT('التصاريح النظامية', 'Legal permits'),
          end: [KdBtn(icon: _plus, text: kdT('توثيق تصريح', 'Record a permit'), onTap: () => _permit(context))],
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(kdT('التصريح وثيقة من الجهة المختصة. تسجيله هنا لا يغني عنه، ولا يفتح الكاميرات الحقيقية في هذه النسخة.', 'A permit is a document from the authority. Writing it here does not replace it, and does not open real cameras in this build.'), style: TextStyle(fontSize: 12.5, height: 1.6, color: c.muted)),
            if (x.gate.approvals.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(kdT('لا توجد تصاريح مسجلة', 'No permits recorded'))),
            for (final a in x.gate.approvals)
              KvRow('${a.issuer} · ${a.reference}', sub: '${a.uses.map(kvUseText).join(kdIsAr() ? '، ' : ', ')} · ${kdT('حتى', 'until')} ${kvDay(a.until)}', end: [
                KvPill(a.withdrawn != null ? kdT('مسحوب', 'Withdrawn') : a.until.isBefore(DateTime.now()) ? kdT('منتهٍ', 'Ended') : kdT('ساري', 'Valid'), a.withdrawn == null && a.until.isAfter(DateTime.now()) ? kvGreen : kvGrey),
                if (a.withdrawn == null) TextButton(onPressed: () { a.withdrawn = DateTime.now(); x.audit.add(x.me.user, 'permit.withdrawn', a.id); x.gate.poke(); x.touch(); }, child: Text(kdT('سحب', 'Withdraw'))),
              ]),
          ])),
      const SizedBox(height: 8),
      KvCard(
          title: kdT('ما لا يفعله البرنامج', 'What the program never does'),
          child: Text(kdT('لا يتعرف على الوجوه أو الأصوات، ولا يتتبع شخصاً بين الكاميرات، ولا يصنّف الأفراد أو يخصم من راتب.\nلا ينسخ التسجيلات ولا يرسل صوراً. لا يعمل في الخفاء: كل ما يعمل ظاهر في «الأجهزة وصحة النظام».', 'It recognises no faces or voices, follows nobody between cameras, rates nobody and cuts no pay.\nIt copies no recordings and sends no pictures. It never runs in secret: everything running is listed in "Devices and health".'), style: TextStyle(fontSize: 13, height: 1.7, color: c.ink))),
    ];
    final right = KvCard(
        title: kdT('سجل الاستخدام', 'Access log'),
        end: [KvPill(x.audit.intact ? kdT('سليم ولم يُعدَّل', 'Intact') : kdT('السجل عُدّل من خارج البرنامج', 'Changed from outside'), x.audit.intact ? kvGreen : kvRed)],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final l in log.take(40)) KvRow(kvActText('${l['act'] ?? l['what'] ?? ''}'), sub: DateTime.tryParse('${l['at']}') == null ? '' : '${kvDay(DateTime.parse('${l['at']}').toLocal())} ${kvTime(DateTime.parse('${l['at']}'))}', end: [Text('${l['who'] ?? l['user'] ?? ''}', style: TextStyle(fontSize: 12, color: c.muted))])]));
    return LayoutBuilder(builder: (context, b) => ListView(padding: const EdgeInsets.all(8), children: [
          if (b.maxWidth < 900) ...[...left, const SizedBox(height: 8), right] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)), const SizedBox(width: 8), Expanded(flex: 2, child: right)]),
        ]));
  }

  void _permit(BuildContext context) {
    final issuer = TextEditingController(), ref = TextEditingController(), uses = <KvUse>{}, br = <String>{};
    var until = DateTime.now().add(const Duration(days: 365));
    kvDialog(context, kdT('توثيق تصريح', 'Record a permit'), (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
            KvField(issuer, kdT('الجهة المصدرة', 'Issued by'), width: 190),
            KvField(ref, kdT('رقم الوثيقة', 'Document number'), width: 170),
            KvLabel(kdT('ينتهي في', 'Valid until'), KdBtn(icon: KdIcons.history, text: kvDay(until), onTap: () async { final d = await showDatePicker(context: context, initialDate: until, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 3650))); if (d != null) set(() => until = d); })),
          ]),
          const SizedBox(height: 8),
          KvLabel(kdT('يشمل', 'Covers'), Wrap(spacing: 6, runSpacing: 4, children: [for (final u in KvUse.values) if (u != KvUse.export) FilterChip(visualDensity: VisualDensity.compact, label: Text(kvUseText(u)), selected: uses.contains(u), onSelected: (v) => set(() => v ? uses.add(u) : uses.remove(u)))])),
          const SizedBox(height: 8),
          KvLabel(kdT('الفروع', 'Branches'), Wrap(spacing: 6, children: [for (final b in x.engine.branches.values) if (!b.lab) FilterChip(visualDensity: VisualDensity.compact, label: Text(b.name), selected: br.contains(b.id), onSelected: (v) => set(() => v ? br.add(b.id) : br.remove(b.id)))])),
        ]), actions: (context, set) => [
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
            if (issuer.text.trim().isEmpty || ref.text.trim().isEmpty || uses.isEmpty || br.isEmpty) return kvSay(kdT('أكمل الجهة والرقم وما يشمله والفروع', 'Fill in the issuer, the number, what it covers and the branches'));
            final a = KvApproval(kvId('p'), issuer.text.trim(), ref.text.trim(), uses, br, DateTime.now(), until, x.me.user);
            x.gate.approvals.add(a);
            x.audit.add(x.me.user, 'permit.add', a.id);
            x.touch();
            Navigator.pop(context);
          })
        ]);
  }
}

String kvUseText(KvUse u) => switch (u) {
      KvUse.live => kdT('البث المباشر', 'Live view'),
      KvUse.playback => kdT('التسجيلات', 'Recordings'),
      KvUse.visualObjects => kdT('تحليل الأماكن', 'Analysis of places'),
      KvUse.visualPeople => kdT('عدّ دون هوية', 'Counting without identity'),
      KvUse.posLink => kdT('الربط بالمبيعات', 'Link with sales'),
      KvUse.notify => kdT('الإشعارات', 'Notices'),
      KvUse.export => kdT('التصدير', 'Export'),
    };
String kvActText(String a) {
  const m = {
    'session.open': ('دخول', 'Session opened'), 'session.revoked': ('إنهاء صلاحية', 'Session ended'), 'live.start': ('فتح بث', 'Live opened'), 'live.stop': ('إغلاق بث', 'Live closed'), 'archive.start': ('فتح تسجيل', 'Recording opened'), 'archive.stop': ('إغلاق تسجيل', 'Recording closed'), //
    'source.add': ('إضافة جهاز', 'Device added'), 'source.remove': ('إزالة جهاز', 'Device removed'), 'zone.add': ('رسم مكان', 'Place drawn'), 'zone.calibrate': ('معايرة مكان', 'Place calibrated'), 'watch.start': ('بدء تحليل', 'Analysis started'), 'watch.stop': ('إيقاف تحليل', 'Analysis stopped'),
    'rule.change': ('تعديل قاعدة', 'Rule changed'), 'lab.start': ('تشغيل المختبر', 'Laboratory started'), 'lab.stop': ('إيقاف المختبر', 'Laboratory stopped'), 'emergency.on': ('بدء الطوارئ', 'Emergency on'), 'emergency.off': ('إنهاء الطوارئ', 'Emergency off'), 'permit.add': ('توثيق تصريح', 'Permit recorded'), 'permit.withdrawn': ('سحب تصريح', 'Permit withdrawn'),
    'task.assign': ('تكليف بمهمة', 'Task assigned'), 'sign-in.on': ('اشتراط دخول المستخدمين', 'Sign-in required'), 'sign-in.off': ('إلغاء اشتراط الدخول', 'Sign-in not required'),
  };
  if (m[a] != null) return kdT(m[a]!.$1, m[a]!.$2);
  if (a.startsWith('refused.')) return kdT('محاولة مرفوضة', 'Refused');
  if (a.startsWith('case.')) return kdT('قرار على حالة', 'Decision on a case');
  if (a.startsWith('feature.')) return kdT('تغيير جزء من الكاميرات', 'A part was switched');
  if (a.startsWith('variant.')) return kdT('مرحلة قاعدة مخصصة', 'Own rule: stage');
  if (a.startsWith('deal.') || a.startsWith('benefit.')) return kdT('سجل الأعمال', 'Business record');
  return a;
}

// ---------- what the shop did ----------
class KvAnalyticsPage extends StatefulWidget {
  final KvService x;
  const KvAnalyticsPage(this.x, {Key? key}) : super(key: key);
  @override
  State<KvAnalyticsPage> createState() => _KvAnalyticsPageState();
}

class _KvAnalyticsPageState extends State<KvAnalyticsPage> {
  String branch = '';
  bool today = true;
  final _p = [for (final v in ['7', '14', '10', '100', '1000', '80', '100', '7', '14', '10', '120', '1200', '90', '100']) TextEditingController(text: v)];
  KvCompare? cmp;
  KvService get x => widget.x;

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), b = x.myBranches;
    if (!x.gate.may(x.me, KvPerm.owner)) return const KdPanel(child: KvWhy(KvRefused('permission', 'هذه الصفحة للمالك ومن يفوّضه', 'This page is for the owner and those the owner allows')));
    if (b.isEmpty) return KvFirst(x);
    if (!b.containsKey(branch)) branch = b.keys.first;
    final now = DateTime.now(), d0 = DateTime(now.year, now.month, now.day), from = today ? d0 : d0.subtract(const Duration(days: 1)), to = today ? now : d0;
    final ev = x.engine.events(branch), gates = {for (final e in ev) if (e.type == 'gate.count' && e.zone == 'door') e.device};
    final zones = {for (final e in ev) if (e.type == 'gate.count' && e.zone != 'door') e.zone: e.device, for (final z in x.zones) if (z.branch == branch && z.to == null && !ev.any((e) => e.type == 'gate.count' && e.zone == z.id)) z.id: ''};
    final first = ev.where((e) => e.type == 'gate.count' && !e.at.isBefore(from)).firstOrNull?.at ?? from;
    final (inn, out, gap) = kvEntries(ev, [for (final g in gates) KvGateway(g, g)], first, to);
    final sales = kvSalesOf(ev, first, to), per = kvPer100(sales.invoices, inn, gapMinutes: gap), basket = kvBasket(sales);
    final hours = {for (var h = first.toLocal().hour; h <= to.toLocal().hour && today; h++) h: kvEntries(ev, [for (final g in gates) KvGateway(g, g)], d0.add(Duration(hours: h)), d0.add(Duration(hours: h + 1))).$1};
    final next = DateTime.utc(now.toUtc().year, now.toUtc().month, now.toUtc().day, now.toUtc().hour + 1), weeks = x.books.weeks(branch, next), f = kvForecast(weeks);
    final heat = kvHeatMap(ev, zones, from, to);
    Widget kpi(String t, String v, String s) => SizedBox(width: 205, child: KvCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: TextStyle(fontSize: 12.5, color: c.muted)), Text(v, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: c.ink)), Text(s, style: TextStyle(fontSize: 12, height: 1.4, color: c.muted))])));
    String fig(KvFigure g, [String u = '']) => g.value == null ? '—' : '${g.value!.toStringAsFixed(1)}$u';
    final none = kdT('لا يوجد عدّاد بوابة', 'No gate counter');
    final top = hours.values.fold(0, math.max);
    return ListView(padding: const EdgeInsets.all(8), children: [
      Row(children: [
        KvDrop<String>(value: branch, items: b, onPick: (v) => setState(() => branch = v)),
        const SizedBox(width: 8),
        ChoiceChip(label: Text(kdT('اليوم', 'Today')), selected: today, onSelected: (_) => setState(() => today = true)),
        const SizedBox(width: 6),
        ChoiceChip(label: Text(kdT('أمس', 'Yesterday')), selected: !today, onSelected: (_) => setState(() => today = false)),
        if (x.engine.branches[branch]?.lab == true) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: KvPill(kdT('أرقام مصطنعة للمختبر', 'Invented laboratory numbers'), kdCardGold)),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        kpi(kdT('الدخول', 'Entries'), gates.isEmpty ? '—' : '$inn', gates.isEmpty ? none : kdT('الخروج $out${gap > 0 ? ' · انقطاع $gap دقيقة' : ''}', 'Exits $out${gap > 0 ? ' · $gap min silent' : ''}')),
        kpi(kdT('الفواتير لكل 100 دخول', 'Invoices per 100 entries'), fig(per), per.value == null ? kdT(per.ar, per.en) : kdT('ليست عدد المشترين: قد يدخل أكثر من شخص معاً', 'Not the number of buyers: people enter together')),
        kpi(kdT('متوسط السلة', 'Average basket'), fig(basket), basket.value == null ? kdT(basket.ar, basket.en) : kdT('ريال · ${sales.invoices} فاتورة', 'SAR · ${sales.invoices} invoices')),
        kpi(kdT('المتوقع للساعة القادمة', 'Expected next hour'), f != null && f.validated ? '${f.expected.round()}' : '—', f != null && !f.validated && weeks.length >= 8 ? kdT('لم يتفوق على «نفس الساعة الأسبوع الماضي» في ${f.tested} أسابيع اختبار، فلا يُعرض', 'It did not beat "the same hour last week" in ${f.tested} test weeks, so it is not shown') : f == null || !f.validated ? kdT('لا يُعرض توقع قبل 8 أسابيع متصلة يتفوق فيها على «نفس الساعة الأسبوع الماضي». المتوفر: ${weeks.length}', 'No forecast before 8 weeks in which it beats "the same hour last week". Available: ${weeks.length}') : kdT('متوسط الخطأ ±${f.error.toStringAsFixed(0)} · اختُبر على ${f.tested} أسابيع', 'Mean error ±${f.error.toStringAsFixed(0)} · tested on ${f.tested} weeks')),
      ]),
      const SizedBox(height: 8),
      if (hours.isNotEmpty && gates.isNotEmpty)
        KvCard(
            title: kdT('الدخول حسب الساعة', 'Entries by hour'),
            child: SizedBox(
                height: 120,
                child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      for (final h in hours.entries)
                        Expanded(
                            child: Tooltip(
                                message: '${h.key}:00 - ${h.value}',
                                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                                  Text('${h.value}', style: TextStyle(fontSize: 11, color: c.muted)),
                                  Container(margin: const EdgeInsets.symmetric(horizontal: 2), height: top == 0 ? 2 : 2 + 76 * h.value / top, decoration: const BoxDecoration(color: Color(0xFF9A63B0), borderRadius: BorderRadius.vertical(top: Radius.circular(4)))),
                                  Text('${h.key}', style: TextStyle(fontSize: 11, color: c.muted)),
                                ]))),
                    ])))),
      const SizedBox(height: 8),
      KvCard(
          title: kdT('خريطة الحركة (أعداد فقط، بلا مسارات أشخاص)', 'Movement map (counts only, nobody’s path)'),
          child: zones.isEmpty
              ? Text(kdT('ارسم أماكن أولاً من «الأجهزة وصحة النظام»', 'Draw places first in "Devices and health"'), style: TextStyle(color: c.muted))
              : Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final h in heat.entries)
                    () {
                      final z = x.zones.where((z) => z.id == h.key).firstOrNull?.name ?? kdT('المنطقة الخلفية', 'Back area'), v = h.value, most = heat.values.fold(1.0, (a, e) => math.max(a, e.value));
                      final (t, col) = switch (v.kind) { KvHeat.value => (kdT('${v.value.round()} مرور في الساعة', '${v.value.round()} passes an hour'), Color.lerp(const Color(0x336B3580), const Color(0xFF9A63B0), v.value / most)!), KvHeat.few => (kdT('حركة قليلة، لا يُعرض الرقم', 'Few passes, number hidden'), const Color(0x226B3580)), KvHeat.noSource => (kdT('لا يوجد عدّاد هنا', 'No counter here'), Colors.transparent), KvHeat.changed => (kdT('تغيّر توزيع المتجر', 'The layout changed'), Colors.transparent) };
                      return Container(width: 190, padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: col, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(8)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(z, style: TextStyle(fontWeight: FontWeight.w500, color: c.ink)), Text(t, style: TextStyle(fontSize: 12.5, color: c.ink))]));
                    }(),
                ])),
      const SizedBox(height: 8),
      _promo(c),
      const SizedBox(height: 8),
      _suppliers(c),
      const SizedBox(height: 8),
      _back(c),
    ]);
  }

  Widget _promo(KdColors c) {
    final n = [kdT('الأيام', 'Days'), kdT('ساعات العمل', 'Hours'), kdT('السعر (ريال)', 'Price (SAR)'), kdT('الوحدات', 'Units'), kdT('المبيعات (ريال)', 'Sales (SAR)'), kdT('الفواتير', 'Invoices'), kdT('توفر الصنف %', 'In stock %')];
    KvPeriod per(int o, DateTime from) {
      num v(int i) => num.tryParse(_p[o + i].text) ?? 0;
      return KvPeriod(from, v(0).round(), openHours: v(1).round(), priceMinor: (v(2) * 100).round(), units: v(3).round(), minor: (v(4) * 100).round(), invoices: v(5).round(), stock: v(6) / 100);
    }

    String pc(double? v) => v == null ? '—' : '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';
    return KvCard(
        title: kdT('مقارنة عرض: قبل وبعد', 'Compare a promotion: before and after'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (o, t) in [(0, kdT('قبل', 'Before')), (7, kdT('أثناء العرض', 'During'))])
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [SizedBox(width: 80, child: Text(t)), for (var i = 0; i < 7; i++) KvField(_p[o + i], n[i], width: 100, ltr: true)])),
          KdBtn(icon: KdIcons.target, text: kdT('مقارنة', 'Compare'), onTap: () => setState(() { final t = DateTime(2026, 1, 5); cmp = kvCompare(per(0, t), per(7, t.add(const Duration(days: 7)))); })),
          if (cmp != null) ...[
            const SizedBox(height: 6),
            Text(kdT('الوحدات ${pc(cmp!.units)} · المبيعات ${pc(cmp!.sales)} · متوسط السلة ${pc(cmp!.basket)}', 'Units ${pc(cmp!.units)} · sales ${pc(cmp!.sales)} · basket ${pc(cmp!.basket)}'), style: const TextStyle(fontWeight: FontWeight.w500)),
            Text(cmp!.comparable ? kdT('الفترتان متقاربتان. التزامن لا يثبت أن العرض هو السبب.', 'The periods are alike. Happening together does not prove the promotion was the cause.') : kdT('المقارنة ضعيفة: ${cmp!.doubts.map((d) => d.$1).join('، ')}', 'A weak comparison: ${cmp!.doubts.map((d) => d.$2).join(', ')}'), style: TextStyle(fontSize: 12.5, color: cmp!.comparable ? c.muted : kvAmber)),
          ],
        ]));
  }

  static String _claim(KvClaim s) => switch (s) { KvClaim.measured => kdT('قيد المراجعة', 'In review'), KvClaim.objected => kdT('اعتراض المورد', 'Objected'), KvClaim.corrected => kdT('صُحّح القياس', 'Corrected'), KvClaim.approved => kdT('معتمد', 'Approved'), KvClaim.rejected => kdT('مرفوض', 'Rejected') };

  Widget _suppliers(KdColors c) => KvCard(
      title: kdT('اتفاقات عرض الموردين', 'Supplier display agreements'),
      end: [KdBtn(icon: _plus, text: kdT('اتفاق جديد', 'New agreement'), onTap: _deal)],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!x.books.deals.any((d) => d.a.branch == branch)) Text(kdT('لا توجد اتفاقات لهذا الفرع', 'No agreements for this branch'), style: TextStyle(color: c.muted)),
        for (final d in x.books.deals.where((d) => d.a.branch == branch))
          () {
            final r = kvDisplay(d.a, d.measured);
            return KvRow('${d.a.supplier} · ${d.a.agreed.round()} ${d.a.measure == KvMeasure.facings ? kdT('واجهة', 'facings') : kdT('م²', 'm²')}', sub: r.part == null ? kdT(r.ar, r.en) : kdT('المقاس ${(r.part! * 100).round()}% من المتفق عليه', 'Measured ${(r.part! * 100).round()}% of the agreement'), end: [
              KvPill(_claim(d.state), d.state == KvClaim.approved ? kvGreen : kvAmber),
              TextButton(onPressed: () => _measure(d), child: Text(kdT('قياس', 'Measure'))),
              TextButton(onPressed: () => _talk(d), child: Text(kdT('المراجعة', 'Review'))),
            ]);
          }(),
        Text(kdT('للاستخدام الداخلي: لا يُحسب مبلغ ولا يُرسل شيء للمورد.', 'Internal only: no amount is worked out and nothing is sent to the supplier.'), style: TextStyle(fontSize: 12, color: c.muted)),
      ]));

  void _deal() {
    final who = TextEditingController(), n = TextEditingController(text: '6'), sku = TextEditingController();
    var m = KvMeasure.facings, days = 90;
    kvDialog(context, kdT('اتفاق جديد', 'New agreement'), (context, set) => Wrap(spacing: 8, runSpacing: 8, children: [
          KvField(who, kdT('المورد', 'Supplier'), width: 190),
          KvField(n, kdT('الكمية المتفق عليها', 'Agreed amount'), width: 140, ltr: true),
          KvDrop<KvMeasure>(label: kdT('المقياس', 'Measure'), value: m, items: {KvMeasure.facings: kdT('عدد الواجهات', 'Facings'), KvMeasure.area: kdT('مساحة م²', 'Area m²')}, onPick: (v) => set(() => m = v)),
          KvField(sku, kdT('الأصناف', 'Items'), width: 190, ltr: true),
          KvDrop<int>(label: kdT('المدة (يوم)', 'Days'), width: 100, value: days, items: const {30: '30', 90: '90', 180: '180', 365: '365'}, onPick: (v) => set(() => days = v)),
        ]), actions: (context, set) => [
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
            final t = DateTime.now();
            if (kvTry(() { x.books.deal(x.me, KvAgreement(kvId('d'), who.text.trim(), branch, '', '1', sku.text.split(RegExp(r'[ ,،]+')).where((e) => e.isNotEmpty).toList(), m, double.tryParse(n.text) ?? 0, t, t.add(Duration(days: days)))); x.touch(); })) Navigator.pop(context);
          })
        ]);
  }

  void _measure(KvDeal d) {
    final v = TextEditingController();
    var hidden = false;
    kvDialog(context, kdT('تسجيل قياس', 'Record a measurement'), width: 400, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          KvField(v, d.a.measure == KvMeasure.facings ? kdT('عدد الواجهات الظاهرة الآن', 'Facings visible now') : kdT('المساحة الآن م²', 'Area now, m²'), ltr: true, width: 200),
          KvSwitch(kdT('الرف محجوب الآن', 'The shelf is hidden now'), hidden, (n) => set(() => hidden = n)),
          Text(kdT('يُسجَّل باسم المستخدم. القياس الآلي من الصورة غير متاح في هذه النسخة.', 'Recorded under your name. Automatic measuring from the picture is not in this version.'), style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
        ]), actions: (context, set) => [
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
            final n = double.tryParse(v.text);
            if (n == null && !hidden) return;
            if (kvTry(() { x.books.measure(x.me, d, KvMeasured(DateTime.now(), d.a.measure, n ?? 0, 1, d.a.layout, blocked: hidden)); x.touch(); })) Navigator.pop(context);
          })
        ]);
  }

  void _talk(KvDeal d) {
    final why = TextEditingController();
    kvDialog(context, '${d.a.supplier} · ${_claim(d.state)}', (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final s in d.steps.reversed.take(12)) KvRow('${s['step'] == 'measured' ? kdT('قياس: ${s['why']}', 'Measured: ${s['why']}') : '${_claim(KvClaim.values.byName(s['step']))}: ${s['why']}'}', sub: '${s['who']} · ${kvDay(DateTime.parse(s['at']))} ${kvTime(DateTime.parse(s['at']))}'),
          KvField(why, kdT('السبب', 'Reason'), width: double.infinity),
        ]), actions: (context, set) => [
          for (final (t, k) in [(KvClaim.objected, kdT('تسجيل اعتراض', 'Objection')), (KvClaim.corrected, kdT('تصحيح', 'Correction')), (KvClaim.rejected, kdT('رفض', 'Reject')), (KvClaim.approved, kdT('اعتماد', 'Approve'))])
            KdBtn(icon: KdIcons.shield, text: k, main: t == KvClaim.approved, onTap: () { if (kvTry(() { x.books.claim(x.me, d, t, why.text); x.touch(); })) { why.clear(); set(() {}); } }),
        ]);
  }

  Widget _back(KdColors c) {
    final r = kvReturn(x.books.benefits, x.books.reversed, x.books.cost), done = x.engine.local.tasks.where((t) => t.done).length;
    Widget v(String t, String s, String n) => SizedBox(width: 205, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: TextStyle(fontSize: 12.5, color: c.muted)), Text(s, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)), Text(n, style: TextStyle(fontSize: 12, color: c.muted))]));
    return KvCard(
        title: kdT('العائد على المالك', 'What came back to the owner'),
        end: [KdBtn(icon: _plus, text: kdT('تسجيل قيمة أو تكلفة', 'Record a value or cost'), onTap: _money)],
        child: Wrap(spacing: 10, runSpacing: 8, children: [
          v(kdT('قيمة مؤكدة', 'Confirmed'), '${kvMoney(r.confirmed)}', kdT('ريال، من تسويات معتمدة', 'SAR, from approved settlements')),
          v(kdT('قيمة قيد المراجعة', 'Under review'), '${kvMoney(r.review)}', kdT('ريال، لا تُحسب في العائد', 'SAR, not counted')),
          v(kdT('أثر تشغيلي', 'Operational'), '$done', kdT('مهمة أُنجزت، دون قيمة مالية', 'tasks done, without a money value')),
          v(kdT('العائد', 'Return'), r.percent.value == null ? kdT('غير متاح', 'Not available') : '${r.percent.value!.toStringAsFixed(0)}%', r.percent.value == null ? kdT(r.percent.ar, r.percent.en) : kdT('بعد خصم التكلفة ${kvMoney(x.books.cost!)}', 'after the cost of ${kvMoney(x.books.cost!)}')),
        ]));
  }

  void _money() {
    final ref = TextEditingController(), sum = TextEditingController(), cost = TextEditingController(text: x.books.cost == null ? '' : '${x.books.cost! / 100}');
    var ok = false;
    kvDialog(context, kdT('تسجيل قيمة أو تكلفة', 'Record a value or cost'), (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [KvField(ref, kdT('رقم التسوية في المالية', 'Settlement number'), ltr: true, width: 180), KvField(sum, kdT('المبلغ (ريال)', 'Amount (SAR)'), ltr: true, width: 130), KvField(cost, kdT('تكلفة المشروع (ريال)', 'Project cost (SAR)'), ltr: true, width: 160)]),
          KvSwitch(kdT('اعتمدتها المالية', 'Approved by finance'), ok, (v) => set(() => ok = v)),
          Text(kdT('التسوية الواحدة تُحسب مرة واحدة مهما تعددت القواعد التي أشارت إليها.', 'One settlement counts once, however many rules pointed at it.'), style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
        ]), actions: (context, set) => [
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
            int? m(TextEditingController t) => t.text.trim().isEmpty ? null : ((double.tryParse(t.text.trim()) ?? 0) * 100).round();
            if (kvTry(() { x.gate.need(x.me, KvPerm.owner); if (sum.text.trim().isNotEmpty || ref.text.trim().isNotEmpty) x.books.benefit(x.me, ref.text, '', m(sum) ?? 0, approved: ok); x.books.cost = m(cost); x.touch(); })) Navigator.pop(context);
          })
        ]);
  }
}
