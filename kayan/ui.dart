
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

// One card for this device's ID, with a visible copy button (RustDesk hid copying behind a double click).
Widget kdIdCard() {
  final ctrl = gFFI.serverModel.serverId;
  return Container(
    margin: const EdgeInsets.fromLTRB(20, 18, 20, 0),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(color: kdSideDeep, borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(kdIsAr() ? 'معرّف هذا الجهاز' : 'This device ID',
          style: const TextStyle(fontSize: 12, color: kdLavender)),
      const SizedBox(height: 6),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: ctrl,
        builder: (context, v, _) => SelectableText(
          v.text.isEmpty ? '...' : v.text,
          maxLines: 1,
          style: const TextStyle(
              fontSize: 24, fontWeight: FontWeight.w600, color: kdGoldLight, letterSpacing: 1),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFEFE9F2),
          side: const BorderSide(color: Color(0xFF5A2A70)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: const Icon(Icons.copy_rounded, size: 15),
        label: Text(kdIsAr() ? 'نسخ المعرّف' : 'Copy ID', style: const TextStyle(fontSize: 12)),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: ctrl.text.replaceAll(RegExp(r'\s'), '')));
          showToast(translate('Copied'));
        },
      ),
    ]),
  );
}

// The owner of the device accepts every session: one quiet line, no box.
Widget kdSafetyNote() {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.verified_user_outlined, size: 17, color: kdGoldLight),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          kdIsAr() ? 'لا تبدأ أي جلسة إلا بموافقة صاحب الجهاز' : 'No session starts without the owner\'s approval',
          style: const TextStyle(fontSize: 12, color: Color(0xFFE6D3F0), height: 1.5),
        ),
      ),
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
