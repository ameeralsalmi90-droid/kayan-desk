#!/usr/bin/env bash
# KAYAN DESK branding: run after checkout (with submodules), before the build.
# Our own relay server and its PUBLIC key (the private key never leaves the server).
set -euo pipefail
SERVER="189.105.54.64"
PUBKEY="Wlh8BdTAsII8Eu30Ku+7DCkwRXGo8NNLejpBi9541LU="
CFG=libs/hbb_common/src/config.rs
sed -i "s|pub const RENDEZVOUS_SERVERS: &\[&str\] = &\[\"rs-ny.rustdesk.com\"\];|pub const RENDEZVOUS_SERVERS: \&[\&str] = \&[\"$SERVER\"];|" "$CFG"
sed -i "s|pub const RS_PUB_KEY: &str = \".*\";|pub const RS_PUB_KEY: \&str = \"$PUBKEY\";|" "$CFG"
# a name of its own: its own settings folder (%AppData%\KayanDesk) and its own service, next to any RustDesk
sed -i 's|RwLock::new("RustDesk".to_owned())|RwLock::new("KayanDesk".to_owned())|' "$CFG"
sed -i 's|RwLock::new("com.carriez".to_owned())|RwLock::new("com.kayan".to_owned())|' "$CFG"
grep -n "RENDEZVOUS_SERVERS: \|RS_PUB_KEY: \|APP_NAME: RwLock\|ORG: RwLock" "$CFG"
grep -q "$SERVER" "$CFG" && grep -q "$PUBKEY" "$CFG" && grep -q '"KayanDesk"' "$CFG" || { echo "branding failed"; exit 1; }
RC=flutter/windows/runner/Runner.rc
sed -i 's|"CompanyName", "Purslane Tech Pte. Ltd."|"CompanyName", "KAYAN"|; s|"FileDescription", "RustDesk Remote Desktop"|"FileDescription", "KAYAN DESK"|; s|"ProductName", "RustDesk"|"ProductName", "KAYAN DESK"|; s|"LegalCopyright", "Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved."|"LegalCopyright", "KAYAN DESK, based on RustDesk (AGPL-3.0)"|' "$RC"
grep -n "CompanyName\|FileDescription\|ProductName" "$RC"
for f in res/icon.ico res/tray-icon.ico flutter/windows/runner/resources/app_icon.ico; do cp kayan/kayan.ico "$f"; done
# every session needs the customer's «Accept» click (no unattended entry by a password)
OV='pub static ref OVERWRITE_SETTINGS: RwLock<HashMap<String, String>> = Default::default();'
grep -qF "$OV" "$CFG" || { echo "OVERWRITE_SETTINGS line not found"; exit 1; }
sed -i 's|pub static ref OVERWRITE_SETTINGS: RwLock<HashMap<String, String>> = Default::default();|pub static ref OVERWRITE_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([("approve-mode".to_owned(), "click".to_owned())]));|' "$CFG"
grep -n "approve-mode" "$CFG"
# KAYAN DESK logo, icon and file names inside the program
cp kayan/logo.png flutter/assets/logo.png
cp kayan/icon.png flutter/assets/icon.png
cp kayan/icon.svg flutter/assets/icon.svg
sed -i 's|"InternalName", "rustdesk"|"InternalName", "KayanDesk"|; s|"OriginalFilename", "rustdesk.exe"|"OriginalFilename", "KayanDesk.exe"|' "$RC"
# KAYAN look: the same purple and gold as the other KAYAN systems (brand #4F1D63, #6B2A82; gold #D4A24C, #B07F2E)
find flutter/lib -name '*.dart' -print0 | xargs -0 sed -i -E \
  -e 's/0xFF0071FF/0xFF4F1D63/g; s/0x770071FF/0x774F1D63/g; s/0xAA0071FF/0xAA4F1D63/g' \
  -e 's/0xFF2C8CFF/0xFF6B2A82/g; s/0xFF00B6F0/0xFFB07F2E/g' \
  -e 's/Colors\.blue([^A-Za-z.[]|$)/Color(0xFF4F1D63)\1/g'
