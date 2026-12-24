// KAYAN DESK cameras: the page beside the monitoring room. It only asks kayan/vision (KvService); it holds no address,
// no password and no picture of its own. Nothing here starts with the program: the page has to be switched on in the
// settings and opened, and half a minute after leaving it every picture stops.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_more.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/vision/kv_business.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_engine.dart';
import 'package:flutter_hbb/kayan/vision/kv_events.dart';
import 'package:flutter_hbb/kayan/vision/kv_incident.dart';
import 'package:flutter_hbb/kayan/vision/kv_owner.dart';
import 'package:flutter_hbb/kayan/vision/kv_rules.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';
import 'package:flutter_hbb/kayan/vision/kv_stream.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:window_manager/window_manager.dart';

/// The switch of the whole part. Empty = off, and then there is no tab, no file, no worker.
const String kKdVision = 'kd-vision';
final RxBool kdVisionOn = false.obs;
void kdVisionLoad() => kdVisionOn.value = bind.mainGetLocalOption(key: kKdVision) == 'Y';
Future<void> kdVisionSet(bool v) async {
  await bind.mainSetLocalOption(key: kKdVision, value: v ? 'Y' : '');
  kdVisionOn.value = v;
  if (v) return;
  if (kdTop.value == 3) kdTop.value = 0;
  final s = kvNow;
  kvNow = null;
  await s?.close();
}

/// The one service of this window; made when the page is opened for the first time.
KvService? kvNow;
Future<KvService>? _opening;
Future<KvService> Function() kvStart = () async => KvService.open(Directory('${kdDataFolder()}/vision'));
Future<KvService> kvGet() async => kvNow ?? await (_opening ??= () async {
      try {
        final s = await kvStart();
        kvNow = s;
        final p = kbGet();
        void follow() {
          final w = p?.who;
          if (kvNow != s) return;
          w == null ? s.useMember(null) : s.useMember('${w['member']['user']}', perms: [...w['perms']], branches: (w['member']['branches'] as List?)?.cast<String>(), channels: (w['member']['channels'] as List?)?.cast<String>());
        }

        p?.addListener(follow);
        follow();
        return s;
      } finally {
        _opening = null;
      }
    }());

String kvE(Object e) => e is KvRefused ? kdT(e.ar, e.en) : (e is KbError ? e.text(kdIsAr()) : kdT('تعذّر التنفيذ', 'Not possible'));
void kvSay(Object e) => showToast(e is String ? e : kvE(e), timeout: const Duration(seconds: 4));
bool kvTry(void Function() f, [String? done]) {
  try {
    f();
    if (done != null) kvSay(done);
    return true;
  } catch (e) {
    kvSay(e);
    return false;
  }
}

String kvTime(DateTime t, {bool sec = true}) {
  final l = t.toLocal();
  String p(int n) => '$n'.padLeft(2, '0');
  return '${p(l.hour)}:${p(l.minute)}${sec ? ':${p(l.second)}' : ''}';
}

String kvDay(DateTime t) => '${t.toLocal().day}/${t.toLocal().month}/${t.toLocal().year}';
String kvAgo(Duration d) => d.inMinutes < 1
    ? kdT('قبل ${math.max(0, d.inSeconds)} ثانية', '${math.max(0, d.inSeconds)} seconds ago')
    : d.inHours < 1
        ? kdT('قبل ${d.inMinutes} دقيقة', '${d.inMinutes} minutes ago')
        : d.inDays < 1
            ? kdT('قبل ${d.inHours} ساعة', '${d.inHours} hours ago')
            : kdT('قبل ${d.inDays} يوم', '${d.inDays} days ago');
String kvMoney(num minor) => (minor / 100).toStringAsFixed(2).replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+\.)'), (m) => '${m[1]},');

const kvBlack = Color(0xFF170B2D), kvPaper = Color(0xFFF8F1F6), kvRed = Color(0xFFD8343B), kvAmber = Color(0xFFE09B2D), kvGreen = Color(0xFF2FA765), kvGrey = Color(0xFF8D7E93);

/// A picture that was given, together with its place in the plan. Letting go of it gives both back.
class KvHold {
  final KvService s;
  final KvView view;
  bool _done = false;
  KvHold._(this.s, this.view);
  void release() {
    if (_done) return;
    _done = true;
    scheduleMicrotask(() => s.drop(view)); // a tile ends while the page is being drawn; the news must not reach the page then
    kbGet()?.leave('cameras', view.channel.id);
  }
}

KvRefused kvPlanWhy(KbWhy w) => switch (w) {
      KbWhy.plan => const KvRefused('plan', 'غير مشمول في باقة هذا الفرع', 'Not in the plan of this branch'),
      KbWhy.full => const KvRefused('plan', 'كل أماكن الباقة مستخدمة الآن', 'All places of the plan are in use'),
      KbWhy.offline => const KvRefused('plan', 'تعذّر التحقق من الباقة دون اتصال', 'The plan cannot be checked offline'),
      KbWhy.hold => const KvRefused('plan', 'حصة الفرع ما زالت على الجهاز السابق', 'The share is still with the former computer'),
      KbWhy.choice => const KvRefused('plan', 'هذه الكاميرا خارج اختيار المالك ضمن الباقة', 'This camera is not in the owner’s choice'),
    };
void kvNeedPlan(String feature) {
  if (kbGet()?.has(feature) == false) throw const KvRefused('plan', 'هذه الميزة غير مشمولة في باقة الفرع', 'This is not in the plan of the branch');
}

Future<KvHold> kvHold(KvService s, KvSource src, KvChannel c, {bool main = false, DateTime? from, DateTime? to, int width = 640, int fps = 8}) async {
  if (from != null) kvNeedPlan('playback');
  final p = kbGet();
  final w = await p?.take('cameras', c.id);
  if (w != null) throw kvPlanWhy(w);
  try {
    return KvHold._(s, s.view(src, c, main: main, from: from, to: to, width: width, fps: fps));
  } catch (_) {
    p?.leave('cameras', c.id);
    rethrow;
  }
}

/// Analysis of a channel for the rules, inside the plan. The picture it uses is shared with whoever watches.
Future<void> kvWatch(KvService s, String id) async {
  kvNeedPlan('place_rules');
  final p = kbGet(), w = await p?.take('analytics', id);
  if (w != null) throw kvPlanWhy(w);
  try {
    s.watch(id);
    unawaited(p?.used('vision', 'place_rules') ?? Future.value());
  } catch (_) {
    p?.leave('analytics', id);
    rethrow;
  }
}

void kvUnwatch(KvService s, String id) {
  s.unwatch(id);
  kbGet()?.leave('analytics', id);
}

(String, Color, String) kvLiveText(KvLive l) => switch (l) {
      KvLive.live => (kdT('مباشر', 'Live'), kvGreen, ''),
      KvLive.connecting => (kdT('جارٍ الاتصال', 'Connecting'), kvAmber, ''),
      KvLive.frozen => (kdT('الصورة متجمدة', 'Picture stuck'), kvRed, kdT('هذه ليست صورة حية. البث يصل لكنه لا يتغير', 'This is not live. The stream arrives but does not change')),
      KvLive.lost => (kdT('انقطع البث', 'Lost'), kvRed, kdT('تُعاد المحاولة تلقائياً', 'It tries again by itself')),
      KvLive.denied => (kdT('رُفض الدخول', 'Login refused'), kvRed, kdT('راجع حساب المشاهدة. لن تُكرَّر المحاولة', 'Check the viewing account. It will not try again')),
      KvLive.weakLogin => (kdT('دخول غير آمن', 'Unsafe login'), kvRed, kdT('الجهاز يطلب كلمة المرور دون تشفير، فلم تُرسل', 'The device wants the password in the clear, so it was not sent')),
      KvLive.unsupported => (kdT('ترميز غير مدعوم', 'Codec not supported'), kvAmber, kdT('اختر H.264 من إعدادات الجهاز', 'Choose H.264 on the device')),
      KvLive.busy => (kdT('الجهاز مشغول', 'Device busy'), kvAmber, kdT('وصل الجهاز إلى حد المشاهدين', 'The device reached its limit of viewers')),
      KvLive.missing => (kdT('لا يوجد بث', 'No stream'), kvGrey, kdT('المسار غير موجود على الجهاز', 'The path is not on the device')),
      KvLive.blocked => (kdT('أُوقف العرض', 'Stopped'), kvGrey, kdT('لم يعد مسموحاً', 'No longer allowed')),
      KvLive.ended => (kdT('انتهى المقطع', 'End of the clip'), kvGrey, ''),
      KvLive.off => (kdT('متوقف', 'Off'), kvGrey, ''),
    };

// ---------- small pieces ----------
class KvPill extends StatelessWidget {
  final String text;
  final Color color;
  final bool dark;
  const KvPill(this.text, this.color, {Key? key, this.dark = false}) : super(key: key);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
        decoration: BoxDecoration(color: dark ? const Color(0xB8170B2D) : color.withOpacity(0.16), borderRadius: BorderRadius.circular(9)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.4, color: dark ? kvPaper : KdColors.of(context).ink))),
        ]),
      );
}

class KvCard extends StatelessWidget {
  final String? title;
  final List<Widget> end;
  final Widget child;
  final bool fill;
  const KvCard({Key? key, this.title, this.end = const [], required this.child, this.fill = false}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min, children: [
        if (title != null)
          Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(child: Text(title!, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.accentText))),
                ...end
              ])),
        fill ? Expanded(child: child) : child,
      ]),
    );
  }
}

