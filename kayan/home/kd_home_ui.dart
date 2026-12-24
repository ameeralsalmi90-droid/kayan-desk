// KAYAN DESK home screen (technician edition): the look and the small helpers.
// Everything that talks to the engine goes through the program's own models and handlers.
// Sizes: the approved design is 1586 x 992 px at 150 %, so every length here is px / 1.5.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

// ---------- the switch back to the previous design ----------
const String kKdClassicUi = 'allow-kd-classic-ui';
bool? _kdClassic;

/// The new home is for the technician edition; the small customer window keeps its own layout.
bool kdNewUi() {
  _kdClassic ??= bind.mainGetLocalOption(key: kKdClassicUi) == 'Y';
  return isDesktop && !_kdClassic! && !bind.isIncomingOnly();
}

void kdSetClassic(bool v) {
  _kdClassic = v;
  Get.forceAppUpdate();
}

@visibleForTesting
void kdResetUiCache() => _kdClassic = null;

String kdT(String ar, String en) => kdIsAr() ? ar : en;

// ---------- colours ----------
class KdColors {
  final Color bg, surface, ink, muted, purple, accentText, select, header, border, fieldBorder, gold, online, offline, bar;
  const KdColors(
      {required this.bg,
      required this.surface,
      required this.ink,
      required this.muted,
      required this.purple,
      required this.accentText,
      required this.select,
      required this.header,
      required this.border,
      required this.fieldBorder,
      required this.gold,
      required this.online,
      required this.offline,
      required this.bar});

  // light: KAYAN ERP kayan-auth.css (--ka-*). dark: the plum of the KAYAN logo (#47234F to #170B2D).
  static const light = KdColors(
    bg: Color(0xFFF5EDF2),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF2F1B35),
    muted: Color(0xFF6B5870),
    purple: Color(0xFF552966),
    accentText: Color(0xFF552966),
    select: Color(0xFFEFE3EC),
    header: Color(0xFFF8F1F6),
    border: Color(0xFFE6D6E1),
    fieldBorder: Color(0xFFCDB9C8),
    gold: Color(0xFFA8772E),
    online: Color(0xFF155E37),
    offline: Color(0xFF6B5870),
    bar: Color(0xFFFFFFFF),
  );
  static const dark = KdColors(
    bg: Color(0xFF160B28),
    surface: Color(0xFF20112F),
    ink: Color(0xFFEFE9F2),
    muted: Color(0xFFA99FB1),
    purple: Color(0xFFA965CC),
    accentText: Color(0xFFD2A8EA),
    select: Color(0xFF371C48),
    header: Color(0xFF281639),
    border: Color(0xFF3B264C),
    fieldBorder: Color(0xFF674C7A),
    gold: Color(0xFFE2B857),
    online: Color(0xFF6FD39A),
    offline: Color(0xFFA99FB1),
    bar: Color(0xFF20112F),
  );
  static KdColors of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;
}

const Color kdCardGold = Color(0xFFE2B857);
const LinearGradient kdBrandLine = LinearGradient(colors: [Color(0xFFC99C3D), Color(0xFFEFD99E), Color(0xFFC99C3D)]);

/// --ka-btn: every main button and the open tab of the KAYAN systems
const LinearGradient kdBtnFill = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6B3580), Color(0xFF3A183F), Color(0xFF2B103B)],
    stops: [0, 0.6, 1]);
const double kdRadius = 16;

/// Main button look: plum fill, gold line at the bottom.
BoxDecoration kdBtnBox(double radius) => BoxDecoration(
    gradient: kdBtnFill,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: const [BoxShadow(color: Color(0x332B103B), blurRadius: 14, offset: Offset(0, 6))]);

// ---------- window size: 30 % wider and 20 % taller than the old 800 x 600 ----------
const Size kdWindow = Size(1040, 720);
const String kKdWindowSize = 'kd-window-size';

/// The enlarged window in screen pixels: same centre, never smaller than now, always inside the work area.
Rect? kdGrown(Rect win, Rect area, double scale) {
  final w = math.min(math.max(win.width, kdWindow.width * scale), area.width);
  final h = math.min(math.max(win.height, kdWindow.height * scale), area.height);
  if (w <= win.width && h <= win.height) return null;
  final x = (win.center.dx - w / 2).clamp(area.left, area.right - w).toDouble();
  final y = (win.center.dy - h / 2).clamp(area.top, area.bottom - h).toDouble();
  return Rect.fromLTWH(x, y, w, h);
}

/// Opens maximized the first time on a computer (restoring down gives [kdWindow] or larger);
/// after that the window opens the way the user last left it. The customer edition keeps its small window.
Future<void> kdGrowWindowOnce() async {
  if (!isWindows || !kdNewUi() || bind.isIncomingOnly()) return;
  const tag = 'maximized';
  try {
    if (bind.getLocalFlutterOption(k: kKdWindowSize) == tag) return;
    if (await windowManager.isMaximized()) {
      await bind.setLocalFlutterOption(k: kKdWindowSize, v: tag);
      return;
    }
    final screen = await window_size.getCurrentScreen();
    if (screen == null) return;
    final pos = await windowManager.getPosition(ignoreDevicePixelRatio: true);
    final size = await windowManager.getSize(ignoreDevicePixelRatio: true);
    final to = kdGrown(pos & size, screen.visibleFrame, screen.scaleFactor);
    if (to != null) {
      await windowManager.setPosition(to.topLeft, ignoreDevicePixelRatio: true);
      await windowManager.setSize(to.size, ignoreDevicePixelRatio: true);
    }
    final back = to ?? (pos & size); // the size after "restore down"
    await bind.setLocalFlutterOption(
        k: windowFramePrefix + WindowType.Main.name,
        v: LastWindowPosition(back.width, back.height, back.left, back.top, true, false).toString());
    await windowManager.maximize();
    await bind.setLocalFlutterOption(k: kKdWindowSize, v: tag);
  } catch (e) {
    debugPrint('window size not changed: $e');
  }
}

