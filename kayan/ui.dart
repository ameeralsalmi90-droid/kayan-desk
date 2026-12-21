
// ---------------- KAYAN DESK look (same palette as the KAYAN system) ----------------
const Color kdPurple = Color(0xFF4F1D63);
const Color kdSide = Color(0xFF3B1150);
const Color kdSideDeep = Color(0xFF2A0A3A);
const Color kdGold = Color(0xFFD4A24C);
const Color kdGoldLight = Color(0xFFECC477);
const Color kdLavender = Color(0xFFC9A0E0);
const Color kdCream = Color(0xFFF7F4F0);
const Color kdLine = Color(0xFFECE5DD);
const Color kdInk = Color(0xFF241A2B);

bool kdIsAr() => bind.mainGetLocalOption(key: kCommConfKeyLang) != 'en';

// The side panel: deep purple like the KAYAN system's side bar; everything inside reads light.
ThemeData kdSideTheme(BuildContext context) {
  final t = MyTheme.darkTheme;
  const fg = Color(0xFFEFE9F2);
  return t.copyWith(
    colorScheme: t.colorScheme.copyWith(primary: kdGoldLight, secondary: kdGold, background: kdSide),
    scaffoldBackgroundColor: kdSideDeep,
    canvasColor: kdSide,
    hoverColor: const Color(0xFF4D1863),
    dividerColor: const Color(0xFF5A2A70),
    iconTheme: const IconThemeData(color: kdLavender),
    inputDecorationTheme: const InputDecorationTheme(filled: false, isDense: true, border: InputBorder.none),
    textTheme: t.textTheme.apply(bodyColor: fg, displayColor: fg),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: kdGoldLight)),
  );
}

Widget kdBrand() {
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Row(children: [
      Container(
        width: 36,
        height: 36,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
        child: Image.asset('assets/icon.png'),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          RichText(
            textDirection: TextDirection.ltr,
            text: const TextSpan(
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 2.5),
              children: [
                TextSpan(text: 'KAYAN ', style: TextStyle(color: Color(0xFFF1E4F8))),
                TextSpan(text: 'DESK', style: TextStyle(color: kdGoldLight)),
              ],
            ),
          ),
          Text(kdIsAr() ? 'الدعم عن بعد' : 'Remote support',
              style: const TextStyle(fontSize: 11, color: kdLavender)),
        ]),
      ),
    ]),
  );
}

// One card: this device's ID and its one-time password, each with its own copy button.
Widget kdCopyIcon(String Function() text, {IconData icon = Icons.copy_rounded, String? tip, VoidCallback? onTap}) {
  return Tooltip(
    message: tip ?? (kdIsAr() ? 'نسخ' : 'Copy'),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap ??
          () {
            Clipboard.setData(ClipboardData(text: text().replaceAll(RegExp(r'\s'), '')));
            showToast(translate('Copied'));
          },
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF5A2A70)), borderRadius: BorderRadius.circular(8)),
        child: Icon(icon, size: 16, color: const Color(0xFFEFE9F2)),
      ),
    ),
  );
}

Widget kdIdRow(String label, ValueListenable<TextEditingValue> value, List<Widget> actions,
    {double size = 26, Color color = kdGoldLight}) {
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: const TextStyle(fontSize: 12, color: kdLavender)),
    const SizedBox(height: 4),
    Row(children: [
      Expanded(
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: value,
          builder: (context, v, _) => SelectableText(
            v.text.isEmpty ? '...' : v.text,
            maxLines: 1,
            style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: color, letterSpacing: 1),
          ),
        ),
      ),
      for (final w in actions) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: w),
    ]),
  ]);
}

Widget kdIdCard() {
  final id = gFFI.serverModel.serverId;
  final pw = gFFI.serverModel.serverPasswd;
  return Container(
    margin: const EdgeInsets.fromLTRB(20, 18, 20, 0),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: kdSideDeep,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFF4A1E60)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      kdIdRow(kdIsAr() ? 'معرّف هذا الجهاز' : 'This device ID', id, [
        kdCopyIcon(() => id.text, tip: kdIsAr() ? 'نسخ المعرّف' : 'Copy ID'),
      ]),
      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: Color(0xFF4A1E60))),
      kdIdRow(kdIsAr() ? 'كلمة السر المؤقتة' : 'One-time password', pw, [
        kdCopyIcon(() => pw.text, tip: kdIsAr() ? 'نسخ كلمة السر' : 'Copy password'),
        kdCopyIcon(() => '', icon: Icons.refresh_rounded, tip: kdIsAr() ? 'كلمة سر جديدة' : 'New password',
            onTap: () => bind.mainUpdateTemporaryPassword()),
      ], size: 20, color: const Color(0xFFEFE9F2)),
    ]),
  );
}