/// A line of a list: words, a quiet second line, something at the end.
class KvRow extends StatelessWidget {
  final String text, sub;
  final Widget? lead;
  final List<Widget> end;
  final VoidCallback? onTap;
  final bool on;
  const KvRow(this.text, {Key? key, this.sub = '', this.lead, this.end = const [], this.onTap, this.on = false}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Material(
      color: on ? c.select : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(children: [
            if (lead != null) ...[lead!, const SizedBox(width: 8)],
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.ink)),
              if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.4, color: c.muted)),
            ])),
            for (final e in end) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: e),
          ]),
        ),
      ),
    );
  }
}

class KvDrop<T> extends StatelessWidget {
  final T value;
  final Map<T, String> items;
  final void Function(T) onPick;
  final String? label;
  final double width;
  const KvDrop({Key? key, required this.value, required this.items, required this.onPick, this.label, this.width = 150}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final b = Container(
      width: width,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.fieldBorder)),
      child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
              value: items.containsKey(value) ? value : null,
              isExpanded: true,
              isDense: true,
              style: TextStyle(fontSize: 13.5, color: c.ink, fontFamily: DefaultTextStyle.of(context).style.fontFamily),
              items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => v is T ? onPick(v) : null)),
    );
    return label == null ? b : KvLabel(label!, b);
  }
}

class KvLabel extends StatelessWidget {
  final String text;
  final Widget child;
  const KvLabel(this.text, this.child, {Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(text, style: TextStyle(fontSize: 12, color: KdColors.of(context).muted)),
        const SizedBox(height: 2),
        child,
      ]);
}

class KvField extends StatelessWidget {
  final TextEditingController ctl;
  final String label;
  final double width;
  final bool ltr, secret;
  final int lines;
  final void Function(String)? onChanged, onDone;
  const KvField(this.ctl, this.label, {Key? key, this.width = 150, this.ltr = false, this.secret = false, this.lines = 1, this.onChanged, this.onDone}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final b = OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.fieldBorder));
    return SizedBox(
        width: width,
        child: KvLabel(
            label,
            Semantics(
                label: label,
                child: TextField(
                    controller: ctl,
                    obscureText: secret,
                    enableSuggestions: !secret,
                    autocorrect: false,
                    maxLines: lines,
                    onChanged: onChanged,
                    onSubmitted: onDone,
                    textDirection: ltr ? TextDirection.ltr : null,
                    style: TextStyle(fontSize: 13.5, color: c.ink),
                    decoration: InputDecoration(isDense: true, filled: true, fillColor: c.surface, contentPadding: EdgeInsets.symmetric(horizontal: 9, vertical: lines == 1 ? 10.5 : 8), border: b, enabledBorder: b)))));
  }
}

class KvSwitch extends StatelessWidget {
  final String text, tip;
  final bool value;
  final void Function(bool)? onChanged;
  const KvSwitch(this.text, this.value, this.onChanged, {Key? key, this.tip = ''}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final r = Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(height: 26, width: 40, child: FittedBox(child: Semantics(label: text, child: Switch(value: value, onChanged: onChanged, thumbColor: WidgetStatePropertyAll(onChanged == null ? kvGrey : value ? const Color(0xFFF0C95C) : const Color(0xFF9A8FA3)), trackColor: WidgetStatePropertyAll(value ? const Color(0xFF8A45A8).withOpacity(onChanged == null ? .4 : 1) : Colors.transparent), trackOutlineColor: WidgetStatePropertyAll(value ? const Color(0xFFD0A646) : const Color(0xFF7D7288)))))),
      if (text.isNotEmpty) ...[const SizedBox(width: 4), Text(text, style: TextStyle(fontSize: 13.5, color: KdColors.of(context).ink))],
    ]);
    return tip.isEmpty ? r : Tooltip(message: tip, child: r);
  }
}

/// The short guide inside the program: where, how, and how to stop.
void kvGuide(BuildContext context) => kvDialog(
    context,
    kdT('دليل سريع', 'Quick guide'),
    width: 640,
    (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (a, b) in [
            (kdT('أين تظهر الكاميرات؟', 'Where are the cameras?'), kdT('الإعدادات، ثم «عام»، ثم «إظهار تبويب كاميرات المراقبة». التبويب بجانب غرفة المتابعة، وكل منهما يعمل دون الآخر.', 'Settings > General > Show the "Cameras" tab. It sits next to the monitoring room; each works without the other.')),
            (kdT('إضافة مسجل واختيار قنواته', 'Add a recorder and pick its channels'), kdT('«+ إضافة كاميرا»: اكتب الفرع والعنوان والدخول ثم «اختبار الجهاز»، وبعده اختر القنوات وسمِّها. لا يُفحص أي جهاز لم تكتب عنوانه.', '"+ Add camera": branch, address and login, then "Test the device", then choose and name the channels. No device is searched for.')),
            (kdT('ربط كاشير بكاميرته', 'Link a till to its camera'), kdT('في الخطوة الثالثة من الإضافة، أو من «الأجهزة وصحة النظام»، ثم الأماكن: حدد مكان الكاشير واكتب رقمه.', 'In the third step, or in "Devices and health" > Places: mark the till and write its number.')),
            (kdT('تجربة قاعدة قبل تشغيلها', 'Try a rule before using it'), kdT('«القواعد الذكية»: اختر القاعدة، ثم «اختبار القاعدة». ابدأ بحالة «اختبار بلا إرسال»، ثم انتقل إلى التنبيه.', '"Smart rules": pick a rule, then test it. Begin with "test without sending", then move to alerts.')),
            (kdT('إيقاف المشاهدة', 'Stop watching'), kdT('زر الإيقاف أعلى الشبكة، أو «إيقاف كل الصور والتحليل الآن» من هذه القائمة. مغادرة التبويب توقفها بعد نصف دقيقة. التسجيل الأصلي في جهازك لا يتأثر.', 'The pause button above the grid, or "Stop every picture and analysis now" in this menu. Leaving the tab stops them after half a minute. Your recorder keeps recording.')),
            (kdT('لماذا لا تعمل ميزة؟', 'Why is something not available?'), kdT('السبب مكتوب مكانها: الباقة، أو صلاحية المستخدم، أو موافقة نظامية، أو أن الكاميرا نفسها لا تدعمها. تفصيل كل كاميرا في «الأجهزة وصحة النظام».', 'The reason is written in its place: the plan, the user’s permission, a legal permit, or the camera itself. Each camera’s details are in "Devices and health".')),
          ])
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: KdColors.of(context).accentText)), const SizedBox(height: 2), Text(b, style: TextStyle(fontSize: 13.5, height: 1.6, color: KdColors.of(context).ink))])),
        ]));

/// Links, chips and ticks of these pages in the KAYAN colours; the original pages keep theirs.
Widget kvTheme(BuildContext context, Widget child) {
  final c = KdColors.of(context), t = Theme.of(context);
  return Theme(
      data: t.copyWith(
          textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: c.accentText, textStyle: const TextStyle(fontFamily: 'KayanArabic', fontSize: 13.5, fontWeight: FontWeight.w500), minimumSize: const Size(0, 30), padding: const EdgeInsets.symmetric(horizontal: 8))),
          chipTheme: ChipThemeData(
              backgroundColor: c.surface,
              selectedColor: c.select,
              disabledColor: c.surface.withOpacity(.4),
              checkmarkColor: c.accentText,
              side: BorderSide(color: c.fieldBorder),
              labelStyle: TextStyle(fontFamily: 'KayanArabic', fontSize: 13, fontWeight: FontWeight.w500, color: c.ink),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
          progressIndicatorTheme: const ProgressIndicatorThemeData(color: kdCardGold)),
      child: child);
}

Future<T?> kvDialog<T>(BuildContext context, String title, Widget Function(BuildContext c, StateSetter set) child, {double width = 560, double? height, List<Widget> Function(BuildContext c, StateSetter set)? actions}) => showDialog<T>(
    context: context,
    builder: (dc) => StatefulBuilder(builder: (sc, set) {
          final c = KdColors.of(sc), box = MediaQuery.sizeOf(sc);
          return kvTheme(sc, Dialog(
              backgroundColor: c.surface,
              insetPadding: const EdgeInsets.all(20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
              child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width, maxHeight: math.min(box.height - 40, height ?? 640)),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(height: 3.5, decoration: const BoxDecoration(gradient: kdBrandLine, borderRadius: BorderRadius.vertical(top: Radius.circular(14)))),
                    Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 4),
                        child: Row(children: [
                          Expanded(child: Text(title, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: c.accentText))),
                          KdIconButton(icon: '<path d="M5 5l14 14M19 5L5 19"/>', label: kdT('إغلاق', 'Close'), color: c.ink, size: 15, onTap: () => Navigator.pop(dc)),
                        ])),
                    Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: child(sc, set))),
                    if (actions != null)
                      Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 6, children: actions(sc, set))),
                  ]))));
        }));

/// Why something is not there, and the one thing that helps. A plan never hides behind a permission or the other way.
class KvWhy extends StatelessWidget {
  final Object error;
  final bool dark;
  final VoidCallback? again;
  const KvWhy(this.error, {Key? key, this.dark = false, this.again}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final e = error, c = KdColors.of(context), code = e is KvRefused ? e.code : '';
    final (String, VoidCallback)? act = switch (code) {
      'plan' => (kdT('الباقات', 'Plans'), () => kdPlansOpen(context)),
      'off' => (kdT('إعدادات الكاميرات', 'Camera settings'), () => kvGo.value = KvPage.devices),
      'permit' => (kdT('التصاريح', 'Permits'), () => kvGo.value = KvPage.privacy),
      'permission' => kbGet() == null ? null : (kdT('دخول بمستخدم آخر', 'Sign in'), () => kdPlansOpen(context)),
      _ => again == null ? null : (kdT('إعادة المحاولة', 'Try again'), again!),
    };
    return Center(
        child: SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              KdIcon(KdIcons.shield, size: 24, color: dark ? kdCardGold : c.accentText),
              const SizedBox(height: 6),
              Text(kvE(e), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.5, color: dark ? kvPaper : c.ink)),
              if (act != null) TextButton(onPressed: act.$2, child: Text(act.$1)),
            ])));
  }
}