// ---------- line icons (drawn here, one stroke weight, no icon download) ----------
class KdIcons {
  static const link =
      '<path d="M9.5 14.5l5-5"/><path d="M11 7l2.6-2.6a4.2 4.2 0 0 1 6 6L17 13"/><path d="M13 17l-2.6 2.6a4.2 4.2 0 0 1-6-6L7 11"/>';
  static const monitor = '<rect x="2.5" y="3.5" width="19" height="13" rx="1.6"/><path d="M12 16.5v4M8 20.5h8"/>';
  static const grid =
      '<rect x="3" y="3" width="7" height="7" rx="1.6"/><rect x="14" y="3" width="7" height="7" rx="1.6"/><rect x="3" y="14" width="7" height="7" rx="1.6"/><rect x="14" y="14" width="7" height="7" rx="1.6"/>';
  static const gear =
      '<circle cx="12" cy="12" r="3.2"/><path d="M10.3 2.8h3.4l.6 2.6 1.9.8 2.3-1.4 2.4 2.4-1.4 2.3.8 1.9 2.6.6v0 3.4l-2.6.6-.8 1.9 1.4 2.3-2.4 2.4-2.3-1.4-1.9.8-.6 2.6h-3.4l-.6-2.6-1.9-.8-2.3 1.4-2.4-2.4 1.4-2.3-.8-1.9-2.6-.6v-3.4l2.6-.6.8-1.9L3.1 7.2l2.4-2.4 2.3 1.4 1.9-.8z" transform="translate(12 12) scale(.9) translate(-12 -13.1)"/>';
  static const globe =
      '<circle cx="12" cy="12" r="9.2"/><ellipse cx="12" cy="12" rx="4.2" ry="9.2"/><path d="M12 2.8v18.4M2.8 12h18.4M4.2 7.4h15.6M4.2 16.6h15.6"/>';
  static const laptop =
      '<path d="M4.6 16.2V5.6c0-.8.6-1.4 1.4-1.4h12c.8 0 1.4.6 1.4 1.4v10.6"/><path d="M1 17h22v1.2c0 .9-.7 1.6-1.6 1.6H2.6c-.9 0-1.6-.7-1.6-1.6z"/>';
  static const copy =
      '<rect x="3" y="7.4" width="12.6" height="14" rx="1.8"/><path d="M8.2 7.2V4.4c0-1 .8-1.8 1.8-1.8h9.2c1 0 1.8.8 1.8 1.8v10.6c0 1-.8 1.8-1.8 1.8h-3.4"/>';
  static const eye =
      '<path d="M1.6 12S5.4 5.2 12 5.2 22.4 12 22.4 12 18.6 18.8 12 18.8 1.6 12 1.6 12z"/><circle cx="12" cy="12" r="3.4"/>';
  static const eyeOff =
      '<path d="M4.2 8.2C2.5 10 1.6 12 1.6 12S5.4 18.8 12 18.8c1.7 0 3.200-.4 4.500-1M9 5.700c1-.3 2-.5 3-.5 6.600 0 10.400 6.800 10.400 6.800s-1 1.900-2.900 3.700"/><path d="M3.500 3.500l17 17"/>';
  static const down = '<path d="M12 3.500v11.500M7 10.500l5 5 5-5"/><path d="M4.500 20h15"/>';
  static const refresh = '<path d="M20.6 9.200A9 9 0 0 0 4.400 7.600M3.400 14.800a9 9 0 0 0 16.200 1.600"/><path d="M20.900 3.800v5.500h-5.500M3.100 20.200v-5.500h5.500"/>';
  static const headset =
      '<path d="M4 14v-2.200a8 8 0 0 1 16 0V14"/><path d="M4 12.600h1.600c.8 0 1.400.6 1.400 1.400v3.400c0 .8-.6 1.400-1.400 1.400C3.600 18.800 2 17.400 2 15.700s.9-3.100 2-3.100zM20 12.600h-1.600c-.8 0-1.400.6-1.400 1.400v3.400c0 .8.600 1.400 1.400 1.400 2 0 3.600-1.400 3.600-3.100s-.9-3.100-2-3.100z"/><path d="M19.600 18.700c-.8 2-2.600 2.900-5 2.900"/><circle cx="13" cy="21.500" r="1.100"/>';
  static const cursor = '<path d="M5.500 2.800l13.800 11.200-6.500.9-3.600 5.800z"/><path d="M12.900 15l2.900 6"/>';
  static const folder =
      '<path d="M2 18.600V5.800C2 4.800 2.800 4 3.800 4h4.800l2.200 2.600h9.400c1 0 1.800.8 1.800 1.800v10.200c0 1-.8 1.800-1.800 1.800H3.800c-1 0-1.800-.8-1.800-1.800z"/>';
  static const paste =
      '<path d="M8.200 4H6c-1 0-1.800.8-1.800 1.800v14c0 1 .8 1.800 1.800 1.800h12c1 0 1.800-.8 1.800-1.800v-14c0-1-.8-1.800-1.800-1.800h-2.200"/><rect x="8.200" y="2.200" width="7.600" height="4.200" rx="1.200"/>';
  static const arrow = '<path d="M21 12H3.400M10 5.200L3.200 12l6.800 6.800"/>';
  static const history =
      '<path d="M3.200 9.400a9.200 9.200 0 1 1-.4 3.400"/><path d="M2.400 4.600l.7 5 5-.8"/><path d="M12 7v5.400l3.600 2"/>';
  static const star =
      '<path d="M12 2.400l2.900 6.300 6.900.8-5.100 4.700 1.400 6.800L12 17.600 5.900 21l1.400-6.800-5.100-4.700 6.900-.8z"/>';
  static const book =
      '<rect x="4.400" y="2.600" width="16.600" height="18.800" rx="1.600"/><path d="M2.600 7h3.600M2.600 12h3.600M2.600 17h3.600"/><circle cx="13" cy="9.600" r="2.300"/><path d="M8.900 16.400c.4-2.200 2-3.400 4.100-3.400s3.700 1.200 4.100 3.400z"/>';
  static const radar =
      '<circle cx="12" cy="12" r="9.2"/><path d="M15.800 8.200l-2.300 5.300-5.300 2.300 2.300-5.300z"/>';
  static const people =
      '<circle cx="9" cy="8.200" r="3.600"/><path d="M2.400 19.800c.4-3.700 3-5.800 6.600-5.800s6.200 2.100 6.600 5.800z"/><path d="M15.400 4.900a3.500 3.500 0 0 1 0 6.600M17.600 14.400c2.300.7 3.700 2.500 4 5.400"/>';
  static const search = '<circle cx="10.400" cy="10.400" r="7.200"/><path d="M15.800 15.800l5.600 5.600"/>';
  static const list = '<path d="M2 5h20M2 12h20M2 19h20"/>';
  static const shield =
      '<path d="M12 2l8.600 3v6.600c0 5-3.500 8.600-8.600 10.400-5.100-1.800-8.600-5.400-8.600-10.400V5z"/><path d="M8.200 11.800l2.800 2.800 5-5.200"/>';
  static const target = '<circle cx="12" cy="12" r="9.2"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1"/>';
  static const bolt = '<path d="M13.200 2.400L4.600 13.600h6.200l-1 8 8.800-11.400h-6.400z"/>';
  static const click =
      '<path d="M9.400 9.400l11 4.200-4.800 2-2 4.800z"/><path d="M8 2.600v2.800M2.600 8h2.800M4.200 4.200l2 2M12 4.200l-1.800 2M4.200 12l2-1.800"/>';
  static const pencil = '<path d="M4 20l1-4.500L16.200 4.300a1.800 1.800 0 0 1 2.600 0l.9.9a1.800 1.800 0 0 1 0 2.600L8.500 19z"/><path d="M14 6.500l3.500 3.500"/>';
  static const more = '<rect x="3" y="3" width="7" height="7" rx="1.6"/><rect x="14" y="3" width="7" height="7" rx="1.6"/><rect x="3" y="14" width="7" height="7" rx="1.6"/><path d="M17.500 14v7M14 17.500h7"/>';
  static const chevron = '<path d="M5 9l7 7 7-7"/>';
  static const twoScreens =
      '<path d="M18 16H3c-.8 0-1.400-.6-1.400-1.400V4.300c0-.8.6-1.400 1.400-1.400h16.300c.8 0 1.400.6 1.400 1.400v4.500"/><path d="M11 16v4.500M6.900 20.600h8.200"/><rect x="22.100" y="9.700" width="13.600" height="9.600" rx="1.200"/><path d="M29 19.300v2.400M25.300 21.700h7.100"/><path d="M15.300 13l3.100 3-3.100 3"/>';
}

class KdIcon extends StatelessWidget {
  final String paths;
  final double size;
  final Color color;
  final double stroke;
  final bool fill;
  final double boxW;
  const KdIcon(this.paths, {Key? key, required this.size, required this.color, this.stroke = 1.6, this.fill = false, this.boxW = 24})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final hex = '#${(color.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    return ExcludeSemantics(
      child: Opacity(
        opacity: color.opacity,
        child: SvgPicture.string(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $boxW 24"><g fill="${fill ? hex : 'none'}" stroke="$hex" '
          'stroke-width="$stroke" stroke-linecap="round" stroke-linejoin="round">$paths</g></svg>',
          width: size * boxW / 24,
          height: size,
        ),
      ),
    );
  }
}

/// An icon that can be pressed: tooltip, screen-reader name, keyboard focus and hover.
class KdIconButton extends StatelessWidget {
  final String icon, label;
  final VoidCallback? onTap;
  final double size, box;
  final double? boxH;
  final Color color;
  final Color? background, hover;
  final bool fill;
  final bool? toggled;
  final double stroke;
  const KdIconButton(
      {Key? key,
      required this.icon,
      required this.label,
      required this.onTap,
      required this.color,
      this.size = 20,
      this.box = 32,
      this.boxH,
      this.background,
      this.hover,
      this.fill = false,
      this.toggled,
      this.stroke = 1.6})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: label,
        toggled: toggled,
        child: Material(
          color: background ?? Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            hoverColor: hover,
            focusColor: color.withOpacity(0.22),
            onTap: onTap,
            child: SizedBox(
                width: box,
                height: boxH ?? box,
                child: Center(child: KdIcon(icon, size: size, color: color, fill: fill, stroke: stroke))),
          ),
        ),
      ),
    );
  }
}

/// A menu that opens at this point, growing into the window. "right" and "bottom" are distances from the far edges,
/// so in Arabic a menu given only the left distance would open on the other side of the window.
RelativeRect kdMenuAt(BuildContext context, Offset p) {
  final s = MediaQuery.sizeOf(context);
  return RelativeRect.fromLTRB(p.dx, p.dy, s.width - p.dx, s.height - p.dy);
}