// What protects this device: three short lines in one quiet card.
Widget kdSafetyNote() {
  Widget line(IconData icon, String ar, String en) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: kdGoldLight),
          const SizedBox(width: 10),
          Expanded(
              child: Text(kdIsAr() ? ar : en,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFE6D3F0), height: 1.45))),
        ]),
      );
  return Container(
    margin: const EdgeInsets.fromLTRB(20, 14, 20, 0),
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    decoration: BoxDecoration(
      color: const Color(0x1AFFFFFF),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(kdIsAr() ? 'حماية هذا الجهاز' : 'How this device is protected',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kdLavender)),
      const SizedBox(height: 4),
      line(Icons.verified_user_outlined, 'لا يدخل أحد إلا بموافقتك أو بكلمة السر المؤقتة',
          'Nobody connects without your approval or the one-time password'),
      line(Icons.lock_outline_rounded, 'الاتصال مشفّر عبر خادم كيان الخاص', 'Encrypted through the KAYAN server'),
      line(Icons.power_settings_new_rounded, 'تستطيع إنهاء أي جلسة في أي وقت', 'You can end any session at any time'),
    ]),
  );
}

// Bottom of the side panel: connection status, language, settings.
Widget kdSideFooter({VoidCallback? onSettings}) {
  final isAr = kdIsAr();
  return Container(
    margin: const EdgeInsets.fromLTRB(20, 0, 20, 0),
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF5A2A70)))),
    child: Row(children: [
      Obx(() {
        final s = stateGlobal.svcStatus.value;
        final color = s == SvcStatus.ready
            ? const Color(0xFF0AAC23)
            : (s == SvcStatus.connecting ? const Color(0xFFFBB315) : const Color(0xFFDC3C3D));
        final text = s == SvcStatus.ready
            ? (isAr ? 'جاهز' : 'Ready')
            : (s == SvcStatus.connecting ? (isAr ? 'جارٍ الاتصال' : 'Connecting') : (isAr ? 'غير متصل' : 'Offline'));
        return Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12, color: Color(0xFFEFE9F2))),
        ]);
      }),
      const Spacer(),
      InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () async {
          final v = isAr ? 'en' : 'ar';
          await bind.mainSetLocalOption(key: kCommConfKeyLang, value: v);
          bind.mainChangeLanguage(lang: v);
          Get.updateLocale(kdLocale());
          reloadAllWindows();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(isAr ? 'English' : 'العربية', style: const TextStyle(fontSize: 12, color: kdLavender)),
        ),
      ),
      if (onSettings != null)
        IconButton(
          tooltip: translate('Settings'),
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          color: kdLavender,
          icon: const Icon(Icons.settings_outlined),
          onPressed: onSettings,
        ),
    ]),
  );
}

// the old status line of the incoming-only window; the side panel footer shows the status now
const bool kdLegacyStatus = false;

// A small outlined action under the connect box (file transfer...).
Widget kdQuickAction(IconData icon, String label, VoidCallback onTap) {
  return SizedBox(
    height: 34,
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF6B2A82),
        side: const BorderSide(color: Color(0xFFDDD3C8)),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 13)),
      onPressed: onTap,
    ),
  );
}

// Shown to the customer above Accept/Decline.
Widget kdAcceptNotice() {
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFFBF1DF),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFECC477)),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFB07F2E)),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          kdIsAr()
              ? 'يطلب فنّي كيان الدخول إلى جهازك. اقبل فقط إذا كنت تنتظر اتصالاً من دعم كيان، ويمكنك إنهاء الجلسة في أي وقت.'
              : 'A KAYAN technician asks to access this device. Accept only if you expect KAYAN support; you can end the session at any time.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF3A1D08), height: 1.5),
        ),
      ),
    ]),
  );
}

// ---------- customer window: the request in the middle of the screen, then a slim tab on the right edge ----------
final RxBool kdCmCollapsed = false.obs;
const double kdCmHandleW = 26;
const Size kdCmRequestSize = Size(440, 640);
const Size kdCmTabSize = Size(30, 150);
String _kdCmApplied = '';

bool kdCmHasPending() => gFFI.serverModel.clients.any((c) => !c.authorized && !c.disconnected);

bool kdCmChatOpen(double width) =>
    width > kConnectionManagerWindowSizeClosedChat.width + 1 && !kdCmHasPending();

String kdCmMode() => kdCmHasPending() ? 'request' : (kdCmCollapsed.value ? 'tab' : 'side');

Future<void> kdCmPlaceSize(Size size, bool center) async {
  window_size.PlatformWindow? w;
  try {
    w = await window_size.getWindowInfo();
  } catch (_) {}
  final screen = w?.screen;
  if (w == null || screen == null) {
    await windowManager.setSizeAlignment(size, center ? Alignment.center : Alignment.centerRight);
    return;
  }
  final s = size * w.scaleFactor;
  final f = screen.visibleFrame;
  final left = center ? f.left + (f.width - s.width) / 2 : f.right - s.width;
  final top = f.top + (f.height - s.height) / 2;
  await windowManager.setMinimumSize(const Size(1, 1));
  await windowManager.setBounds(Rect.fromLTWH(left, top, s.width, s.height), ignoreDevicePixelRatio: true);
}