// ---------- one camera ----------
/// The picture of one channel, live or from the recorder. It says what it is, and an old picture never looks live.
class KvTileView extends StatefulWidget {
  final KvService s;
  final KvSource source;
  final KvChannel channel;
  final bool main;
  final DateTime? from, to;
  final VoidCallback? onTap;
  final List<Widget> tools;
  final int across; // pictures on the page: smaller ones ask for less
  final void Function(KvView? v)? onView;
  const KvTileView({Key? key, required this.s, required this.source, required this.channel, this.main = false, this.from, this.to, this.onTap, this.tools = const [], this.across = 4, this.onView}) : super(key: key);
  @override
  State<KvTileView> createState() => _KvTileViewState();
}

class _KvTileViewState extends State<KvTileView> {
  KvHold? _h;
  Object? _why;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    _open();
    widget.s.addListener(_look);
  }

  @override
  void didUpdateWidget(KvTileView old) {
    super.didUpdateWidget(old);
    if (old.channel.id != widget.channel.id || old.main != widget.main || old.from != widget.from || old.s != widget.s) {
      if (old.s != widget.s) {
        old.s.removeListener(_look);
        widget.s.addListener(_look);
      }
      _open();
    }
  }

  Future<void> _open() async {
    final t = ++_turn;
    _h?.release();
    _h = null;
    _why = null;
    try {
      final n = widget.across;
      final h = await kvHold(widget.s, widget.source, widget.channel, main: widget.main, from: widget.from, to: widget.to, width: n > 9 ? 400 : 640, fps: n > 16 ? 3 : (n > 9 ? 5 : 8));
      if (!mounted || t != _turn) return h.release();
      _h = h;
      widget.onView?.call(h.view);
      if (widget.from == null) unawaited(kbGet()?.used('vision', 'live_grid') ?? Future.value());
    } catch (e) {
      if (!mounted || t != _turn) return;
      _why = e;
    }
    if (mounted) setState(() {});
  }

  void _look() {
    if (!mounted) return;
    final v = _h?.view;
    if (v != null && v.closed) {
      _why = v.taken ?? const KvRefused('stopped', 'توقف العرض', 'The view stopped');
      _h!.release();
      _h = null;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _turn++;
    widget.s.removeListener(_look);
    _h?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _h?.view, archive = widget.from != null;
    final name = '${widget.s.engine.branches[widget.source.branch]?.name ?? ''} · ${widget.channel.name}';
    return Material(
      color: kvBlack,
      child: InkWell(
        onDoubleTap: widget.onTap,
        child: Stack(fit: StackFit.expand, children: [
          if (_why != null)
            KvWhy(_why!, dark: true, again: _open)
          else if (v != null)
            AnimatedBuilder(
                animation: Listenable.merge([v.stream, v.stream.frame]),
                builder: (context, _) {
                  final st = v.stream.state, f = v.stream.frame.value;
                  final (word, color, hint) = kvLiveText(st);
                  final bad = st != KvLive.live && !(archive && st == KvLive.ended);
                  return Stack(fit: StackFit.expand, children: [
                    if (f != null) Opacity(opacity: bad ? .28 : 1, child: RawImage(image: f.image, fit: BoxFit.contain)),
                    if (bad)
                      Center(
                          child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Text(word, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color)),
                                if (hint.isNotEmpty) Text(hint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: kvPaper)),
                                if (st == KvLive.lost && v.stream.since != null) Text(kdT('منذ ${kvTime(v.stream.since!)}', 'Since ${kvTime(v.stream.since!)}'), style: const TextStyle(fontSize: 12, color: kvPaper)),
                                if ({KvLive.denied, KvLive.missing, KvLive.busy}.contains(st)) TextButton(onPressed: v.stream.retry, child: Text(kdT('إعادة المحاولة', 'Try again'))),
                              ]))),
                    // always at the right: cameras print their own clock at the left
                    Positioned(
                        top: 5,
                        left: 5,
                        right: 5,
                        child: Row(mainAxisAlignment: kdIsAr() ? MainAxisAlignment.start : MainAxisAlignment.end, children: [
                          Flexible(child: KvPill(archive ? kdT('تسجيل${f?.source == null ? '' : ' · ${kvDay(f!.source!)} ${kvTime(f.source!)}'}', 'Recording${f?.source == null ? '' : ' · ${kvDay(f!.source!)} ${kvTime(f.source!)}'}') : word, archive ? kdCardGold : color, dark: true)),
                          if (widget.source.lab) ...[const SizedBox(width: 4), KvPill(kdT('مختبر', 'Lab'), kdCardGold, dark: true)],
                        ])),
                  ]);
                })
          else
            const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: kdCardGold))),
          PositionedDirectional(
              start: 5,
              bottom: 5,
              end: 5,
              child: Row(children: [
                Expanded(
                    child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: const Color(0xB8170B2D), borderRadius: BorderRadius.circular(5)),
                        child: Text(name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kvPaper))))),
                ...widget.tools,
              ])),
        ]),
      ),
    );
  }
}

// ---------- the page ----------
enum KvPage { overview, live, records, rules, devices, privacy, analytics }

final Rx<KvPage> kvGo = KvPage.live.obs;
const kvGridSizes = [1, 4, 9, 16, 25, 36];

class KdVisionPage extends StatefulWidget {
  const KdVisionPage({Key? key}) : super(key: key);
  @override
  State<KdVisionPage> createState() => _KdVisionPageState();
}

class _KdVisionPageState extends State<KdVisionPage> with WindowListener {
  static const _grace = Duration(seconds: 30);
  KvService? s;
  Object? _failed;
  String branch = '';
  int per = 4, at = 0;
  String? big;
  bool alerts = true, _hidden = false, _paused = false, _asleep = false;
  Timer? _leave;
  final _subs = <Worker>[];
  final _keys = FocusNode(debugLabel: 'cameras'); // the shortcuts work as soon as the page opens, without a click first

