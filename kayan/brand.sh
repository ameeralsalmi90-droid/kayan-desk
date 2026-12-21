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
echo "KAYAN DESK branding applied"