// ---------- top bar ----------
/// 0 = connect, 1 = my devices, 2 = monitoring room, 3 = cameras (only when switched on in the settings)
final RxInt kdTop = 0.obs;
int _kdLastBarTap = 0;

class KdTopBar extends StatelessWidget {
  final DesktopTabController controller;
  const KdTopBar({Key? key, required this.controller}) : super(key: key);

  static const double height = 54;

  void _go(int i) {
    controller.jumpToByKey(kTabLabelHomePage);
    kdTop.value = i;
  }

  Future<void> _toggleMax() async => stateGlobal.setMaximized(await toggleMaximize(true));

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Container(
      height: height,
      decoration: BoxDecoration(color: c.bar, border: Border(bottom: BorderSide(color: c.border, width: 1))),
      child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: LayoutBuilder(builder: (context, box) => Obx(() {
        // larger text counts as a narrower bar, and so does the new-version mark
        final full = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) - (kdNextVersion.value.isEmpty ? 0 : 44);
        final cams = kdVisionOn.value ? 150 : 0; // one more name in the bar
        // "More" never costs the tabs their names: where only one of the two fits, it stays in the settings
        final names = (kdIsAr() ? 670 : 740) + cams;
        final more = kdMoreItems().isNotEmpty && (full >= names + 44 || full < names);
        final w = full - (more ? 44 : 0);
        final showWord = w >= (kdIsAr() ? 830 : 870) + cams;
        final showNav = w >= names;
        final tight = w < 480;
        final gap = ((w - 830 - cams) / 227).clamp(0.0, 1.0);
        return Stack(children: [
          // empty parts of the bar move the window; a double click maximizes it
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final now = DateTime.now().millisecondsSinceEpoch;
                final elapsed = now - _kdLastBarTap;
                _kdLastBarTap = now;
                if (elapsed < bind.getDoubleClickTime()) _toggleMax();
              },
              onPanStart: (_) => startDragging(true),
            ),
          ),
          Row(children: [
            SizedBox(width: tight ? 6 : 15.3),
            if (w >= 410) IgnorePointer(child: KdLogo(word: showWord)),
            SizedBox(width: (tight ? 2 : 14) + 43 * gap),
            Obx(() {
              final st = controller.state.value;
              final home = st.selected == 0;
              Widget item(int i, String icon, String label, double iconSize) => KdNavItem(
                  icon: icon,
                  label: label,
                  iconSize: iconSize,
                  compact: !showNav,
                  small: !showWord,
                  selected: home && kdTop.value == i,
                  onTap: () => _go(i));
              final space = SizedBox(width: 4 + 28 * gap);
              return Row(children: [
                item(0, KdIcons.link, kdT('الاتصال', 'Connect'), 20),
                SizedBox(width: 4 + 30.5 * gap),
                item(1, KdIcons.monitor, kdT('أجهزتي', 'My devices'), 21),
                space,
                item(2, KdIcons.grid, kdT('غرفة المتابعة', 'Monitoring'), 21),
                if (kdVisionOn.value) ...[space, item(3, kvCamIcon, kdT('كاميرات المراقبة', 'Cameras'), 21)],
                if (more) ...[space, KdMoreButton(word: w >= (kdNextVersion.value.isEmpty ? 950 : (kdIsAr() ? 1020 : 1060)) + cams, onCameras: () => _go(3))],
              ]);
            }),
            const Spacer(),
            KdNewVersionMark(word: w >= 950 + cams),
            if (!bind.isDisableSettings())
              Obx(() {
                final st = controller.state.value;
                final open = st.selected < st.tabs.length && st.tabs[st.selected].key == kTabLabelSettingPage;
                return KdIconButton(
                  icon: KdIcons.gear,
                  label: open ? kdT('إغلاق الإعدادات', 'Close settings') : translate('Settings'),
                  color: open ? c.accentText : c.ink,
                  background: open ? c.select : null,
                  size: 20,
                  box: 36,
                  toggled: open,
                  onTap: () => open ? controller.remove(st.selected) : DesktopTabPage.onAddSetting(),
                );
              }),
            const SizedBox(width: 3),
            const KdLanguageButton(),
            if (!tight) ...[
              const SizedBox(width: 11),
              Container(width: 1, height: 20, color: c.muted.withOpacity(0.55)),
              const SizedBox(width: 11),
            ],
            _win(c, IconFont.min, translate('Minimize'), () => windowManager.minimize(), 16, tight: tight),
            Obx(() => _win(c, stateGlobal.isMaximized.isTrue ? IconFont.restore : IconFont.max,
                translate(stateGlobal.isMaximized.isTrue ? 'Restore' : 'Maximize'), _toggleMax, 15, tight: tight)),
            // hides to the tray, exactly like the old title bar
            _win(c, IconFont.close, translate('Close'), () => windowManager.close(), 16, close: true, tight: tight),
            SizedBox(width: tight ? 0 : 6),
          ]),
        ]);
      }))),
    );
  }

  Widget _win(KdColors c, IconData icon, String label, VoidCallback onTap, double size, {bool close = false, bool tight = false}) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        child: Semantics(
          button: true,
          label: label,
          child: InkWell(
            hoverColor: close ? const Color(0xFFDC3C3D) : null,
            onTap: onTap,
            child: SizedBox(width: tight ? 34 : 40.6, height: height - 1, child: Icon(icon, size: size, color: c.ink)),
          ),
        ),
      );
}

/// The published version when it is newer than this one, else ''. Filled by the regular look and by the About button.
final RxString kdNextVersion = ''.obs;

/// The version that is downloaded and only waits for the open session to end, or ''. The silent updater (SYSTEM) writes it
/// beside the program, where ordinary users can read but not write.
final RxString kdHeldVersion = ''.obs;
String Function() kdReadHeld = () {
  try {
    final f = File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}kayan-update-waits.txt');
    return f.existsSync() && f.lengthSync() < 64 ? f.readAsStringSync().trim() : '';
  } catch (_) {
    return '';
  }
};

void kdLookHeld() {
  final v = kdReadHeld();
  kdHeldVersion.value = RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}$').hasMatch(v) && kdNewer(v, kdVersion) ? v : '';
  if (kdHeldVersion.value.isNotEmpty && (kdNextVersion.value.isEmpty || kdNewer(v, kdNextVersion.value))) kdNextVersion.value = v;
}

// ---------- the parts that are not in the bar yet: one button leads to them ----------
/// 'cams' while the cameras are switched off; the plans and the users where their service is part of the build.
List<String> kdMoreItems() => bind.isDisableSettings()
    ? const []
    : [if (!kdVisionOn.value) 'cams', if (kdPlansReady()) ...['plans', 'users']];

class KdMoreButton extends StatelessWidget {
  final bool word;
  final VoidCallback onCameras;
  const KdMoreButton({Key? key, required this.word, required this.onCameras}) : super(key: key);

  Future<void> _open(BuildContext context) async {
    final b = context.findRenderObject() as RenderBox;
    final c = KdColors.of(context);
    PopupMenuItem<String> row(String v, String icon, String name, String about) => PopupMenuItem(
        value: v,
        height: 50,
        child: Row(children: [
          KdIcon(icon, size: 20, color: c.accentText),
          const SizedBox(width: 12),
          Flexible(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: c.ink, height: 1.3)),
            Text(about, style: TextStyle(fontSize: 12, color: c.muted, height: 1.3)),
          ])),
        ]));
    final picked = await showMenu<String>(
      context: context,
      position: kdMenuAt(context, b.localToGlobal(Offset(kdIsAr() ? b.size.width : 0, b.size.height - 4))),
      items: [
        for (final i in kdMoreItems())
          switch (i) {
            'cams' => row(i, kvCamIcon, kdT('كاميرات المراقبة', 'Cameras'), kdT('يضيف تبويبها إلى الشريط', 'Adds its tab to the bar')),
            'plans' => row(i, KdIcons.star, kdT('الباقات والاشتراكات', 'Plans and subscriptions'), kdT('الباقة الحالية والفواتير', 'Your plan and invoices')),
            _ => row(i, KdIcons.people, kdT('المستخدمون والصلاحيات', 'Users and rights'), kdT('من يدخل وماذا يرى', 'Who signs in, and what they see')),
          },
      ],
    );
    if (picked == null) return;
    if (picked == 'cams') {
      await kdVisionSet(true);
      onCameras();
    } else if (context.mounted) {
      await kdPlansOpen(context, picked == 'users' ? KdPlansTab.users : KdPlansTab.mine);
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
        kdVisionOn.value;
        if (kdMoreItems().isEmpty) return const SizedBox.shrink();
        return Builder(
            builder: (context) => KdNavItem(
                icon: KdIcons.more,
                label: kdT('المزيد', 'More'),
                iconSize: 20,
                compact: !word,
                selected: false,
                onTap: () => _open(context)));
      });
}