  bool get _here => kdTop.value == 3 && kdVisionOn.value && !_hidden;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _subs.add(ever(kdTop, (_) => _look()));
    _subs.add(ever(kdVisionOn, (_) {
      if (!kdVisionOn.value) {
        s?.removeListener(_draw);
        s = null;
      }
      _look();
    }));
    _subs.add(ever(kvGo, (_) => _draw()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  Future<void> _look() async {
    if (!mounted) return;
    if (!_here) {
      if (s != null && !_asleep) {
        _leave ??= Timer(_grace, () {
          _leave = null;
          if (mounted) setState(() => _asleep = true); // pictures go; analysis that a person started goes on
        });
      }
      return _draw();
    }
    _leave?.cancel();
    _leave = null;
    _asleep = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _here && !_keys.hasFocus) _keys.requestFocus();
    });
    if (s == null) {
      try {
        final x = await kvGet();
        if (!mounted || !kdVisionOn.value) return;
        s = x..addListener(_draw);
        if (x.layouts.isEmpty) kvFirstLayouts(x);
        _failed = null;
      } catch (e) {
        _failed = e;
      }
    }
    _draw();
  }

  void _draw() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final w in _subs) {
      w.dispose();
    }
    _leave?.cancel();
    windowManager.removeListener(this);
    _keys.dispose();
    s?.removeListener(_draw);
    super.dispose();
  }

  void _hide(bool v) {
    if (_hidden == v) return;
    _hidden = v;
    _look();
  }

  @override
  void onWindowClose() => _hide(true);
  @override
  void onWindowMinimize() => _hide(true);
  @override
  void onWindowRestore() => _hide(false);
  @override
  void onWindowFocus() => _hide(false);

  Future<void> _full(bool v) async {
    if (stateGlobal.fullscreen.value == v) return;
    stateGlobal.setFullscreen(v);
    if (!v && stateGlobal.isMaximized.value) stateGlobal.windowBorderWidth.value = 0;
    _draw();
    await windowManager.setFullScreen(v);
  }

  void setSize(int n) {
    if (n > 1) {
      try {
        kvNeedPlan('live_grid');
      } catch (e) {
        return kvSay(e);
      }
    }
    setState(() {
      per = n;
      at = 0;
      big = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), x = s;
    if (kdTop.value != 3 && x == null) return const SizedBox();
    if (_failed != null) return KdPanel(child: KdEmpty(icon: KdIcons.shield, text: kdT('تعذّر فتح إعدادات الكاميرات\n$_failed', 'The camera settings could not be opened\n$_failed'), action: kdT('إعادة المحاولة', 'Try again'), onAction: _look));
    if (x == null) return const Center(child: CircularProgressIndicator());
    final page = kvGo.value, full = stateGlobal.fullscreen.value;
    final list = x.seen(branch: branch.isEmpty ? null : branch);
    final pages = math.max(1, (list.length / per).ceil());
    if (at >= pages) at = pages - 1;
    return kvTheme(context, CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => big != null ? setState(() => big = null) : _full(false),
        const SingleActivator(LogicalKeyboardKey.f11): () => _full(!full),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => setState(() => at = (at + 1) % pages),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => setState(() => at = (at - 1 + pages) % pages),
        for (var i = 0; i < 4; i++) SingleActivator([LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4][i], control: true): () => setSize(kvGridSizes[i]),
      },
      child: Focus(
        focusNode: _keys,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: 42, child: Padding(padding: const EdgeInsetsDirectional.only(start: 8, end: 6), child: LayoutBuilder(builder: (context, b) => _bar(c, x, b.maxWidth, list.length, pages, full)))),
          if (x.emergency.on) _strip(kvRed, kdT('وضع الطوارئ: مشاهدة فقط حتى ${kvTime(x.emergency.until!)}، وكل خطوة مسجلة', 'Emergency mode: view only until ${kvTime(x.emergency.until!)}; every step is logged'), kdT('إنهاء', 'End'), () => kvTry(() => x.emergency.stop(x.me))),
          if (x.labOn) KvLabStrip(x),
          Expanded(
              child: _asleep
                  ? const SizedBox()
                  : x.needSign && x.member == null
                      ? KdPanel(child: KdEmpty(icon: KdIcons.shield, text: kdT('الكاميرات محمية بمستخدمي المنشأة\nسجّل الدخول باسمك لتظهر لك كاميراتك المسموحة.', 'The cameras are protected by company users\nSign in to see the cameras you may see.'), action: kdT('تسجيل الدخول', 'Sign in'), onAction: () => kdPlansOpen(context)))
                      : switch (page) {
                          KvPage.live => _live(x, list),
                          KvPage.overview => KvOverview(x, onCase: _review),
                          KvPage.records => KvRecords(x, list, key: ValueKey('rec$branch')),
                          KvPage.rules => KvRulesPage(x),
                          KvPage.devices => KvDevicesPage(x),
                          KvPage.privacy => KvPrivacyPage(x),
                          KvPage.analytics => KvAnalyticsPage(x),
                        }),
        ]),
      ),
    ));
  }

  Widget _strip(Color color, String text, String act, VoidCallback onTap) => Container(
      color: color.withOpacity(.2),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(children: [Expanded(child: Text(text, style: const TextStyle(fontSize: 13))), TextButton(onPressed: onTap, child: Text(act))]));

  Widget _bar(KdColors c, KvService x, double w, int n, int pages, bool full) {
    final page = kvGo.value, tight = w < 1010, live = page == KvPage.live;
    const gap = SizedBox(width: 6);
    Widget tab(KvPage p, String ar, String en) => Semantics(
        selected: page == p,
        button: true,
        child: Material(
            color: page == p ? c.select : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => kvGo.value = p,
                child: Container(height: 32, padding: EdgeInsets.symmetric(horizontal: tight ? 7 : 10), alignment: Alignment.center, child: Text(kdT(ar, en), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: page == p ? c.accentText : c.ink))))));
    final names = {'': kdT('كل الفروع', 'All branches'), ...x.myBranches};
    return Row(children: [
      if (x.gate.may(x.me, KvPerm.devices)) ...[
        KdBtn(icon: '<path d="M12 4.500v15M4.500 12h15"/>', text: kdT('إضافة كاميرا', 'Add camera'), main: true, small: tight, onTap: () => kvAddSource(context, x)),
        gap,
      ],
      if (names.length > 2) ...[KvDrop<String>(value: branch, items: names, width: tight ? 112 : 140, onPick: (v) => setState(() => branch = v)), gap],
      Expanded(
          child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                tab(KvPage.overview, 'نظرة عامة', 'Overview'),
                tab(KvPage.live, 'البث المباشر', 'Live'),
                tab(KvPage.records, 'التسجيلات', 'Recordings'),
                tab(KvPage.rules, 'القواعد الذكية', 'Smart rules'),
                tab(KvPage.analytics, 'حركة المتجر', 'Store activity'),
              ]))),
      if (live && n > 0) ...[
        if (pages > 1) ...[
          KdIconButton(icon: kdIsAr() ? '<path d="M9 5l7 7-7 7"/>' : '<path d="M15 5l-7 7 7 7"/>', label: kdT('السابق', 'Previous'), color: c.accentText, size: 15, box: 26, onTap: () => setState(() => at = (at - 1 + pages) % pages)),
          Text('${at + 1} / $pages', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: c.ink)),
          KdIconButton(icon: kdIsAr() ? '<path d="M15 5l-7 7 7 7"/>' : '<path d="M9 5l7 7-7 7"/>', label: kdT('التالي', 'Next'), color: c.accentText, size: 15, box: 26, onTap: () => setState(() => at = (at + 1) % pages)),
        ],
        KdChoices(values: tight ? const [1, 4, 9, 16] : kvGridSizes, value: per, text: (n) => '$n', label: (n) => kdT('شبكة $n (Ctrl+1 إلى 4)', 'Grid of $n (Ctrl+1 to 4)'), onPick: setSize),
        gap,
        KdIconButton(
            icon: _paused ? '<path d="M7 4.500l12 7.500-12 7.500z"/>' : '<path d="M8 5v14M16 5v14"/>',
            label: _paused ? kdT('تشغيل البث', 'Start') : kdT('إيقاف البث', 'Stop'),
            color: c.accentText,
            size: 17,
            onTap: () => setState(() => _paused = !_paused)),
        KdIconButton(icon: '<path d="M6 9a6 6 0 0 1 12 0c0 6 2.500 7.500 2.500 7.500h-17S6 15 6 9z"/><path d="M10 20h4"/>', label: kdT('لوحة التنبيهات', 'Alerts'), toggled: alerts, background: alerts ? c.select : null, color: c.accentText, size: 18, onTap: () => setState(() => alerts = !alerts)),
      ],
      KdIconButton(icon: full ? '<path d="M9 3v6H3M21 9h-6V3M15 21v-6h6M3 15h6v6"/>' : '<path d="M3 9V3h6M15 3h6v6M21 15v6h-6M9 21H3v-6"/>', label: full ? kdT('إنهاء ملء الشاشة', 'Exit full screen') : kdT('ملء الشاشة', 'Full screen'), color: c.accentText, size: 17, onTap: () => _full(!full)),
      Builder(builder: (b) => KdIconButton(icon: KdIcons.gear, label: kdT('إعدادات الكاميرات', 'Camera settings'), color: c.accentText, size: 18, onTap: () => _menu(b, x))),
    ]);
  }

  Future<void> _menu(BuildContext b, KvService x) async {
    final o = (b.findRenderObject() as RenderBox).localToGlobal(const Offset(0, 36));
    final pick = await showMenu<VoidCallback>(context: b, position: kdMenuAt(b, o), items: [
      for (final (t, f) in <(String, VoidCallback)>[
        if (x.gate.may(x.me, KvPerm.health)) (kdT('الأجهزة وصحة النظام', 'Devices and health'), () => kvGo.value = KvPage.devices),
        if (x.gate.may(x.me, KvPerm.privacy)) (kdT('الصلاحيات والخصوصية', 'Permissions and privacy'), () => kvGo.value = KvPage.privacy),
        if (kbGet() != null) (kdT('الباقات والمستخدمون', 'Plans and users'), () => kdPlansOpen(context)),
        if (x.gate.may(x.me, KvPerm.emergency) && !x.emergency.on) (kdT('وضع الطوارئ (15 دقيقة، مشاهدة فقط)', 'Emergency mode (15 minutes, view only)'), () => kvTry(() {
              x.emergency.start(x.me, branch.isEmpty ? (x.myBranches.keys.firstOrNull ?? '') : branch);
              kvGo.value = KvPage.live;
            })),
        if (kvLabAllowed) x.labOn ? (kdT('إيقاف المختبر', 'Stop the laboratory'), () => x.stopLab()) : (kdT('تشغيل المختبر', 'Start the laboratory'), () => kvLabStart(x)),
        (kdT('دليل سريع', 'Quick guide'), () => kvGuide(context)),
        (kdT('إيقاف كل الصور والتحليل الآن', 'Stop every picture and analysis now'), () {
          x.watching.toList().forEach((id) => kvUnwatch(x, id));
          x.stopAll();
          setState(() => _paused = true);
        }),
      ])
        PopupMenuItem(height: 38, value: f, child: Text(t, style: const TextStyle(fontSize: 14)))
    ]);
    pick?.call();
  }

  Widget _live(KvService x, List<(KvSource, KvChannel)> list) {
    if (x.sources.isEmpty) return KvFirst(x);
    if (list.isEmpty) return const KdPanel(child: KvWhy(KvRefused('permission', 'لا توجد كاميرات مسموحة لك هنا', 'No cameras you may see here')));
    if (_paused) return KdPanel(child: KdEmpty(icon: KdIcons.eyeOff, text: kdT('البث متوقف\nلا يعمل أي اتصال بالكاميرات.', 'The pictures are stopped\nNo connection to the cameras is open.'), action: kdT('تشغيل البث', 'Start'), onAction: () => setState(() => _paused = false)));
    final b = list.where((e) => e.$2.id == big).firstOrNull;
    final shown = b != null ? [b] : list.skip(at * per).take(per).toList();
    Widget tile((KvSource, KvChannel) e, {bool main = false}) => KvTileView(
            key: ValueKey('${main ? 'big' : 'sub'}-${e.$2.id}'),
            s: x,
            source: e.$1,
            channel: e.$2,
            main: main,
            across: per,
            onTap: () => setState(() => big = main ? null : e.$2.id),
            tools: [
              if (x.watching.contains(e.$2.id)) KvPill(kdT('يُحلَّل', 'Analysed'), kdCardGold, dark: true),
              KdIconButton(icon: main ? '<path d="M9 3v6H3M21 9h-6V3M15 21v-6h6M3 15h6v6"/>' : '<path d="M3 9V3h6M15 3h6v6M21 15v6h-6M9 21H3v-6"/>', label: main ? kdT('كل الكاميرات (Esc)', 'All cameras (Esc)') : kdT('تكبير', 'Enlarge'), color: kvPaper, size: 14, box: 26, onTap: () => setState(() => big = main ? null : e.$2.id)),
            ]);
    final wall = ColoredBox(
        color: const Color(0xFF3A2744),
        child: b != null
            ? tile(b, main: true)
            : LayoutBuilder(builder: (context, box) {
                const g = 3.0;
                final cols = kdWallColumns(shown.length, box.biggest), rows = (shown.length / cols).ceil();
                final h = (box.maxHeight - g * (rows - 1)) / rows, w = (box.maxWidth - g * (cols - 1)) / cols;
                return Wrap(spacing: g, runSpacing: g, children: [for (final e in shown) SizedBox(width: w - .01, height: h - .01, child: tile(e)), for (var i = shown.length; i < cols * rows; i++) SizedBox(width: w - .01, height: h - .01, child: const ColoredBox(color: Color(0xFF170B2D)))]);
              }));
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: wall),
      if (alerts && x.gate.may(x.me, KvPerm.review)) SizedBox(width: 292, child: KvAlerts(x, branch: branch, onCase: _review)),
    ]);
  }

  void _review(KvCase k) => kvReview(context, s!, k.id);
}

