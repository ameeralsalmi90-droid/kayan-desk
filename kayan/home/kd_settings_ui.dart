// KAYAN DESK settings: layout only. Every option keeps its own handler, lock and saved value;
// here they are only placed: cards on one line of alignment, small options side by side.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart' show KdBtn;
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Margins that follow the reading direction (the original ones were fixed to left/right).
extension KdMargins on Widget {
  Widget kdStart(double v) => Padding(padding: EdgeInsetsDirectional.only(start: v), child: this);
  Widget kdEnd(double v) => Padding(padding: EdgeInsetsDirectional.only(end: v), child: this);
}

/// A small option (tick or choice) that may share its row with others.
class KdCell extends StatelessWidget {
  final Widget child;
  final String? opt;
  final bool short; // a choice with a short name: more of them fit in a row
  const KdCell(this.child, {Key? key, this.opt, this.short = false}) : super(key: key);
  @override
  Widget build(BuildContext context) => child;
}

/// A single control shown on the card's title line.
class KdInline extends StatelessWidget {
  final Widget child;
  final double? width;
  const KdInline(this.child, {Key? key, this.width}) : super(key: key);
  @override
  Widget build(BuildContext context) => width == null ? child : SizedBox(width: width, child: child);
}

KdCell? kdCellOf(Widget? w) {
  if (w is KdCell) return w;
  if (w is Tooltip) return kdCellOf(w.child);
  if (w is KeyedSubtree) return kdCellOf(w.child);
  if (w is Padding) return kdCellOf(w.child);
  if (w is Container) return kdCellOf(w.child);
  return null;
}

/// Small options in equal columns (three, up to five in a maximized window); everything else keeps a full row, in the original order.
class KdFlow extends StatelessWidget {
  final List<Widget> children;
  const KdFlow({Key? key, required this.children}) : super(key: key);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 12.0;
        final rows = <Widget>[];
        var run = <Widget>[];
        void flush() {
          if (run.isEmpty) return;
          final short = run.every((c) => kdCellOf(c)!.short);
          final cols = short
              ? (box.maxWidth / 150).floor().clamp(1, run.length.clamp(3, 6))
              : math.max((box.maxWidth / 245).floor().clamp(1, 3), (box.maxWidth / 320).floor().clamp(1, 5));
          final w = math.min(((box.maxWidth - gap * (cols - 1)) / cols).floorToDouble(), 400.0);
          rows.add(Wrap(
              spacing: gap,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [for (final c in run) SizedBox(width: w, child: c)]));
          run = [];
        }

        for (final c in children) {
          if (kdCellOf(c) != null) {
            run.add(c);
          } else {
            if (c is Offstage && c.offstage) {
              rows.add(c); // hidden: the options around it stay in one group
              continue;
            }
            flush();
            final row = Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: c);
            rows.add(_isList(c)
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: row))
                : row);
          }
        }
        flush();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
      });
}

bool _isList(Widget w) => w is ComboBox || (w is Container && w.child is ComboBox) || (w is Padding && w.child is ComboBox);

const double kKdSettingsWidth = 1720;

class KdSettingsCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? suffix;
  const KdSettingsCard({Key? key, required this.title, required this.children, this.suffix}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final inline = children.length == 1 && children.first is KdInline ? children.first : null;
    final head = Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: c.accentText));
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kKdSettingsWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Material(
            color: c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.border)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Theme(
                data: Theme.of(context).copyWith(
                    visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 14, color: c.ink),
                  child: inline != null
                      ? Row(children: [Expanded(child: head), const SizedBox(width: 16), inline])
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [Expanded(child: head), ...?suffix]),
                          const SizedBox(height: 6),
                          KdFlow(children: children),
                        ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The long "Other" list, by subject. An option that is not named here stays in "Other", so none can get lost;