Future<void> kdCmPlace([String? mode]) async {
  mode ??= kdCmMode();
  _kdCmApplied = mode;
  if (mode == 'request') {
    await kdCmPlaceSize(kdCmRequestSize, true);
  } else if (mode == 'tab') {
    await kdCmPlaceSize(kdCmTabSize, false);
  } else {
    final base = gFFI.chatModel.isShowCMSidePage
        ? kConnectionManagerWindowSizeOpenChat
        : kConnectionManagerWindowSizeClosedChat;
    await kdCmPlaceSize(Size(base.width + kdCmHandleW, base.height), false);
  }
}

void kdCmReconcile() {
  final mode = kdCmMode();
  if (mode == _kdCmApplied) return;
  _kdCmApplied = mode;
  WidgetsBinding.instance.addPostFrameCallback((_) => kdCmPlace(mode));
}

Widget kdCmHandle(bool collapsed) {
  return Tooltip(
    message: collapsed
        ? (kdIsAr() ? 'إظهار لوحة الجلسة' : 'Show session panel')
        : (kdIsAr() ? 'إخفاء لوحة الجلسة' : 'Hide session panel'),
    child: Material(
      color: kdSide,
      child: InkWell(
        onTap: () => kdCmCollapsed.value = !kdCmCollapsed.value,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6B2A82), kdSide]),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (collapsed)
              Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: const BoxDecoration(color: Color(0xFF3DDC84), shape: BoxShape.circle)),
            Icon(collapsed ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: kdGoldLight, size: 22),
            if (collapsed)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Text('KAYAN',
                      style: TextStyle(color: kdGoldLight, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 2)),
                ),
              ),
          ]),
        ),
      ),
    ),
  );
}

Widget kdCmFrame(Widget child) {
  return Obx(() {
    final pending = kdCmHasPending();
    final tab = kdCmCollapsed.value && !pending;
    kdCmReconcile();
    return Stack(fit: StackFit.expand, children: [
      Offstage(
        offstage: tab,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, textDirection: TextDirection.ltr, children: [
          SizedBox(width: pending ? 0 : kdCmHandleW, child: pending ? null : kdCmHandle(false)),
          Expanded(child: child),
        ]),
      ),
      if (tab) Positioned.fill(child: kdFadeIn(kdCmHandle(true), ms: 220)),
    ]);
  });
}

// Small "Connect" button on each device card.
Widget kdCardConnect(VoidCallback onTap) {
  return Padding(
    padding: const EdgeInsetsDirectional.only(end: 2),
    child: SizedBox(
      height: 26,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: kdPurple,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 26),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        onPressed: onTap,
        child: Text(kdIsAr() ? 'اتصال' : 'Connect', style: const TextStyle(fontSize: 12)),
      ),
    ),
  );
}

// A soft fade-in for parts that appear (accept notice, fold tab).
Widget kdFadeIn(Widget child, {int ms = 260}) {
  return TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: ms),
    curve: Curves.easeOut,
    builder: (context, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 8), child: c)),
    child: child,
  );
}

// Installer: one purple banner instead of the bare "Installation" title.
Widget kdInstallHeader() {
  return Container(
    margin: const EdgeInsets.only(bottom: 18),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [kdPurple, kdSide]),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(children: [
      Container(
        width: 48,
        height: 48,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Image.asset('assets/icon.png'),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kdIsAr() ? 'تثبيت كيان ديسك' : 'Install KAYAN DESK',
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
              kdIsAr()
                  ? 'الدعم عن بعد بأمان، وبموافقة صاحب الجهاز في كل جلسة.'
                  : 'Secure remote support, with the owner\'s approval for every session.',
              style: const TextStyle(color: kdLavender, fontSize: 12)),
        ]),
      ),
    ]),
  );
}

// Installer: path and shortcut options folded away; most people only press Install.
Widget kdAdvanced(List<Widget> children) {
  return Theme(
    data: ThemeData(dividerColor: Colors.transparent).copyWith(
      colorScheme: const ColorScheme.light(primary: kdPurple),
    ),
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text(kdIsAr() ? 'خيارات متقدمة' : 'Advanced options',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      children: children,
    ),
  );
}

// Technician's ready replies in the chat.
const List<String> kdQuickRepliesAr = [
  'السلام عليكم، معك دعم كيان.',
  'لحظة من فضلك، أعمل على جهازك الآن.',
  'من فضلك لا تحرّك الفأرة حتى أنتهي.',
  'انتهيت، شكراً لك. يمكنك إنهاء الجلسة.',
];
const List<String> kdQuickRepliesEn = [
  'Hello, this is KAYAN support.',
  'One moment please, I am working on your device.',
  'Please do not move the mouse until I finish.',
  'Done, thank you. You can end the session.',
];

Widget kdQuickReplies(TextEditingController ctrl) {
  final items = kdIsAr() ? kdQuickRepliesAr : kdQuickRepliesEn;
  return PopupMenuButton<String>(
    tooltip: kdIsAr() ? 'ردود جاهزة' : 'Ready replies',
    icon: const Icon(Icons.bolt_rounded, color: kdGold, size: 20),
    onSelected: (t) {
      ctrl.text = t;
      ctrl.selection = TextSelection.collapsed(offset: t.length);
    },
    itemBuilder: (context) => [for (final t in items) PopupMenuItem<String>(value: t, child: Text(t))],
  );
}