Future<void> kvLabStart(KvService x) async {
  try {
    kvSay(kdT('يجري تجهيز فروع وكاميرات مصطنعة على هذا الجهاز…', 'Preparing invented branches and cameras on this computer…'));
    await x.startLab();
    for (final id in ['lab-nvr/ch3', 'lab-nvr/ch4']) {
      if (x.channel(id) != null) await kvWatch(x, id);
    }
    // the shelf is full now: this is the picture to compare with
    for (var i = 0; i < 80; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
      if (!x.labOn) return;
      if (x.lastLook('lab-nvr/ch3') != null && (x.channel('lab-nvr/ch4') == null || x.lastLook('lab-nvr/ch4') != null)) break;
    }
    for (final z in [...x.zones.where((z) => z.id.startsWith('lab-') && z.to == null && {KvZoneUse.shelf, KvZoneUse.aisle}.contains(z.use) && !z.calibrated)]) {
      if (x.lastLook(z.channel) != null) x.calibrate(z);
    }
    kvLabBoards(x);
  } catch (e) {
    kvSay(e);
  }
}

/// First visit: what can be done here, and exactly why the rest cannot.
class KvFirst extends StatelessWidget {
  final KvService x;
  const KvFirst(this.x, {Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Padding(
        padding: const EdgeInsets.all(6),
        child: KdPanel(
            child: Center(
                child: SingleChildScrollView(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          KdIcon(kvCamIcon, size: 40, color: c.accentText),
                          const SizedBox(height: 10),
                          Text(kdT('لا توجد كاميرات بعد', 'No cameras yet'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: c.ink)),
                          const SizedBox(height: 12),
                          Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
                            KdBtn(icon: '<path d="M12 4.500v15M4.500 12h15"/>', text: kdT('إضافة كاميرا أو مسجل', 'Add camera or recorder'), main: true, onTap: () => kvAddSource(context, x)),
                            if (kvLabAllowed) KdBtn(icon: '<path d="M7 4.500l12 7.500-12 7.500z"/>', text: kdT('تجربة ببيانات اصطناعية', 'Try with invented data'), onTap: () => kvLabStart(x)),
                          ]),
                          const SizedBox(height: 14),
                          if (!kKvRealSources)
                            Text(
                                kdT('هذه النسخة لا تتصل بكاميرات حقيقية بعد. المتبقي: توثيق الموافقة النظامية للفرع، ثم اعتماد كيان لطراز الكاميرا.${kvLabAllowed ? '' : '\nلا يوجد عرض تجريبي في هذه النسخة، حتى لا يُظن أنه بث حقيقي.'}',
                                    'This build does not connect to real cameras yet. Still needed: the legal permit of the branch, then KAYAN’s approval of the camera model.${kvLabAllowed ? '' : '\nThere is no demonstration here, so nothing can be taken for a real picture.'}'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, height: 1.7, color: c.muted)),
                        ]))))));
  }
}

const kvCamIcon = '<path d="M3 7.500l13-3.500 2 7-13 3.500z"/><path d="M18 8l3 1.500-1 3.500-3-.500M8 14l-1 6M4 20h6"/>';

/// The laboratory's levers. Everything they cause passes the same door as a real source.
class KvLabStrip extends StatelessWidget {
  final KvService x;
  const KvLabStrip(this.x, {Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    Widget b(String ar, String en, String w, [Object? v, Object? back]) => _LabKey(x, kdT(ar, en), w, v, back);
    return Container(
      height: 32,
      color: kdCardGold.withOpacity(.16),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        Text(kdT('مختبر: بيانات وكاميرات مصطنعة', 'Laboratory: invented data and cameras'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.ink)),
        const SizedBox(width: 8),
        Expanded(
            child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  b('إفراغ الرف', 'Empty shelf', 'shelf', .95, 0),
                  b('حجب الممر', 'Block aisle', 'aisle', true, false),
                  b('انقطاع كاشير 02', 'Cut till 02', 'offline', true, false),
                  b('تجميد كاشير 02', 'Freeze till 02', 'frozen', true, false),
                  b('تحريك كاميرا الرف', 'Move shelf camera', 'moved', true, false),
                  b('تغطية كاميرا الرف', 'Cover shelf camera', 'covered', true, false),
                  b('فتح الدرج', 'Open drawer', 'drawer.sensor', true, false),
                  b('بيع', 'Sale', 'sale'),
                  b('حذف بعد الإجمالي', 'Remove after total', 'remove'),
                  b('تسرب ماء', 'Water leak', 'leak', true, false),
                  b('عطل المحوّل', 'Switch down', 'switch', true, false),
                  b('يوم حركة تجريبي', 'Invented day', 'day'),
                ]))),
      ]),
    );
  }
}

class _LabKey extends StatefulWidget {
  final KvService x;
  final String text, what;
  final Object? v, back;
  const _LabKey(this.x, this.text, this.what, this.v, this.back);
  @override
  State<_LabKey> createState() => _LabKeyState();
}

class _LabKeyState extends State<_LabKey> {
  bool on = false;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: InkWell(
          onTap: () => kvTry(() {
                widget.x.lab(widget.what, on ? widget.back : widget.v);
                if (widget.back != null) setState(() => on = !on);
              }),
          borderRadius: BorderRadius.circular(9),
          child: KvPill(widget.text, on ? kvRed : kvGrey)));
}

// ---------- alerts ----------
Color kvPrio(KvPriority p) => const [kvGrey, kdCardGold, kvAmber, kvRed][p.index];
String kvPrioText(KvPriority p) => switch (p) { KvPriority.critical => kdT('حرجة', 'Critical'), KvPriority.high => kdT('عالية', 'High'), KvPriority.normal => kdT('متوسطة', 'Medium'), KvPriority.low => kdT('منخفضة', 'Low') };
String kvStatusText(KvStatus s) => switch (s) {
      KvStatus.fresh => kdT('جديدة', 'New'),
      KvStatus.reviewing => kdT('قيد المراجعة', 'In review'),
      KvStatus.justified => kdT('مبررة', 'Explained'),
      KvStatus.needsAction => kdT('تحتاج إجراء', 'Needs action'),
      KvStatus.unknown => kdT('تعذر التحقق', 'Could not verify'),
      KvStatus.closed => kdT('أُغلقت بعد التحقق', 'Closed after checking'),
    };
String kvPlace(KvService x, KvCase k) => [x.engine.branches[k.branch]?.name, x.zones.where((z) => z.id == k.zone).lastOrNull?.name].where((e) => (e ?? '').isNotEmpty).join(' · ');
String kvSignalText(KvSignal s) => switch (s) {
      KvSignal.command => kdT('أمر من النظام', 'System command'),
      KvSignal.sensor => kdT('حساس', 'Sensor'),
      KvSignal.record => kdT('سجل', 'Record'),
      KvSignal.deviceAnalytics => kdT('تحليل من الجهاز', 'Device analytics'),
      KvSignal.localAnalysis => kdT('تحليل محلي للصورة', 'Local picture analysis'),
      KvSignal.simulated => kdT('حدث مصطنع للمختبر', 'Invented laboratory event'),
    };
List<KvCase> kvOpenCases(KvService x, [String branch = '']) {
  final l = [for (final k in x.engine.casesFor(x.me)) if (k.open && !k.silent && !k.muted && k.parent == null && (branch.isEmpty || k.branch == branch)) k];
  return l..sort((a, b) => a.priority != b.priority ? b.priority.index - a.priority.index : b.opened.compareTo(a.opened));
}

class KvAlerts extends StatelessWidget {
  final KvService x;
  final String branch;
  final void Function(KvCase) onCase;
  const KvAlerts(this.x, {Key? key, this.branch = '', required this.onCase}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), l = kvOpenCases(x, branch);
    final inc = [for (final i in x.engine.incidents) if (i.open && (branch.isEmpty || i.branch == branch) && x.gate.may(x.me, KvPerm.review, branch: i.branch)) i];
    return Container(
      color: c.surface,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(kdT('التنبيهات (${l.length + inc.length})', 'Alerts (${l.length + inc.length})'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: c.accentText)),
        const SizedBox(height: 4),
        Expanded(
            child: l.isEmpty && inc.isEmpty
                ? Center(child: Text(x.engine.settings.values.any((r) => r.on) ? kdT('لا تنبيهات مفتوحة', 'No open alerts') : kdT('لا توجد قاعدة مفعّلة', 'No rule is on'), style: TextStyle(fontSize: 13, color: c.muted)))
                : ListView(children: [
                    for (final i in inc) _Incident(x, i),
                    for (final k in l.take(60))
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(9), border: BorderDirectional(start: BorderSide(color: kvPrio(k.priority), width: 4))),
                        padding: const EdgeInsets.fromLTRB(8, 5, 8, 3),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(kdT(k.ar, k.en), style: TextStyle(fontSize: 13.5, height: 1.45, color: c.ink)),
                          Text('${kvPrioText(k.priority)} · ${kvPlace(x, k)} · ${kvTime(k.at)}', style: TextStyle(fontSize: 11.5, height: 1.5, color: c.muted)),
                          if (k.evidence.isNotEmpty) Text(kdT('المصدر: ${kvSignalText(k.evidence.last.signal)}', 'Source: ${kvSignalText(k.evidence.last.signal)}'), style: TextStyle(fontSize: 11.5, height: 1.5, color: c.muted)),
                          Row(children: [
                            KvPill(kvStatusText(k.status), kvPrio(k.priority)),
                            const Spacer(),
                            TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6)), onPressed: () => onCase(k), child: Text(kdT('مراجعة الحدث', 'Review'))),
                          ]),
                        ]),
                      ),
                  ])),
      ]),
    );
  }
}

