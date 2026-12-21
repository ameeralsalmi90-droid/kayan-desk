
// KAYAN DESK: Arabic by default, one-click switch between Arabic and English.
Locale kdLocale() {
  final l = bind.mainGetLocalOption(key: kCommConfKeyLang);
  return l == 'en' ? const Locale('en', 'US') : const Locale('ar');
}

Widget kdLangToggle() {
  final isAr = bind.mainGetLocalOption(key: kCommConfKeyLang) != 'en';
  return TextButton.icon(
    icon: const Icon(Icons.translate, size: 16),
    label: Text(isAr ? 'English' : 'العربية'),
    onPressed: () async {
      final v = isAr ? 'en' : 'ar';
      await bind.mainSetLocalOption(key: kCommConfKeyLang, value: v);
      bind.mainChangeLanguage(lang: v);
      // GetMaterialApp reads `locale` only once: tell it, so the direction flips now
      Get.updateLocale(kdLocale());
      reloadAllWindows();
    },
  );
}