/// a row without an option of its own (a delay field, for example) stays with the option above it.
List<(String, List<Widget>)> kdOptionGroups(List<Widget> items) {
  final groups = <(String, Set<String>)>[
    (
      kdT('الواجهة والنوافذ', 'Interface and windows'),
      {
        kKdClassicUi,
        kOptionEnableConfirmClosingTabs,
        kOptionOpenNewConnInTabs,
        kOptionAllowMultiEdgeToolbarDock,
        kOptionAllowMonitorSwitchMainToolbar,
        kOptionAllowMonitorSwitchMinToolbar,
      }
    ),
    (
      kdT('أثناء الجلسة', 'During a session'),
      {
        kOptionAllowUnicodeInput,
        kOptionAllowSyncClipboardBetweenSessions,
        kOptionKeepAwakeDuringOutgoingSessions,
        kOptionAllowAskForNoteAtEndOfConnection,
      }
    ),
    (
      kdT('الصورة والأداء', 'Picture and performance'),
      {
        kOptionEnableAbr,
        kOptionAllowRemoveWallpaper,
        kOptionAllowAlwaysSoftwareRender,
        kOptionTextureRender,
        kOptionD3DRender,
        kOptionDirectxCapture,
      }
    ),
    (
      kdT('طريقة الاتصال', 'Connection method'),
      {
        kOptionEnablePortForwardMux,
        kOptionEnableTcpPunch,
        kOptionEnableUdpPunch,
        kOptionEnableIpv6Punch,
        kOptionEnableWebrtc,
      }
    ),
    (kdT('التحديثات', 'Updates'), {kOptionEnableCheckUpdate, kOptionAllowAutoUpdate}),
  ];
  final out = List.generate(groups.length + 1, (_) => <Widget>[]);
  var at = groups.length;
  for (final w in items) {
    final cell = kdCellOf(w);
    if (cell != null) {
      final i = groups.indexWhere((g) => g.$2.contains(cell.opt));
      at = i < 0 ? groups.length : i;
    }
    out[at].add(w);
  }
  // the wallpaper option is empty where Windows does not support it: last, so it never leaves a hole
  for (final g in out) {
    final i = g.indexWhere((w) => kdCellOf(w)?.opt == kOptionAllowRemoveWallpaper);
    if (i >= 0) g.add(g.removeAt(i));
  }
  return [
    for (var i = 0; i < groups.length; i++)
      if (out[i].isNotEmpty) (groups[i].$1, out[i]),
    if (out.last.isNotEmpty) (translate('Other'), out.last),
  ];
}

const String kKdOwner = 'شركة كيان الإبداع الحديثة';

/// Settings > About. The open-source notice (AGPL-3.0) opens from its own button.
class KdAbout extends StatelessWidget {
  final String engine, buildDate, fingerprint, id, license, source;
  const KdAbout(
      {Key? key,
      required this.engine,
      required this.buildDate,
      required this.fingerprint,
      required this.id,
      required this.license,
      required this.source})
      : super(key: key);