class _Incident extends StatelessWidget {
  final KvService x;
  final KvIncident i;
  const _Incident(this.x, this.i);
  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return InkWell(
      onTap: () => kvDialog(context, i.name, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(i.sure ? kdT('السبب المشترك مؤكد من محوّل الشبكة نفسه.', 'The shared cause is confirmed by the switch itself.') : kdT('سبب مشترك محتمل. افصل أي جهاز له سبب آخر.', 'A likely shared cause. Detach any device that has its own.'), style: TextStyle(fontSize: 13, color: c.muted)),
            for (final m in i.members.entries)
              KvRow(x.channel(m.key)?.name ?? m.key, end: [
                KvPill(switch (m.value) { KvMember.down => kdT('منقطع', 'Down'), KvMember.silent => kdT('لا أخبار منه', 'Silent'), KvMember.back => kdT('عاد', 'Back') }, m.value == KvMember.back ? kvGreen : kvRed),
                if (!i.sure) TextButton(onPressed: () => kvTry(() { kvDetach(x.engine, x.me, i, m.key); set(() {}); }), child: Text(kdT('فصل', 'Detach'))),
              ]),
          ])),
      child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: kvRed.withOpacity(.14), borderRadius: BorderRadius.circular(9)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(kdT('${i.sure ? 'عطل' : 'عطل محتمل'}: ${i.name}', '${i.sure ? 'Fault' : 'Likely fault'}: ${i.name}'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink)),
            Text(kdT('متأثر: ${i.members.length} · عاد: ${i.count(KvMember.back)} · ${kvTime(i.at)}', 'Affected: ${i.members.length} · back: ${i.count(KvMember.back)} · ${kvTime(i.at)}'), style: TextStyle(fontSize: 12, color: c.muted)),
          ])),
    );
  }
}

/// Fact, possible explanation and what is missing stay apart; the picture is asked from the recorder, never copied.
Future<void> kvReview(BuildContext context, KvService x, String id) async {
  final KvCase k;
  try {
    k = x.engine.open(x.me, id);
    if (k.status == KvStatus.fresh) x.engine.decide(x.me, id, KvStatus.reviewing, '');
  } catch (e) {
    return kvSay(e);
  }
  final r = kvRuleOf[k.rule]!, why = TextEditingController();
  final zone = x.zones.where((z) => z.id == k.zone && z.activeAt(k.at.toUtc())).lastOrNull;
  final chId = zone?.channel ?? k.evidence.map((e) => e.device).where((d) => x.channel(d) != null).firstOrNull;
  final src = chId == null ? null : x.sourceOf(chId), ch = chId == null ? null : x.channel(chId);
  var video = false;
  await kvDialog(context, kdT(r.ar, r.en), width: 860, (context, set) {
    final c = KdColors.of(context), task = x.engine.local.tasks.where((t) => t.id == k.task).firstOrNull;
    Widget part(String t, String v, [Color? col]) => v.isEmpty
        ? const SizedBox()
        : Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text.rich(TextSpan(children: [TextSpan(text: '$t: ', style: TextStyle(color: c.muted)), TextSpan(text: v, style: TextStyle(color: col ?? c.ink))]), style: const TextStyle(fontSize: 13.5, height: 1.55)));
    void go(KvStatus to) => kvTry(() {
          x.engine.decide(x.me, k.id, to, why.text.trim());
          x.touch();
          why.clear();
          set(() {});
        }, kdT('حُفظ القرار', 'Saved'));
    final info = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [KvPill(kvStatusText(k.status), kvPrio(k.priority)), const SizedBox(width: 6), Flexible(child: Text('${kvPlace(x, k)} · ${kvDay(k.at)} ${kvTime(k.at)}', style: TextStyle(fontSize: 12.5, color: c.muted)))]),
      const SizedBox(height: 6),
      part(kdT('ما رُصد', 'What was seen'), kdT(k.ar, k.en)),
      part(kdT('تفسير محتمل', 'Possible explanation'), r.excuses.isEmpty ? kdT(r.whyAr, r.whyEn) : r.excuses.values.map((e) => kdT(e.$1, e.$2)).join(kdIsAr() ? '، ' : ', ')),
      part(kdT('ناقص', 'Missing'), k.missing, kvAmber),
      if (task != null) part(kdT('المهمة', 'Task'), '${kdT(task.ar, task.en)} · ${task.done ? kdT('أُنجزت، بانتظار تحقق المصدر', 'done, waiting for the source') : kdT('المهلة ${kvTime(task.due, sec: false)}', 'due ${kvTime(task.due, sec: false)}')}'),
      Text(kdT('خط زمني', 'Timeline'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.accentText)),
      for (final e in k.evidence.reversed.take(8)) KvRow('${kvTime(e.at)}  ${kvEventText(e)}', sub: '${kvSignalText(e.signal)}${e.clockGood ? '' : kdT(' · الساعة غير مؤكدة', ' · clock not sure')}'),
      for (final s in k.steps.reversed.take(6)) KvRow('${kvTime(s.at)}  ${kvStatusText(s.status)}', sub: '${s.who == 'system' ? kdT('النظام', 'System') : s.who}${kdT(s.ar, s.en).isEmpty ? '' : ' · ${kdT(s.ar, s.en)}'}'),
    ]);
    final pic = AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ColoredBox(
                color: kvBlack,
                child: src == null || ch == null
                    ? KvWhy(KvRefused('video', 'لا توجد كاميرا مرتبطة بهذا المكان', 'No camera belongs to this place'), dark: true)
                    : ch.recording == null
                        ? KvWhy(KvRefused('video', 'أرشيف هذه القناة غير متاح. لا يُعرض البث الحالي بدلاً منه', 'No archive for this channel. The live picture is not shown instead'), dark: true)
                        : video
                            ? KvTileView(s: x, source: src, channel: ch, from: k.at.toUtc().subtract(const Duration(seconds: 15)), to: k.at.toUtc().add(const Duration(seconds: 30)))
                            : Center(child: TextButton(onPressed: () => set(() => video = true), child: Text(kdT('عرض 15 ثانية قبل و30 ثانية بعد', 'Show 15 s before and 30 s after'))))))) ;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, b) => b.maxWidth < 600 ? Column(children: [pic, const SizedBox(height: 8), info]) : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: info), const SizedBox(width: 12), Expanded(child: pic)])),
      const SizedBox(height: 8),
      KvField(why, kdT('السبب أو الملاحظة', 'Reason or note'), width: double.infinity),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        if (r.task.isNotEmpty && task == null) KdBtn(icon: KdIcons.people, main: true, text: kdT(r.task == 'refill' ? 'تكليف بالتعبئة' : 'تكليف بالمهمة', r.task == 'refill' ? 'Assign refill' : 'Assign the task'), onTap: () => kvTry(() { x.engine.assign(x.me, k.id); x.touch(); set(() {}); }, kdT('أُنشئت المهمة', 'Task made'))),
        if (task != null && !task.done && x.gate.may(x.me, KvPerm.tasks, branch: k.branch)) KdBtn(icon: KdIcons.target, main: true, text: kdT('أُنجزت المهمة', 'Task done'), onTap: () => kvTry(() { x.engine.finish(x.me, task.id, why.text); x.touch(); set(() {}); })),
        KdBtn(icon: KdIcons.shield, text: kdT('مبررة', 'Explained'), onTap: () => go(KvStatus.justified)),
        KdBtn(icon: KdIcons.eyeOff, text: kdT('تعذر التحقق', 'Could not verify'), onTap: () => go(KvStatus.unknown)),
        KdBtn(icon: KdIcons.target, text: kdT('إغلاق بعد التحقق', 'Close, checked'), onTap: () => go(KvStatus.closed)),
      ]),
      const SizedBox(height: 6),
      Text(kdT('هذه الحالة تحتاج مراجعة إنسان، وليست اتهاماً. لا يُنسخ أي تسجيل ولا يُرسل.', 'A person has to look at this; it accuses nobody. No recording is copied or sent.'), style: TextStyle(fontSize: 12, color: c.muted)),
    ]);
  });
}

String kvEventText(KvEvent e) {
  final d = e.data;
  return switch (e.type) {
    'shelf.state' => kdT('امتلاء الرف ${(e.n('filled') * 100).round()}%', 'Shelf ${(e.n('filled') * 100).round()}% full'),
    'stock.available' => kdT('المتاح ${d['quantity']} وحدة', '${d['quantity']} units available'),
    'source.state' => kdT('حالة الجهاز: ${{'good': 'سليم', 'lost': 'منقطع', 'frozen': 'متجمد'}[d['state']] ?? d['state']}', 'Device: ${d['state']}'),
    'view.state' => kdT('زاوية الكاميرا: ${{'good': 'سليمة', 'moved': 'تغيرت', 'covered': 'محجوبة', 'dark': 'مظلمة'}[d['state']] ?? d['state']}', 'Camera view: ${d['state']}'),
    'aisle.state' => d['blocked'] == true ? kdT('الممر محجوب', 'Aisle blocked') : kdT('الممر سالك', 'Aisle free'),
    'drawer.command' => kdT('طلب فتح الدرج', 'Drawer asked to open'),
    'drawer.opened' => kdT('الدرج فُتح', 'Drawer opened'),
    'drawer.closed' => kdT('الدرج أُغلق', 'Drawer closed'),
    'cash.sale' => kdT('بيع نقدي', 'Cash sale'),
    'cash.custody' => kdT('حركة عهدة', 'Custody movement'),
    'sale.done' => kdT('فاتورة مكتملة', 'Sale completed'),
    'cart.total' => kdT('إجمالي السلة ${d['amount']}', 'Cart total ${d['amount']}'),
    'cart.remove' => kdT('حذف سطر ${d['amount']}', 'Line removed ${d['amount']}'),
    'leak.state' => d['wet'] == true ? kdT('تسرب ماء', 'Water leak') : kdT('جاف', 'Dry'),
    'sensor.reading' => '${d['value']} ${d['unit']}',
    _ => e.type,
  };
}