void kdSetLatest(String v) {
  if (v.isNotEmpty) kdNextVersion.value = kdNewer(v, kdVersion) ? v : ''; // '' = could not look: keep what is known
}

/// A gold down arrow in the header, only while a newer version is out. Opens "About KAYAN DESK".
class KdNewVersionMark extends StatelessWidget {
  final bool word;
  const KdNewVersionMark({Key? key, required this.word}) : super(key: key);

  @override
  Widget build(BuildContext context) => Obx(() {
        final v = kdNextVersion.value;
        if (v.isEmpty) return const SizedBox.shrink();
        final c = KdColors.of(context);
        final label = kdHeldVersion.value.isNotEmpty
            ? kdT('الإصدار ${kdHeldVersion.value} جاهز · يُثبَّت بعد إغلاق الجلسة', 'Version ${kdHeldVersion.value} is ready · installs after the session ends')
            : kdT('إصدار جديد $v · يُثبَّت تلقائياً', 'New version $v · installs by itself');
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Tooltip(
            message: label,
            excludeFromSemantics: true,
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              child: Material(
                color: c.gold.withOpacity(0.14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17), side: BorderSide(color: c.gold.withOpacity(0.75))),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: bind.isDisableSettings() ? null : () => DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.about),
                  child: SizedBox(
                    height: 32,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: word ? 12 : 7),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        KdIcon(KdIcons.down, size: 17, color: c.gold, stroke: 1.9),
                        if (word) ...[
                          const SizedBox(width: 7),
                          Text(kdT('تحديث $v', 'Update $v'),
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.gold, height: 1.2)),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      });
}

class KdLogo extends StatelessWidget {
  final bool word;
  const KdLogo({Key? key, this.word = true}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: 'KAYAN DESK',
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
          child: word
              ? SvgPicture.asset(dark ? 'assets/logo-bar-dark.svg' : 'assets/logo-bar.svg', height: 41)
              : SvgPicture.asset(dark ? 'assets/icon-dark.svg' : 'assets/icon.svg', width: 38, height: 38)),
    );
  }
}

/// The gold line under the open page and the open list.
class KdUnderline extends StatelessWidget {
  final bool on;
  final EdgeInsets padding;
  final Widget child;
  const KdUnderline({Key? key, required this.on, required this.padding, required this.child}) : super(key: key);

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        Padding(padding: padding, child: child),
        if (on)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 3,
            child: DecoratedBox(
                decoration:
                    BoxDecoration(gradient: kdBrandLine, borderRadius: BorderRadius.vertical(top: Radius.circular(3)))),
          ),
      ]);
}

class KdNavItem extends StatelessWidget {
  final String icon, label;
  final double iconSize;
  final bool selected, compact, small;
  final VoidCallback onTap;
  const KdNavItem(
      {Key? key,
      required this.icon,
      required this.label,
      required this.iconSize,
      required this.selected,
      required this.compact,
      this.small = false,
      required this.onTap})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final color = selected ? c.accentText : c.ink;
    final body = Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: KdTopBar.height - 1,
          margin: const EdgeInsets.only(bottom: 1.4),
          child: KdUnderline(
            on: selected,
            padding: const EdgeInsets.fromLTRB(11, 0, 11, 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              KdIcon(icon, size: iconSize, color: color),
              if (!compact) ...[
                const SizedBox(width: 9),
                Text(label, style: TextStyle(fontSize: small ? 15 : 17.5, fontWeight: FontWeight.w700, color: color, height: 1.2)),
              ],
            ]),
          ),
        ),
      ),
    );
    return compact ? Tooltip(message: label, excludeFromSemantics: true, child: body) : body;
  }
}

Future<void> kdChangeLanguage(String v) async {
  await bind.mainSetLocalOption(key: kCommConfKeyLang, value: v);
  bind.mainChangeLanguage(lang: v);
  Get.updateLocale(kdLocale());
  reloadAllWindows();
}

class KdLanguageButton extends StatelessWidget {
  const KdLanguageButton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return PopupMenuButton<String>(
      tooltip: kdT('اللغة', 'Language'),
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      onSelected: (v) {
        if ((v == 'ar') != kdIsAr()) kdChangeLanguage(v);
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(value: 'ar', checked: kdIsAr(), child: const Text('العربية')),
        CheckedPopupMenuItem(value: 'en', checked: !kdIsAr(), child: const Text('English')),
      ],
      child: SizedBox(width: 36, height: 36, child: Center(child: KdIcon(KdIcons.globe, size: 20, color: c.ink, stroke: 1.4))),
    );
  }
}

// ---------- page frame: notices, the page, the footer ----------
class KdHomeShell extends StatefulWidget {
  final Widget page;
  final Widget notices;
  const KdHomeShell({Key? key, required this.page, required this.notices}) : super(key: key);

  @override
  State<KdHomeShell> createState() => _KdHomeShellState();
}

/// One slow clock for all "last connection" texts (never a timer per row).
final RxInt kdTick = 0.obs;

class _KdHomeShellState extends State<KdHomeShell> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    kdReloadFavs();
    WidgetsBinding.instance.addPostFrameCallback((_) => kdVisionLoad());
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      kdLastCache.clear();
      kdTick.value++;
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final light = Theme.of(context).brightness == Brightness.light;
    return Material(
      color: c.bg,
      child: Ink(
          decoration: light
              ? const BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBF7FA), Color(0xFFF5EDF2)]))
              : null,
          child: Column(children: [
        widget.notices,
        Expanded(
          child: Obx(() => IndexedStack(
                index: kdTop.value == 3 && kdVisionOn.value ? 2 : (kdTop.value == 2 ? 1 : 0),
                sizing: StackFit.expand,
                children: [widget.page, const KdWallPage(), if (kdVisionOn.value) const KdVisionPage()],
              )),
        ),
        // the wall takes the footer's place too
        Obx(() => kdTop.value >= 2 ? const SizedBox() : const KdFooter()),
      ])),
    );
  }
}

/// The newest published version, or '' when it cannot be read. Shown only: installing stays with the signed silent update.
Future<String> Function() kdLatestVersion = () async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final q = await http.getUrl(Uri.parse('https://github.com/ameeralsalmi90-droid/kayan-desk/releases/latest/download/latest.json'));
    final r = await q.close().timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) return '';
    final v = '${jsonDecode(await r.transform(utf8.decoder).join())['version']}';
    return RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}$').hasMatch(v) ? v : '';
  } catch (_) {
    return '';
  } finally {
    http.close(force: true);
  }
};

