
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

// Shown in place of the password box: with KAYAN DESK the owner of the device accepts every session.
Widget kdSafetyNote() {
  return Container(
    margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(color: kdSideDeep, borderRadius: BorderRadius.circular(10)),
    child: Row(children: [
      const Icon(Icons.verified_user_outlined, size: 18, color: kdGoldLight),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          kdIsAr() ? 'لا تبدأ أي جلسة إلا بموافقة صاحب الجهاز' : 'No session starts without the owner\'s approval',
          style: const TextStyle(fontSize: 12, color: Color(0xFFE6D3F0), height: 1.4),
        ),
      ),
    ]),
  );
}