// ---------- recordings ----------
class KvRecords extends StatefulWidget {
  final KvService x;
  final List<(KvSource, KvChannel)> list;
  const KvRecords(this.x, this.list, {Key? key}) : super(key: key);
  @override
  State<KvRecords> createState() => _KvRecordsState();
}

class _KvRecordsState extends State<KvRecords> {
  String? id;
  DateTime? from;
  DateTime day = DateTime.now();
  late final time = TextEditingController(text: kvTime(DateTime.now().subtract(const Duration(minutes: 5))));
  int length = 60;

  void _play([DateTime? t]) {
    if (t == null) {
      final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(time.text.trim());
      if (m == null) return kvSay(kdT('اكتب الوقت هكذا 14:05:00', 'Write the time like 14:05:00'));
      t = DateTime(day.year, day.month, day.day, int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3] ?? '0'));
    }
    if (t.isAfter(DateTime.now())) return kvSay(kdT('الوقت لم يأتِ بعد', 'That time has not come yet'));
    time.text = kvTime(t);
    day = t.toLocal();
    setState(() => from = t!.toUtc());
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context), x = widget.x;
    final e = widget.list.where((e) => e.$2.id == id).firstOrNull ?? widget.list.where((e) => e.$2.recording != null).firstOrNull ?? widget.list.firstOrNull;
    if (e == null) return x.sources.isEmpty ? KvFirst(x) : const KdPanel(child: KvWhy(KvRefused('permission', 'لا توجد كاميرات مسموحة لك هنا', 'No cameras you may see here')));
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
          width: 240,
          child: ListView(padding: const EdgeInsets.all(8), children: [
            for (final (s, ch) in widget.list)
              KvRow(ch.name, on: ch.id == e.$2.id, sub: ch.recording == null ? (ch.caps['archive']?.$2 ?? kdT('لا يوجد أرشيف', 'No archive')) : x.engine.branches[s.branch]?.name ?? '', lead: Icon(Icons.circle, size: 8, color: ch.recording == null ? kvGrey : kvGreen), onTap: () => setState(() { id = ch.id; from = null; })),
          ])),
      Expanded(
          child: Column(children: [
        Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
              KvLabel(kdT('اليوم', 'Day'), KdBtn(icon: KdIcons.history, text: kvDay(day), onTap: () async {
                final d = await showDatePicker(context: context, initialDate: day, firstDate: DateTime.now().subtract(const Duration(days: 90)), lastDate: DateTime.now());
                if (d != null) setState(() => day = d);
              })),
              KvField(time, kdT('الوقت', 'Time'), width: 104, ltr: true, onDone: (_) => _play()),
              KvLabel(kdT('المدة (ثانية)', 'Length (seconds)'), KdChoices(values: const [30, 60, 180, 600], value: length, text: (n) => '$n', label: (n) => '$n', onPick: (n) => setState(() => length = n))),
              KdBtn(icon: '<path d="M7 4.500l12 7.500-12 7.500z"/>', main: true, text: kdT('عرض', 'Play'), onTap: _play),
              for (final m in [1, 5, 30]) TextButton(onPressed: () => _play(DateTime.now().subtract(Duration(minutes: m))), child: Text(kdT('قبل $m د', '$m min ago'))),
              if (from != null) ...[
                TextButton(onPressed: () => _play(from!.subtract(const Duration(seconds: 15))), child: Text(kdT('رجوع 15 ث', 'Back 15 s'))),
                TextButton(onPressed: () => _play(from!.add(Duration(seconds: length))), child: Text(kdT('المقطع التالي', 'Next part'))),
              ],
            ])),
        Expanded(
            child: ColoredBox(
                color: kvBlack,
                child: e.$2.recording == null
                    ? KvWhy(KvRefused('none', e.$2.caps['archive']?.$2 ?? 'أرشيف هذه القناة غير متاح', 'No archive for this channel'), dark: true)
                    : from == null
                        ? Center(child: Text(kdT('اختر الوقت ثم اضغط «عرض»', 'Choose the time, then Play'), style: const TextStyle(color: kvPaper)))
                        : KvTileView(key: ValueKey('$id$from$length'), s: x, source: e.$1, channel: e.$2, from: from, to: from!.add(Duration(seconds: length))))),
        Padding(padding: const EdgeInsets.all(5), child: Text(kdT('يُقرأ التسجيل من المسجل نفسه. لا يُنسخ ولا يُحفظ هنا.', 'The recording is read from the recorder itself. Nothing is copied or kept here.'), style: TextStyle(fontSize: 12, color: c.muted))),
      ])),
    ]);
  }
}

// ---------- overview ----------
void kvFirstLayouts(KvService x) {
  for (final (id, ar) in [('tills', 'الكاشيرات'), ('night', 'الليل'), ('branches', 'الفروع'), ('stores', 'المستودعات'), ('food', 'المطاعم')]) {
    x.layouts.add(KvLayout(id, ar, []));
  }
}

/// Example boards of the laboratory; a board that somebody filled is left alone.
void kvLabBoards(KvService x) {
  KvTile cam(String id) => KvTile(KvTileKind.camera, id, x.sourceOf(id)!.branch);
  if (x.layouts.isEmpty) kvFirstLayouts(x);
  final make = {
    'tills': [cam('lab-nvr/ch1'), cam('lab-nvr/ch2'), const KvTile(KvTileKind.sales, 'lab-1', 'lab-1'), const KvTile(KvTileKind.alerts, 'lab-1', 'lab-1')],
    'stores': [cam('lab-nvr/ch3'), cam('lab-nvr/ch4'), const KvTile(KvTileKind.stock, 'lab-1', 'lab-1'), const KvTile(KvTileKind.health, 'lab-1', 'lab-1')],
  };
  for (final l in x.layouts) {
    if (l.tiles.isEmpty) l.tiles.addAll([for (final t in make[l.id] ?? const <KvTile>[]) if (t.kind != KvTileKind.camera || x.channel(t.ref) != null) t]);
  }
  x.touch();
}

const _layoutEn = {'tills': 'Tills', 'night': 'Night', 'branches': 'Branches', 'stores': 'Warehouses', 'food': 'Restaurants'};
String kvLayoutName(KvLayout l) => kdIsAr() ? l.name : (_layoutEn[l.id] ?? l.name);

class KvOverview extends StatefulWidget {
  final KvService x;
  final void Function(KvCase) onCase;
  const KvOverview(this.x, {Key? key, required this.onCase}) : super(key: key);
  @override
  State<KvOverview> createState() => _KvOverviewState();
}

class _KvOverviewState extends State<KvOverview> {
  String? id;
  bool running = false; // a saved board never starts by itself
  final _screens = <KdWallTile>{};

  @override
  void dispose() {
    for (final t in _screens) {
      if (!KdWall.one.running) t.close();
    }
    super.dispose();
  }

  bool _mayScreen(String peer) => KdWall.one.tiles.any((t) => t.id == peer);