bool kdNewer(String a, String b) {
  final x = a.split('.').map(int.parse).toList(), y = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

/// A quiet line in the bottom bar: a newer version is on its way, or this one was just installed.
class KdUpdateNote extends StatefulWidget {
  /// true = the customer edition's small window: a full-width gold strip above its footer
  final bool side;
  const KdUpdateNote({Key? key, this.side = false}) : super(key: key);

  @override
  State<KdUpdateNote> createState() => _KdUpdateNoteState();
}

class _KdUpdateNoteState extends State<KdUpdateNote> {
  static const seen = 'kd-seen-version';
  Timer? _timer, _held;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final last = bind.getLocalFlutterOption(k: seen);
    _done = last.isNotEmpty && last != kdVersion;
    if (last != kdVersion) bind.setLocalFlutterOption(k: seen, v: kdVersion);
    _timer = Timer(const Duration(seconds: 20), _look);
    WidgetsBinding.instance.addPostFrameCallback((_) => kdLookHeld());
    _held = Timer.periodic(const Duration(minutes: 1), (_) => kdLookHeld());
  }

  Future<void> _look() async {
    final v = await kdLatestVersion();
    if (!mounted) return;
    kdSetLatest(v);
    kdLookHeld();
    _timer = Timer(const Duration(hours: 6), _look);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _held?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() => _line(context, kdNextVersion.value, kdHeldVersion.value));

  Widget _strip(String text, bool waiting) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
        child: Material(
          color: kdCardGold.withOpacity(0.14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: kdCardGold.withOpacity(0.75))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: waiting ? null : () => setState(() => _done = false),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(children: [
                KdIcon(waiting ? KdIcons.down : KdIcons.refresh, size: 17, color: kdCardGold, stroke: 1.9),
                const SizedBox(width: 9),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.w500, color: kdCardGold))),
              ]),
            ),
          ),
        ),
      );

  Widget _line(BuildContext context, String next, String held) {
    if (next.isEmpty && !_done) return const SizedBox.shrink();
    final c = KdColors.of(context);
    final text = held.isNotEmpty
        ? kdT('الإصدار $held جاهز · يُثبَّت بعد إغلاق الجلسة', 'Version $held is ready · installs after the session')
        : next.isNotEmpty
        ? kdT('يتوفر الإصدار $next · يُثبَّت تلقائياً', 'Version $next is out · installs by itself')
        : kdT('تم التحديث إلى الإصدار $kdVersion', 'Updated to version $kdVersion');
    if (widget.side) return _strip(text, next.isNotEmpty);
    return Tooltip(
      message: held.isNotEmpty
          ? kdT('توجد جلسة اتصال مفتوحة، ولا يقطعها التحديث. يُثبَّت خلال ساعات من إغلاقها، أو بعد يوم على الأكثر إن بقيت مفتوحة',
              'A session is open and the update does not cut it. It installs within hours after the session ends, or after about a day if it stays open')
          : next.isNotEmpty
          ? kdT('يُثبَّت بصمت خلال ساعات دون أي إجراء منك، وينتظر انتهاء جلسة الاتصال الجارية', 'Installs silently within hours; it waits for an open session to end')
          : kdT('اضغط لإخفاء الإشعار', 'Click to hide'),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: next.isNotEmpty ? null : () => setState(() => _done = false),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            KdIcon(KdIcons.refresh, size: 16, color: c.gold),
            const SizedBox(width: 7),
            Flexible(
                child: Text(text,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.accentText))),
          ]),
        ),
      ),
    );
  }
}

class KdFooter extends StatelessWidget {
  const KdFooter({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: c.bar, border: Border(top: BorderSide(color: c.border))),
      child: Row(children: [
        Expanded(child: Row(children: [
        Flexible(
          child: Tooltip(
            message: kdT('تفاصيل حماية هذا الجهاز', 'How this device is protected'),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: kdShowProtection,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  KdIcon(KdIcons.shield, size: 20, color: c.accentText),
                  const SizedBox(width: 11),
                  Flexible(
                    child: Text(kdT('تحقق من هوية المتصل قبل منح الإذن', 'Check who is calling before you allow access'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: c.ink)),
                  ),
                ]),
              ),
            ),
          ),
        ),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: const KdUpdateNote()),
        ])),
        // KAYAN QUALITY DNA: the four principles, in their fixed order
        if (MediaQuery.sizeOf(context).width >= 900) ...[
          for (final p in [
            (KdIcons.target, kdT('الدقة', 'Accuracy')),
            (KdIcons.bolt, kdT('السرعة', 'Performance')),
            (KdIcons.click, kdT('السهولة', 'Simplicity')),
            (KdIcons.shield, kdT('الأمان', 'Security')),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                KdIcon(p.$1, size: 14, color: c.gold),
                const SizedBox(width: 5),
                Text(p.$2, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.muted, height: 1.2)),
              ]),
            ),
          const SizedBox(width: 8),
        ],
      ]),
    );
  }
}

void kdShowProtection() {
  gFFI.dialogManager.show((setState, close, context) {
    final c = KdColors.of(context);
    Widget line(String t) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: KdIcon(KdIcons.shield, size: 17, color: c.accentText)),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 14, height: 1.5))),
          ]),
        );
    return CustomAlertDialog(
      title: Text(kdT('حماية هذا الجهاز', 'How this device is protected')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        line(kdT('لا يدخل أحد إلا بموافقتك أو بكلمة المرور الظاهرة في هذا الجهاز.',
            'Nobody connects without your approval or a password shown on this device.')),
        line(kdT('اسأل المتصل عن اسمه وسبب اتصاله قبل أن تعطيه كلمة المرور.',
            'Ask callers for their name and reason before you share the password.')),
        line(kdT('تستطيع إنهاء أي جلسة في أي وقت من نافذة الجلسة.', 'You can end any session at any time from its window.')),
        line(kdT('حالة التشفير تظهر داخل كل جلسة بعد الاتصال.', 'Each session shows its own encryption state once connected.')),
      ]),
      actions: [
        if (!bind.isDisableSettings())
          dialogButton(kdT('إعدادات الحماية', 'Security settings'), isOutline: true, onPressed: () {
            close();
            DesktopSettingPage.switch2page(SettingsTabKey.safety);
          }),
        dialogButton('OK', onPressed: close),
      ],
      onSubmit: close,
      onCancel: close,
    );
  });
}

/// Notices of the old side panel (install, service, system error...) as one slim strip.
Widget kdNoticeStrip(BuildContext context, String title, String content, String btn, VoidCallback onPressed,
    {String? help, VoidCallback? onHelp, VoidCallback? onClose}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final fg = dark ? const Color(0xFFF7DFAE) : const Color(0xFF4A3205);
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(12.7, 10, 12.7, 0),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: dark ? const Color(0xFF3A2C12) : const Color(0xFFFDF3DC),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: dark ? const Color(0xFF6B5220) : const Color(0xFFEBCB86)),
    ),
    child: Row(children: [
      Icon(Icons.info_outline_rounded, size: 18, color: fg),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
            [if (title.isNotEmpty) translate(title), if (content.isNotEmpty) translate(content)].join(' — '),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: fg, height: 1.4)),
      ),
      if (help != null) TextButton(onPressed: onHelp, child: Text(translate(help), style: TextStyle(color: fg))),
      if (btn.isNotEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: KdColors.light.purple,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 32),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
            onPressed: onPressed,
            child: Text(translate(btn)),
          ),
        ),
      if (onClose != null)
        IconButton(tooltip: translate('Close'), iconSize: 16, color: fg, icon: const Icon(Icons.close), onPressed: onClose),
    ]),
  );
}

// ---------- this device ----------
class KdDeviceCard extends StatefulWidget {
  const KdDeviceCard({Key? key}) : super(key: key);

  @override
  State<KdDeviceCard> createState() => KdDeviceCardState();
}

class KdDeviceCardState extends State<KdDeviceCard> with WindowListener, WidgetsBindingObserver {
  static const revealFor = Duration(seconds: 15);
  final _svcStopped = Get.find<RxBool>(tag: 'stop-service');
  bool _shown = false;
  Timer? _hideTimer;
  Worker? _topWatch;