  void _licence(BuildContext context) => showDialog(
      context: context,
      builder: (context) => AlertDialog(
            title: Text(kdT('الترخيص والمصدر', 'Licence and source code'), style: const TextStyle(fontSize: 17)),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SelectionArea(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(kdT('كيان ديسك برنامج مفتوح المصدر برخصة AGPL-3.0.', 'KAYAN DESK is open source under AGPL-3.0.')),
                const SizedBox(height: 10),
                Text(kdT('هوية كيان وعلامتها © ${DateTime.now().year} $kKdOwner.', 'KAYAN name and identity © ${DateTime.now().year} $kKdOwner.')),
                const SizedBox(height: 10),
                Text(
                    'Based on RustDesk © Purslane Tech Pte. Ltd. — AGPL-3.0'
                    '${license.trim().isEmpty ? '' : '\n$license'}',
                    textDirection: TextDirection.ltr),
              ])),
            ),
            actions: [
              TextButton(onPressed: () => launchUrlString(source), child: Text(kdT('فتح المصدر', 'Open source code'))),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(kdT('إغلاق', 'Close'))),
            ],
          ));

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    Widget row(String name, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(name, style: TextStyle(color: c.muted))),
          Expanded(
              child: SelectionArea(
                  child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(value, textDirection: TextDirection.ltr)))),
        ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(kdT('الإصدار', 'Version'), kdVersion),
      row(kdT('النسخة', 'Edition'), bind.isIncomingOnly() ? kdT('نسخة العميل', 'Customer') : kdT('النسخة الكاملة', 'Full')),
      row(kdT('المعرّف', 'ID'), id),
      row(kdT('تاريخ البناء', 'Build date'), buildDate),
      row(kdT('رقم المحرك', 'Engine'), engine),
      row(kdT('البصمة', 'Fingerprint'), fingerprint),
      const KdUpdateCheck(),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(gradient: kdBtnFill, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('© ${DateTime.now().year} $kKdOwner',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500, height: 1.5)),
            Text(kdT('جميع الحقوق محفوظة · يتضمن مكوّنات مفتوحة المصدر', 'All rights reserved · includes open-source components'),
                style: const TextStyle(color: Color(0xFFE9DCEB), fontSize: 13, height: 1.5)),
          ])),
          TextButton(
              onPressed: () => kdSupportDialog(),
              style: TextButton.styleFrom(foregroundColor: kdCardGold),
              child: Text(kdT('طلب دعم كيان', 'KAYAN support'))),
          TextButton(
              onPressed: () => _licence(context),
              style: TextButton.styleFrom(foregroundColor: kdCardGold),
              child: Text(kdT('الترخيص والمصدر', 'Licence and source code'))),
        ]),
      ),
    ]);
  }
}

/// "Look for a new version": says what it found. Installing stays with the silent update.
class KdUpdateCheck extends StatefulWidget {
  const KdUpdateCheck({Key? key}) : super(key: key);

  @override
  State<KdUpdateCheck> createState() => _KdUpdateCheckState();
}

class _KdUpdateCheckState extends State<KdUpdateCheck> {
  bool _busy = false;
  String _said = '';
  bool _bad = false;

  Future<void> _look() async {
    setState(() {
      _busy = true;
      _said = '';
    });
    final v = await kdLatestVersion();
    kdSetLatest(v);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _bad = v.isEmpty;
      _said = v.isEmpty
          ? kdT('تعذّر الفحص. تأكد من الإنترنت ثم أعد المحاولة.', 'Could not check. Check the internet connection and try again.')
          : kdNewer(v, kdVersion)
              ? kdT('يتوفر الإصدار $v، وسيُثبَّت تلقائياً خلال ساعات.', 'Version $v is out and installs by itself within hours.')
              : kdT('لديك أحدث إصدار.', 'You have the newest version.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ElevatedButton(
            onPressed: _busy ? null : _look,
            child: Text(_busy ? kdT('جارٍ البحث…', 'Checking…') : kdT('البحث عن إصدار جديد', 'Check for a new version'))),
        if (_said.isNotEmpty) Text(_said, style: TextStyle(color: _bad ? Theme.of(context).colorScheme.error : c.ink)),
      ]),
    );
  }
}

/// The cameras are off until somebody wants them; the plans appear only where their service is part of the build.
class KdVisionCard extends StatelessWidget {
  const KdVisionCard({Key? key}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    return KdSettingsCard(title: kdT('الكاميرات والحساب', 'Cameras and account'), children: [
      Obx(() => Row(children: [
            KvSwitch(kdT('إظهار تبويب «كاميرات المراقبة»', 'Show the "Cameras" tab'), kdVisionOn.value, kdVisionSet),
          ])),
      Text(kdT('متوقف افتراضياً. عند إيقافه تتوقف كل صور الكاميرات وتبقى إعداداتها.', 'Off by default. Switching it off stops every camera picture and keeps the settings.'), style: TextStyle(fontSize: 12.5, color: KdColors.of(context).muted)),
      if (kdPlansReady())
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              KdBtn(icon: KdIcons.star, main: true, text: kdT('الباقات والاشتراكات', 'Plans and subscriptions'), onTap: () => kdPlansOpen(context)),
              KdBtn(icon: KdIcons.people, text: kdT('المستخدمون والصلاحيات', 'Users and rights'), onTap: () => kdPlansOpen(context, KdPlansTab.users)),
            ])),
    ]);
  }
}