# dark theme: gold as the main color (purple is too dark on a dark background)
perl -0pi -e 's/ColorScheme\.dark\(\s*primary: Color\(0xFF4F1D63\)/ColorScheme.dark(\n      primary: Color(0xFFD4A24C)/' flutter/lib/common.dart
grep -n "ColorScheme.light\|ColorScheme.dark" -A1 flutter/lib/common.dart | head -6
! grep -rn "0xFF0071FF\|0xFF2C8CFF" flutter/lib --include=*.dart || { echo "old blue left"; exit 1; }
# Arabic by default (the user can still switch to English with one click)
sed -i 's|pub static ref DEFAULT_LOCAL_SETTINGS: RwLock<HashMap<String, String>> = Default::default();|pub static ref DEFAULT_LOCAL_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([("lang".to_owned(), "ar".to_owned())]));|' "$CFG"
grep -q '("lang".to_owned(), "ar".to_owned())' "$CFG" || { echo "Arabic default failed"; exit 1; }
cat kayan/lang.dart >> flutter/lib/common.dart
sed -i 's|^\(\s*\)supportedLocales: supportedLocales,|\1locale: kdLocale(),\n\1supportedLocales: supportedLocales,|' flutter/lib/main.dart
[ "$(grep -c 'locale: kdLocale(),' flutter/lib/main.dart)" = 2 ] || { echo "locale patch failed"; exit 1; }
perl -0pi -e 's/(        child: loadLogo\(\),(\r?\n)      \),\r?\n)/$1      Align(alignment: Alignment.center, child: kdLangToggle()),$2/' flutter/lib/desktop/pages/desktop_home_page.dart
grep -q 'kdLangToggle()' flutter/lib/desktop/pages/desktop_home_page.dart || { echo "toggle patch failed"; exit 1; }
# no "Powered by RustDesk" link and no "set up your own server" hint (our own server is built in)
sed -i 's|pub static ref BUILTIN_SETTINGS: RwLock<HashMap<String, String>> = Default::default();|pub static ref BUILTIN_SETTINGS: RwLock<HashMap<String, String>> = RwLock::new(HashMap::from([("hide-powered-by-me".to_owned(), "Y".to_owned())]));|' "$CFG"
grep -q '"hide-powered-by-me".to_owned()' "$CFG" || { echo "powered-by patch failed"; exit 1; }
sed -i 's|_svcIsUsingPublicServer.value),|false),|' flutter/lib/desktop/pages/connection_page.dart
grep -q 'stateGlobal.svcStatus.value == SvcStatus.ready &&' flutter/lib/desktop/pages/connection_page.dart && ! grep -q '_svcIsUsingPublicServer.value),' flutter/lib/desktop/pages/connection_page.dart || { echo "server hint patch failed"; exit 1; }
# IDs read the same in Arabic: group with a no-break space (one number run for the bidi algorithm, never reversed)
sed -i 's|newID += " \${id2.substring(i, i + 3)}";|newID += "\\u00A0\${id2.substring(i, i + 3)}";|' flutter/lib/common/formatter/id_formatter.dart
grep -qF 'newID += "\u00A0' flutter/lib/common/formatter/id_formatter.dart || { echo "id format patch failed"; exit 1; }
sed -i "s|  id = id.replaceAll(' ', '');|  id = id.replaceAll(RegExp(r'\\\\s'), '');|" flutter/lib/common.dart
sed -i 's|textEditingValue.text.replaceAll(" ", "")|textEditingValue.text.replaceAll(RegExp(r"\\s"), "")|' flutter/lib/desktop/pages/connection_page.dart flutter/lib/mobile/pages/connection_page.dart
! grep -q "  id = id.replaceAll(' ', '');" flutter/lib/common.dart && ! grep -q 'textEditingValue.text.replaceAll(" ", "")' flutter/lib/desktop/pages/connection_page.dart || { echo "id strip patch failed"; exit 1; }
echo "KAYAN DESK branding applied"