  @visibleForTesting
  bool get passwordShown => _shown;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    _topWatch = ever(kdTop, (_) => _hide());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _topWatch?.dispose();
    super.dispose();
  }

  @override
  void deactivate() {
    _shown = false;
    _hideTimer?.cancel();
    super.deactivate();
  }

  void _hide() {
    _hideTimer?.cancel();
    if (_shown && mounted) setState(() => _shown = false);
  }

  void _toggle() {
    if (_shown) return _hide();
    setState(() => _shown = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(revealFor, _hide);
  }

  @override
  void onWindowBlur() => _hide();
  @override
  void onWindowMinimize() => _hide();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _hide();
  }

  void _copy(String text) {
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text.replaceAll(RegExp(r'\s'), '')));
    showToast(translate('Copied'));
  }

  Widget _status() => Obx(() {
        final s = stateGlobal.svcStatus.value;
        final stopped = _svcStopped.value;
        final (Color dot, String text) = stopped
            ? (const Color(0xFFFF7B7B), kdT('الخدمة متوقفة', 'Service stopped'))
            : s == SvcStatus.ready
                ? (const Color(0xFF16C46A), kdT('جاهز', 'Ready'))
                : s == SvcStatus.connecting
                    ? (const Color(0xFFFFB938), kdT('جارٍ التهيئة', 'Connecting'))
                    : (const Color(0xFFFF7B7B), kdT('غير متصل بالخادم', 'Not connected to the server'));
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 9.4, height: 9.4, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 11),
          Flexible(
              child: Text(text,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, color: Colors.white))),
          if (stopped)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: InkWell(
                onTap: () => start_service(true),
                child: Text(kdT('تشغيل', 'Start'),
                    style: const TextStyle(fontSize: 14, color: kdCardGold, decoration: TextDecoration.underline)),
              ),
            ),
        ]);
      });

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(fontSize: 15, color: Color(0xFFE9DCEB), height: 1.2);
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Consumer<ServerModel>(builder: (context, model, _) {
        final byClick = model.approveMode == 'click';
        final permanent = model.verificationMethod == kUsePermanentPassword;
        final hasOneTime = !byClick && !permanent;
        return ClipRRect(
          borderRadius: BorderRadius.circular(kdRadius),
          child: LayoutBuilder(builder: (context, box) {
            final more = ((box.maxHeight - 219.4) / 3).clamp(0.0, 8.0);
            return CustomPaint(
            painter: KdCardPainter(rtl: Directionality.of(context) == TextDirection.rtl),
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 14.7 + more, 24, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: 34.7,
                  child: Row(children: [
                    Transform.translate(
                      offset: Offset(Directionality.of(context) == TextDirection.rtl ? 5 : -5, 0),
                      child: const KdIcon(KdIcons.laptop, size: 39, color: Colors.white, stroke: 1.35),
                    ),
                    const SizedBox(width: 7),
                    Text(kdT('هذا الجهاز', 'This device'),
                        style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w700, color: Colors.white, height: 1.2)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Transform.translate(
                            offset: Offset(Directionality.of(context) == TextDirection.rtl ? -3 : 3, -4.5),
                            child: Align(alignment: AlignmentDirectional.centerEnd, child: _status()))),
                  ]),
                ),
                const SizedBox(height: 8.7),
                SizedBox(
                    height: 24,
                    child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(kdT('معرّف الجهاز', 'Device ID'), style: label))),
                SizedBox(
                  height: 38.7,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: model.serverId,
                    builder: (context, v, _) => Row(children: [
                      Flexible(
                        child: Transform.translate(
                          offset: Offset(Directionality.of(context) == TextDirection.rtl ? 2.5 : -1, 0),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SelectableText(
                              v.text.isEmpty ? '…' : formatID(v.text),
                              maxLines: 1,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                  fontSize: 28.7, fontWeight: FontWeight.w700, color: kdCardGold, height: 1.2, letterSpacing: 0.2),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 15),
                      _btn(KdIcons.copy, kdT('نسخ المعرّف', 'Copy ID'), () => _copy(v.text)),
                    ]),
                  ),
                ),
                SizedBox(height: 12.3 + more / 2),
                Container(
                    height: 1,
                    decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0x33E2B857), Color(0xB3E2B857), Color(0x33E2B857)]))),
                SizedBox(height: 7.7 + more / 2),
                SizedBox(
                  height: 24,
                  child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                          hasOneTime
                              ? kdT('كلمة المرور المؤقتة', 'One-time password')
                              : kdT('طريقة الدخول', 'How to get in'),
                          style: label)),
                ),
                SizedBox(
                  height: 28,
                  child: hasOneTime
                      ? ValueListenableBuilder<TextEditingValue>(
                          valueListenable: model.serverPasswd,
                          builder: (context, v, _) => Row(children: [
                            Expanded(
                                child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: FittedBox(fit: BoxFit.scaleDown, child: _secret(v.text)))),
                            _btn(_shown ? KdIcons.eyeOff : KdIcons.eye,
                                _shown ? kdT('إخفاء كلمة المرور', 'Hide password') : kdT('إظهار كلمة المرور مؤقتاً', 'Show password for a moment'), _toggle,
                                size: 26.5),
                            const SizedBox(width: 13),
                            _btn(KdIcons.copy, kdT('نسخ كلمة المرور', 'Copy password'), () => _copy(v.text)),
                            const SizedBox(width: 11),
                            _btn(KdIcons.refresh, kdT('كلمة مرور جديدة', 'New password'), () => bind.mainUpdateTemporaryPassword()),
                            const SizedBox(width: 5),
                          ]),
                        )
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                              byClick
                                  ? kdT('بموافقتك على كل طلب، دون كلمة مرور', 'By your approval each time, no password')
                                  : kdT('بكلمة المرور الدائمة المحفوظة', 'With the saved permanent password'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14.5, color: kdCardGold)),
                        ),
                ),
              ]),
            ),
          );
          }),
        );
      }),
    );
  }

  Widget _secret(String text) {
    if (_shown) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text.isEmpty ? '…' : text,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white, height: 1.2, letterSpacing: 1.5)),
      );
    }
    // always six dots: neither the text nor its length is given away
    return Semantics(
      label: kdT('كلمة المرور مخفية', 'Password hidden'),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4.6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 6; i++)
            Container(
              width: 11,
              height: 11,
              margin: const EdgeInsetsDirectional.only(end: 6.4),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            ),
        ]),
      ),
    );
  }

  Widget _btn(String icon, String label, VoidCallback onTap, {double size = 24.5}) => KdIconButton(
      icon: icon, label: label, onTap: onTap, color: Colors.white, size: size, box: 36, boxH: 30, hover: const Color(0x26FFFFFF));
}

/// The plum panel of the KAYAN sign-in screens. Still and drawn once.
class KdCardPainter extends CustomPainter {
  final bool rtl;
  const KdCardPainter({required this.rtl});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // the arcs stay in the corner away from the title
    if (!rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    // --ka-hero: plum 160deg, a gold light and two thin gold arcs from the top corner
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
              begin: Alignment(0.35, -1),
              end: Alignment(-0.35, 1),
              colors: [Color(0xFF552966), Color(0xFF3A183F), Color(0xFF2B103B), Color(0xFF22092F)],
              stops: [0, 0.38, 0.75, 1]).createShader(rect));
    canvas.drawRect(
        rect,
        Paint()
          ..shader = const RadialGradient(
              center: Alignment.topLeft, radius: 1.5, colors: [Color(0x2EE2B857), Color(0x00E2B857)]).createShader(rect));
    canvas.save();
    canvas.clipRect(rect);
    for (final (r, a) in const [(0.30, 0x66), (0.40, 0x47), (0.52, 0x33)]) {
      canvas.drawCircle(
          Offset.zero,
          size.width * r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0xFFE2B857).withAlpha(a));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant KdCardPainter oldDelegate) => oldDelegate.rtl != rtl;
}

// ---------- white panels ----------
class KdPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool strip; // the gold strip on top of the KAYAN cards
  const KdPanel({Key? key, required this.child, this.padding = EdgeInsets.zero, this.strip = false}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(kdRadius),
          border: Border.all(color: c.border),
          boxShadow: Theme.of(context).brightness == Brightness.dark
              ? null
              : const [BoxShadow(color: Color(0x142B103B), blurRadius: 18, offset: Offset(0, 6))]),
      child: strip
          ? ClipRRect(
              borderRadius: BorderRadius.circular(kdRadius - 1),
              child: Stack(children: [
                Positioned.fill(child: child),
                const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 3.5,
                    child: DecoratedBox(decoration: BoxDecoration(gradient: kdBrandLine))),
              ]))
          : child,
    );
  }
}