  @override
  Widget build(BuildContext context) {
    final x = widget.x, c = KdColors.of(context);
    if (!x.gate.may(x.me, KvPerm.owner)) return const KdPanel(child: KvWhy(KvRefused('permission', 'لوحة المالك غير متاحة لدورك', 'The owner board is not part of your role')));
    final needs = kvNeeds(x.engine, x.me), l = x.layouts.where((l) => l.id == id).firstOrNull ?? x.layouts.firstOrNull;
    return ListView(padding: const EdgeInsets.all(8), children: [
      if (needs.isEmpty) Text(kdT('لا توجد فروع بعد. أضف كاميرا أو شغّل المختبر.', 'No branches yet. Add a camera, or start the laboratory.'), style: TextStyle(color: c.muted)),
      if (needs.isNotEmpty) ...[
        Text(kdT('الفروع التي تحتاج تدخّلاً أولاً', 'Branches that need you first'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: c.accentText)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final n in needs)
            SizedBox(
                width: 236,
                child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      final k = kvOpenCases(x, n.branch.id).firstOrNull;
                      k == null ? kvSay(kdT('لا حالات مفتوحة في هذا الفرع', 'No open cases in this branch')) : widget.onCase(k);
                    },
                    child: KvCard(
                        title: n.branch.name,
                        end: [if (n.branch.lab) KvPill(kdT('مختبر', 'Lab'), kdCardGold)],
                        child: Text(
                            n.offline
                                ? kdT('لا تصل بيانات من الفرع، فلا يمكن الحكم على حاله', 'No data from the branch, so nothing can be said about it')
                                : n.open == 0
                                    ? kdT('لا حالات مفتوحة${n.partial ? ' · البيانات ناقصة' : ''}', 'No open cases${n.partial ? ' · data incomplete' : ''}')
                                    : kdT('${n.open} مفتوحة · ${n.urgent} عاجلة · ${n.late} مهام متأخرة · الأقدم ${kvAgo(n.oldest)}', '${n.open} open · ${n.urgent} urgent · ${n.late} late tasks · oldest ${kvAgo(n.oldest)}'),
                            style: TextStyle(fontSize: 13, height: 1.5, color: n.offline ? kvAmber : (n.urgent > 0 ? kvRed : c.ink)))))),
        ]),
        const SizedBox(height: 10),
      ],
      if (l != null) ...[
        Row(children: [
          Expanded(
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final y in x.layouts)
                      Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(label: Text(kvLayoutName(y)), selected: y == l, onSelected: (_) => setState(() { id = y.id; running = false; }))),
                    KdIconButton(icon: '<path d="M12 4.500v15M4.500 12h15"/>', label: kdT('تخطيط جديد', 'New layout'), color: c.accentText, size: 15, onTap: () => _name(null)),
                    KdIconButton(icon: KdIcons.paste, label: kdT('تسمية أو حذف', 'Rename or delete'), color: c.accentText, size: 15, onTap: () => _name(l)),
                  ]))),
          KdBtn(icon: '<path d="M12 4.500v15M4.500 12h15"/>', text: kdT('إضافة مربع', 'Add tile'), onTap: () => _add(l)),
          const SizedBox(width: 6),
          KdBtn(icon: running ? '<path d="M8 5v14M16 5v14"/>' : '<path d="M7 4.500l12 7.500-12 7.500z"/>', main: !running, text: running ? kdT('إيقاف', 'Stop') : kdT('تشغيل اللوحة', 'Start the board'), onTap: () => setState(() => running = !running)),
        ]),
        const SizedBox(height: 8),
        if (l.tiles.isEmpty) KvCard(child: Text(kdT('اللوحة فارغة. أضف كاميرا أو شاشة كاشير أو بطاقة مبيعات أو مخزون أو تنبيهات.', 'Empty. Add a camera, a till screen, or a card for sales, stock or alerts.'), style: TextStyle(color: c.muted))),
        LayoutBuilder(builder: (context, b) {
          final cols = math.max(1, (b.maxWidth / 340).floor()), w = (b.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(spacing: 8, runSpacing: 8, children: [for (final t in [...l.tiles]) SizedBox(width: w - .1, height: 210, child: _tile(l, t))]);
        }),
      ],
    ]);
  }

  Widget _tile(KvLayout l, KvTile t) {
    final x = widget.x, c = KdColors.of(context);
    final off = KdIconButton(icon: '<path d="M5 5l14 14M19 5L5 19"/>', label: kdT('إزالة المربع', 'Remove tile'), color: c.muted, size: 11, box: 24, onTap: () { l.tiles.remove(t); x.touch(); });
    // each tile asks for itself; what is refused shows neither a name nor a number
    if (!kvTileOpen(x.engine, x.me, t, _mayScreen)) return KvCard(fill: true, end: [off], title: kdT('غير متاح', 'Not available'), child: const KvWhy(KvRefused('tile', 'ليس ضمن صلاحيتك', 'Not in your permissions')));
    final ev = x.engine.events(t.branch), now = DateTime.now(), b = x.engine.branches[t.branch], lab = [if (b?.lab == true) KvPill(kdT('مختبر', 'Lab'), kdCardGold), off];
    Widget big(String v, String s) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text(v, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: c.ink)), Text(s, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.6, color: c.muted))]);
    switch (t.kind) {
      case KvTileKind.camera:
        final s = x.sourceOf(t.ref), ch = x.channel(t.ref);
        return KvCard(fill: true, title: ch?.name ?? kdT('كاميرا أُزيلت', 'Camera removed'), end: lab, child: s == null || ch == null ? const SizedBox() : running ? ClipRRect(borderRadius: BorderRadius.circular(8), child: KvTileView(s: x, source: s, channel: ch)) : Center(child: Text(kdT('متوقفة حتى تشغّل اللوحة', 'Off until you start the board'), style: TextStyle(color: c.muted))));
      case KvTileKind.screen:
        final w = KdWall.one.tiles.firstWhere((w) => w.id == t.ref);
        return KvCard(
            fill: true,
            title: kdWallName(w.id),
            end: [off],
            child: AnimatedBuilder(
                animation: w,
                builder: (context, _) => w.ffi != null
                    ? ClipRRect(borderRadius: BorderRadius.circular(8), child: ColoredBox(color: kvBlack, child: Stack(fit: StackFit.expand, children: [KdWallPicture(ffi: w.ffi!), PositionedDirectional(top: 5, start: 5, child: KvPill(kdT('شاشة · مشاهدة فقط', 'Screen · view only'), w.light.color, dark: true))])))
                    : Center(child: TextButton(onPressed: () { _screens.add(w); w.open(); }, child: Text(kdT('مشاهدة هنا، دون تحكم', 'Watch here, no control'))))));
      case KvTileKind.sales:
        final d = DateTime(now.year, now.month, now.day), v = kvSalesOf(ev, d, now), k = kvBasket(v);
        return KvCard(fill: true, title: kdT('مبيعات اليوم · ${b?.name}', 'Sales today · ${b?.name}'), end: lab, child: v.invoices == 0 ? big('—', kdT('لا فواتير وصلت من موصل البيع اليوم', 'No invoices from the sales connector today')) : big(kvMoney(v.minor), kdT('ريال · ${v.invoices} فاتورة · متوسط السلة ${k.value?.toStringAsFixed(2)}', 'SAR · ${v.invoices} invoices · basket ${k.value?.toStringAsFixed(2)}')));
      case KvTileKind.stock:
        final m = <String, KvEvent>{for (final e in ev) if (e.type == 'stock.available') e.s('sku'): e};
        return KvCard(fill: true, title: kdT('المخزون المتاح · ${b?.name}', 'Available stock · ${b?.name}'), end: lab, child: m.isEmpty ? big('—', kdT('لا موصل مخزون لهذا الفرع', 'No stock connector for this branch')) : ListView(children: [for (final e in m.values) KvRow(e.s('sku'), sub: kdT('آخر مزامنة ${kvAgo(now.difference(e.at.toLocal()))}', 'Synced ${kvAgo(now.difference(e.at.toLocal()))}'), end: [Text('${e.n('quantity')}', style: const TextStyle(fontWeight: FontWeight.w700))])]));
      case KvTileKind.alerts:
        final k = kvOpenCases(x, t.branch);
        return KvCard(fill: true, title: kdT('التنبيهات · ${b?.name}', 'Alerts · ${b?.name}'), end: lab, child: k.isEmpty ? big('0', kdT('لا تنبيهات مفتوحة', 'No open alerts')) : ListView(children: [for (final e in k.take(8)) KvRow(kdT(e.ar, e.en), sub: kvTime(e.at), lead: Icon(Icons.circle, size: 8, color: kvPrio(e.priority)), onTap: () => widget.onCase(e))]));
      case KvTileKind.health:
        final all = [for (final s in x.sources) if (s.branch == t.branch) ...s.channels], bad = {for (final e in ev) if (e.type == 'source.state' && e.zone.isEmpty) e.device: e.s('state')}..removeWhere((k, v) => v == 'good');
        return KvCard(fill: true, title: kdT('صحة الأجهزة · ${b?.name}', 'Health · ${b?.name}'), end: lab, child: big('${all.length - all.where((c) => bad.containsKey(c.id)).length} / ${all.length}', kdT('كاميرا دون عطل مسجل', 'cameras without a recorded fault')));
    }
  }

  void _add(KvLayout l) {
    final x = widget.x, b = x.myBranches;
    kvDialog(context, kdT('إضافة مربع إلى «${kvLayoutName(l)}»', 'Add a tile to "${kvLayoutName(l)}"'), (context, set) {
      void put(KvTile t) {
        l.tiles.add(t);
        x.touch();
        Navigator.pop(context);
      }

      Widget group(String t, List<Widget> w) => w.isEmpty ? const SizedBox() : Padding(padding: const EdgeInsets.only(bottom: 8), child: KvLabel(t, Wrap(spacing: 6, runSpacing: 6, children: w)));
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        group(kdT('كاميرات', 'Cameras'), [for (final (s, c) in x.seen()) ActionChip(label: Text(c.name), onPressed: () => put(KvTile(KvTileKind.camera, c.id, s.branch)))]),
        group(kdT('شاشات من غرفة المتابعة (مشاهدة فقط)', 'Screens of the monitoring room (view only)'), [for (final t in KdWall.one.tiles) ActionChip(label: Text(kdWallName(t.id)), onPressed: () => put(KvTile(KvTileKind.screen, t.id, '')))]),
        for (final e in b.entries)
          group(e.value, [
            for (final (k, t) in [(KvTileKind.sales, kdT('مبيعات ومتوسط سلة', 'Sales and basket')), (KvTileKind.stock, kdT('مخزون', 'Stock')), (KvTileKind.alerts, kdT('تنبيهات', 'Alerts')), (KvTileKind.health, kdT('صحة الأجهزة', 'Health'))])
              ActionChip(label: Text(t), onPressed: () => put(KvTile(k, e.key, e.key))),
          ]),
      ]);
    });
  }

  void _name(KvLayout? l) {
    final x = widget.x, t = TextEditingController(text: l == null ? '' : kvLayoutName(l));
    kvDialog(context, l == null ? kdT('تخطيط جديد', 'New layout') : kdT('تعديل التخطيط', 'Edit layout'), width: 380, (context, set) => KvField(t, kdT('الاسم', 'Name'), width: double.infinity), actions: (context, set) => [
          if (l != null) TextButton(onPressed: () { x.layouts.remove(l); x.touch(); Navigator.pop(context); setState(() => id = null); }, child: Text(kdT('حذف التخطيط', 'Delete'))),
          KdBtn(icon: KdIcons.target, main: true, text: kdT('حفظ', 'Save'), onTap: () {
            if (t.text.trim().isEmpty) return;
            if (l == null) {
              final n = KvLayout(kvId('l'), t.text.trim(), []);
              x.layouts.add(n);
              id = n.id;
            } else {
              l.name = t.text.trim();
            }
            x.touch();
            Navigator.pop(context);
            setState(() {});
          }),
        ]);
  }
}