/// remote control / view only / files: three tiles, the open one like the open tab of the KAYAN systems
class KdModeBar extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const KdModeBar({Key? key, required this.value, required this.onChanged}) : super(key: key);

  static const double height = 64;

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    final items = [
      (KdIcons.cursor, kdT('تحكم عن بعد', 'Remote control'), kdT('الشاشة ولوحة المفاتيح', 'Screen and keyboard')),
      (KdIcons.eye, kdT('مشاهدة فقط', 'View only'), kdT('متابعة دون تدخّل', 'Watch, no control')),
      (KdIcons.folder, kdT('نقل الملفات', 'File transfer'), kdT('إرسال واستقبال', 'Send and receive')),
    ];
    return SizedBox(
      height: height,
      child: LayoutBuilder(builder: (context, box) {
        final gap = box.maxWidth < 480 ? 6.0 : 10.0;
        final each = (box.maxWidth - 2 * gap) / 3;
        final stacked = each < 150; // icon above the name
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) SizedBox(width: gap),
            Expanded(child: _tile(c, items[i], value == i, stacked, () => onChanged(i))),
          ],
        ]);
      }),
    );
  }

  Widget _tile(KdColors c, (String, String, String) it, bool on, bool stacked, VoidCallback onTap) {
    final name = Text(it.$2,
        maxLines: 1,
        style: TextStyle(
            fontSize: stacked ? 13.5 : 16, fontWeight: FontWeight.w500, height: 1.2, color: on ? Colors.white : c.ink));
    final icon = KdIcon(it.$1, size: stacked ? 20 : 21, color: on ? kdCardGold : c.accentText, stroke: 1.4);
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: on,
      label: it.$2,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: on ? const [BoxShadow(color: Color(0x332B103B), blurRadius: 12, offset: Offset(0, 5))] : null),
        child: Material(
          color: c.header,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14), side: on ? BorderSide.none : BorderSide(color: c.border)),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: on ? const BoxDecoration(gradient: kdBtnFill) : null,
            child: InkWell(
              // the same alpha for both states: a tile chosen under the mouse keeps the alpha it was first painted with
              focusColor: on ? const Color(0x40FFFFFF) : c.purple.withAlpha(0x40),
              hoverColor: on ? const Color(0x14FFFFFF) : c.purple.withAlpha(0x14),
              onTap: onTap,
              child: Stack(children: [
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: stacked ? 6 : 12),
                    child: stacked
                        ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            icon,
                            const SizedBox(height: 5),
                            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: name)),
                          ])
                        : Row(children: [
                            Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: on ? const Color(0x1FFFFFFF) : c.surface,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(color: on ? const Color(0x59E2B857) : c.border)),
                                child: icon),
                            const SizedBox(width: 11),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      name,
                                      const SizedBox(height: 5),
                                      Text(it.$3,
                                          maxLines: 1,
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w400,
                                              height: 1.2,
                                              color: on ? const Color(0xFFE9DCEB) : c.muted)),
                                    ]),
                              ),
                            ),
                          ]),
                  ),
                ),
                if (on)
                  const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 3,
                      child: DecoratedBox(decoration: BoxDecoration(gradient: kdBrandLine))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Connect button with the former arrow menu at its far end.
class KdConnectButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onPressed;
  final void Function(Offset at) onMore;
  const KdConnectButton({Key? key, required this.busy, required this.onPressed, required this.onMore}) : super(key: key);

  void _menuBelow(BuildContext context) {
    final box = context.findRenderObject() as RenderBox;
    onMore(box.localToGlobal(Offset(0, box.size.height)));
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Opacity(
      opacity: busy ? 0.7 : 1,
      child: DecoratedBox(
      decoration: kdBtnBox(12),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 3,
              child: DecoratedBox(decoration: BoxDecoration(gradient: kdBrandLine))),
          Positioned.fill(
            child: Semantics(
              button: true,
              enabled: !busy,
              child: InkWell(
                focusColor: const Color(0x40FFFFFF),
                hoverColor: const Color(0x1FFFFFFF), // the theme's own hover colour is solid and would hide the button
                onTap: busy ? null : onPressed,
                onSecondaryTapDown: (e) => onMore(e.globalPosition),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 15, end: 26),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (busy)
                    const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  else
                    const SizedBox.shrink(),
                  if (busy) const SizedBox(width: 10),
                  if (!busy && rtl) ...const [
                    KdIcon(KdIcons.arrow, size: 20, color: kdCardGold, stroke: 1.6),
                    SizedBox(width: 13),
                  ],
                  Text(busy ? kdT('جارٍ الاتصال…', 'Connecting…') : kdT('اتصال', 'Connect'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white, height: 1.2)),
                  if (!busy && !rtl) ...[
                    const SizedBox(width: 13),
                    Transform.scale(
                        scaleX: -1, child: const KdIcon(KdIcons.arrow, size: 20, color: kdCardGold, stroke: 1.6)),
                  ],
                    ]),
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            child: Builder(
              builder: (context) => Tooltip(
                message: kdT('المزيد من طرق الاتصال', 'More ways to connect'),
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: kdT('المزيد من طرق الاتصال', 'More ways to connect'),
                  child: InkWell(
                    focusColor: const Color(0x40FFFFFF),
                    hoverColor: const Color(0x1FFFFFFF),
                    onTap: () => _menuBelow(context),
                    child: const SizedBox(
                      width: 26,
                      child: Center(child: KdIcon(KdIcons.chevron, size: 12, color: kdCardGold, stroke: 2)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
      ),
    );
  }
}

// ---------- favourites, status, last connection ----------
final RxSet<String> kdFavs = <String>{}.obs;

Future<void> kdReloadFavs() async {
  final f = await bind.mainGetFav();
  kdFavs.assignAll(f.toSet());
}

/// Every place that stores the favourites goes through here, so the stars follow at once.
Future<void> kdStoreFav(List<String> favs) async {
  await bind.mainStoreFav(favs: favs);
  kdFavs.assignAll(favs.toSet());
}

Future<void> kdToggleFav(String id) async {
  final favs = (await bind.mainGetFav()).toList();
  if (!favs.remove(id)) favs.add(id);
  await kdStoreFav(favs);
  await bind.mainLoadFavPeers();
}

/// Devices the server has answered about since the program started.
final Set<String> kdStatusKnown = {};

/// true when at least one of them is new
bool kdNoteStatus(Map<String, dynamic> evt) {
  final n = kdStatusKnown.length;
  for (final k in ['onlines', 'offlines']) {
    kdStatusKnown.addAll((evt[k] as String).split(',').where((e) => e.isNotEmpty));
  }
  return kdStatusKnown.length != n;
}

enum KdStatus { online, offline, unknown }

KdStatus kdStatusOf(String id, bool online) {
  if (stateGlobal.svcStatus.value != SvcStatus.ready) return KdStatus.unknown;
  if (online) return KdStatus.online;
  return kdStatusKnown.contains(id) ? KdStatus.offline : KdStatus.unknown;
}

const String kKdLast = 'kd-last';
final Map<String, int> kdLastCache = {};

/// Kept with the program's own settings: the device's file is written from several places at once, and the time got lost there.
/// Times noted by earlier versions are still read from that file.
int kdLastConnected(String id) => kdLastCache.putIfAbsent(
    id,
    () => math.max(int.tryParse(bind.getLocalFlutterOption(k: '$kKdLast:$id')) ?? 0,
        int.tryParse(bind.mainGetPeerFlutterOptionSync(id: id, k: kKdLast)) ?? 0));

/// A device removed from the list leaves no time behind.
Future<void> kdForgetLast(String id) async {
  kdLastCache.remove(id);
  await bind.setLocalFlutterOption(k: '$kKdLast:$id', v: '');
}

/// "Today 2:30 PM": when, not how long ago.
/// short = a narrow column: earlier days without the hour.
String kdWhen(int ms, {DateTime? now, bool short = false}) {
  if (ms <= 0) return kdT('غير مسجّل', 'Not recorded');
  final n = now ?? DateTime.now();
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final days = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  final at = '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${two(t.minute)} ${kdT(t.hour < 12 ? 'ص' : 'م', t.hour < 12 ? 'AM' : 'PM')}';
  if (days <= 0) return n.difference(t).inMinutes < 1 ? kdT('الآن', 'Now') : kdT('اليوم $at', short ? at : 'Today $at');
  if (days == 1) return short ? kdT('أمس', 'Yesterday') : kdT('أمس $at', 'Yesterday $at');
  if (days < 7) {
    const ar = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${kdT(ar[t.weekday - 1], en[t.weekday - 1])}${short ? '' : ' $at'}';
  }
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

// ---------- connected devices first ----------
const String kKdOnlineTop = 'kd-online-top';
bool kdOnlineTop() => bind.getLocalFlutterOption(k: kKdOnlineTop) != 'N';

/// While the pointer is over the list nothing moves: a row must not slide away from under a click.
bool kdListHover = false;
bool kdOrderWaits = false;
final Map<String, List<String>> _kdOrder = {};
void kdOrderReset() => _kdOrder.clear();

List<Peer> kdOnlineFirst(List<Peer> peers, String list) {
  if (!kdOnlineTop()) return peers;
  final want = [...peers.where((p) => p.online), ...peers.where((p) => !p.online)];
  final old = _kdOrder[list];
  if (kdListHover && old != null && old.length == peers.length) {
    final at = {for (var i = 0; i < old.length; i++) old[i]: i};
    if (peers.every((p) => at.containsKey(p.id))) {
      final kept = [...peers]..sort((a, b) => at[a.id]!.compareTo(at[b.id]!));
      for (var i = 0; i < kept.length; i++) {
        if (kept[i].id != want[i].id) kdOrderWaits = true;
      }
      return kept;
    }
  }
  _kdOrder[list] = [for (final p in want) p.id];
  return want;
}

String kdAgo(int ms, {DateTime? now}) {
  if (ms <= 0) return kdT('غير مسجّل', 'Not recorded');
  final n = now ?? DateTime.now();
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  final d = n.difference(t);
  if (d.inMinutes < 1) return kdT('الآن', 'Now');
  String ar(int v, String one, String two, String few, String many) =>
      v == 1 ? 'منذ $one' : v == 2 ? 'منذ $two' : v <= 10 ? 'منذ $v $few' : 'منذ $v $many';
  if (d.inMinutes < 60) {
    return kdT(ar(d.inMinutes, 'دقيقة', 'دقيقتين', 'دقائق', 'دقيقة'), '${d.inMinutes} min ago');
  }
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days <= 0) return kdT(ar(d.inHours, 'ساعة', 'ساعتين', 'ساعات', 'ساعة'), '${d.inHours} h ago');
  if (days == 1) return kdT('أمس', 'Yesterday');
  if (days < 7) return kdT(ar(days, 'يوم', 'يومين', 'أيام', 'يوماً'), '$days days ago');
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

// ---------- the list: shared column positions of the header and the rows ----------
class KdColumns {
  final double width;
  const KdColumns(this.width);
  bool get showLast => width >= 700;
  bool get shortTime => width < 960;
  bool get showId => width >= 520;
  bool get showStatusText => width >= 400;
  static const double actions = 288 / 1.5;
  static const double actionsSmall = 152;
  double get tail => width >= 700 ? actions : actionsSmall;
  double get rowHeight => showLast ? 44 : 50;
  static const double headerHeight = 32;
}

class KdListHeader extends StatelessWidget {
  final void Function(BuildContext context)? onMenu;
  const KdListHeader({Key? key, this.onMenu}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    Widget t(String s) => Text(s,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: c.muted, height: 1.2));
    return LayoutBuilder(builder: (context, box) {
      final k = KdColumns(box.maxWidth);
      return Container(
        height: KdColumns.headerHeight,
        decoration: BoxDecoration(color: c.header, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
        child: Row(children: [
          Expanded(
              flex: 444,
              child: Padding(padding: const EdgeInsetsDirectional.only(start: 23), child: t(kdT('اسم الجهاز', 'Device')))),
          if (k.showId) Expanded(flex: 278, child: Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: t(kdT('المعرّف', 'ID')))),
          if (k.showStatusText) Expanded(flex: 276, child: t(kdT('الحالة', 'Status'))),
          if (k.showLast) Expanded(flex: 223, child: t(kdT('آخر اتصال', 'Last connection'))),
          SizedBox(
            width: k.tail,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (onMenu != null)
                Builder(
                  builder: (context) => Tooltip(
                    message: kdT('خيارات القائمة', 'List options'),
                    excludeFromSemantics: true,
                    child: Semantics(
                      button: true,
                      label: kdT('خيارات القائمة', 'List options'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => onMenu!(context),
                        child: SizedBox(
                            width: 34, height: 28, child: Icon(Icons.tune_rounded, size: 16, color: c.accentText)),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 8.5),
            ]),
          ),
        ]),
      );
    });
  }
}

class KdEmpty extends StatelessWidget {
  final String icon, text;
  final String? action;
  final VoidCallback? onAction;
  const KdEmpty({Key? key, required this.icon, required this.text, this.action, this.onAction}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 60,
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.header, shape: BoxShape.circle, border: Border.all(color: kdCardGold, width: 1.2)),
              child: KdIcon(icon, size: 26, color: c.accentText, stroke: 1.4)),
          const SizedBox(height: 12),
          Text(text.split('\n').first,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: c.ink, height: 1.5)),
          if (text.contains('\n'))
            Text(text.substring(text.indexOf('\n') + 1),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.muted, height: 1.6)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      ),
    );
  }
}

// lists that have answered at least once: before that an empty list means "loading", not "nothing"
final Set<String> kdLoaded = {};
final DateTime _kdStarted = DateTime.now();
bool kdStillLoading(String list) =>
    !kdLoaded.contains(list) && DateTime.now().difference(_kdStarted) < const Duration(seconds: 6);

// ---------- support request: prepared here, copied by the user, never sent by the program ----------
void kdSupportDialog() {
  final who = TextEditingController();
  final what = TextEditingController();
  final id = gFFI.serverModel.serverId.text.replaceAll(RegExp(r'\s'), '');
  final masked = id.length > 3 ? '••• ${id.substring(id.length - 3)}' : '•••';
  gFFI.dialogManager.show((setState, close, context) {
    final c = KdColors.of(context);
    String preview() => [
          kdT('طلب دعم كيان', 'KAYAN support request'),
          '${kdT('الاسم أو الفرع', 'Name or branch')}: ${who.text.trim().isEmpty ? '—' : who.text.trim()}',
          '${kdT('التفاصيل', 'Details')}: ${what.text.trim().isEmpty ? '—' : what.text.trim()}',
          '${kdT('آخر المعرّف', 'End of ID')}: \u2066$masked\u2069',
          'KAYAN DESK $kdVersion',
        ].join('\n');
    copy() {
      Clipboard.setData(ClipboardData(text: preview()));
      showToast(kdT('نُسخ الطلب. لم يُرسل بعد.', 'Copied. Nothing was sent.'));
    }

    return CustomAlertDialog(
      title: Text(kdT('طلب دعم كيان', 'KAYAN support')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: who,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: kdT('اسمك أو اسم الفرع', 'Your name or branch'))),
        const SizedBox(height: 10),
        TextField(
            controller: what,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: kdT('ما الذي تحتاجه؟', 'What do you need?'))),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.header, borderRadius: BorderRadius.circular(8)),
          child: Text(preview(), style: TextStyle(fontSize: 13, height: 1.6, color: c.ink)),
        ),
        const SizedBox(height: 10),
        Text(
            kdT('لا يُرسل البرنامج هذا الطلب. انسخه وأرسله إلى دعم كيان بنفسك. لا يحتوي على كلمة المرور.',
                'The program does not send this. Copy it and send it to KAYAN support yourself. It has no password in it.'),
            style: TextStyle(fontSize: 12.5, color: c.muted, height: 1.5)),
      ]),
      actions: [
        dialogButton('Close', onPressed: close, isOutline: true),
        dialogButton(kdT('نسخ الطلب', 'Copy request'), onPressed: copy),
      ],
      onCancel: close,
    );
  });
}

// ---------- search, always visible; the text is the same one the lists already filter by ----------
class KdSearchField extends StatefulWidget {
  final double width;
  const KdSearchField({Key? key, required this.width}) : super(key: key);

  @override
  State<KdSearchField> createState() => _KdSearchFieldState();
}

class _KdSearchFieldState extends State<KdSearchField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    peerSearchTextController.clear();
    peerSearchText.value = '';
  }

  @override
  Widget build(BuildContext context) {
    final c = KdColors.of(context);
    OutlineInputBorder line(Color color, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: color, width: w));
    return SizedBox(
      width: widget.width,
      height: 34,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            _clear();
            _focus.unfocus();
          }
        },
        // Windows packs fields tighter; the box must fill its height
        child: Theme(
          data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard),
          child: TextField(
          controller: peerSearchTextController,
          focusNode: _focus,
          onChanged: (v) => peerSearchText.value = v,
          textAlignVertical: TextAlignVertical.center,
          style: TextStyle(fontSize: 14.5, color: c.ink, height: 1.2),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: c.surface,
            hoverColor: Colors.transparent,
            hintText: kdT('بحث عن جهاز', 'Search devices'),
            hintStyle: TextStyle(fontSize: 14.5, color: c.muted, height: 1.2),
            contentPadding: const EdgeInsets.symmetric(vertical: 8.5),
            prefixIcon: Padding(
                padding: const EdgeInsetsDirectional.only(start: 9, end: 9),
                child: KdIcon(KdIcons.search, size: 18, color: c.ink)),
            prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            suffixIcon: Obx(() => peerSearchText.value.isEmpty
                ? const SizedBox(width: 8)
                : InkWell(
                    onTap: _clear,
                    child: Tooltip(
                        message: kdT('مسح البحث', 'Clear search'),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Icon(Icons.close, size: 15, color: c.muted))))),
            suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
            border: line(c.fieldBorder),
            enabledBorder: line(c.fieldBorder),
            focusedBorder: line(const Color(0xFFC99C3D), 1.6),
          ),
        )),
      ),
    );
  }
}
