param([string]$Edition = 'full')
$ErrorActionPreference = 'Continue'
$out = "$PWD\out"; New-Item -ItemType Directory -Force $out | Out-Null
Add-Type -AssemblyName Accessibility, System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public class W {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,int d,UIntPtr e);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int c);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint f);
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(P2 p);
  [StructLayout(LayoutKind.Sequential)] public struct P2 { public int X,Y; }
  // is this point really ours, or does another window cover it?
  public static bool Ours(IntPtr h,int x,int y){ var p=new P2(); p.X=x; p.Y=y; return GetAncestor(WindowFromPoint(p),2)==h; }
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h,IntPtr a,int x,int y,int w,int t,uint f);
  public delegate bool P(IntPtr h,IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(P p,IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
  // the biggest visible window of these processes: the program also owns tiny hidden helper windows
  public static IntPtr Biggest(int[] ids){ IntPtr best=IntPtr.Zero; long size=40000; EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); R r;
    if(Array.IndexOf(ids,(int)p)>=0&&IsWindowVisible(h)&&GetWindowRect(h,out r)){ long a=(long)(r.Ri-r.L)*(r.B-r.T); if(a>size){size=a;best=h;} } return true; },IntPtr.Zero); return best; }
  [StructLayout(LayoutKind.Sequential)] public struct R { public int L,T,Ri,B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out R r);
}
'@
Add-Type -ReferencedAssemblies Accessibility @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using Accessibility;
public class El { public string name; public string type; public int x,y,w,t; }
public class A {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h,uint id,ref Guid g,[MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible a,int s,int n,[Out,MarshalAs(UnmanagedType.LPArray,SizeParamIndex=2)] object[] c,out int got);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p,IntPtr a,string c,string t);
  static void Add(List<El> l,IAccessible a,object id){ try{ int x,y,w,t; a.accLocation(out x,out y,out w,out t,id); string n=null; try{n=a.get_accName(id);}catch{} string v=null; try{v=a.get_accValue(id);}catch{}
    object r=null; try{r=a.get_accRole(id);}catch{} l.Add(new El{name=(n??"")+(string.IsNullOrEmpty(v)?"":" "+v),type="role "+r,x=x,y=y,w=w,t=t}); }catch{} }
  static void Walk(List<El> l,IAccessible a,int d){ if(d>60||l.Count>3000)return; Add(l,a,0); int c; try{c=a.accChildCount;}catch{return;} if(c<=0)return;
    var k=new object[c]; int g; if(AccessibleChildren(a,0,c,k,out g)<0)return; for(int i=0;i<g;i++){ var s=k[i] as IAccessible; if(s!=null)Walk(l,s,d+1); else if(k[i] is int)Add(l,a,k[i]); } }
  public static string Info="";
  public static List<El> Read(IntPtr top){ var l=new List<El>(); var h=FindWindowEx(top,IntPtr.Zero,"FLUTTERVIEW",null); if(h==IntPtr.Zero)h=top;
    var g=new Guid("618736e0-3c3d-11cf-810c-00aa00389b71"); object o; int hr=AccessibleObjectFromWindow(h,0xFFFFFFFC,ref g,out o); Info="view "+h+" hr "+hr+" "+(o is IAccessible); if(o is IAccessible)Walk(l,(IAccessible)o,0); return l; }
}
'@
$script:n = 0; $script:rows = @()
function Note($step, $ok, $info = '') {
  $script:rows += [pscustomobject]@{ step = $step; ok = $ok; info = $info }
  Write-Host ("{0} {1} {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $step, $info)
}
function Shot($name) {
  $script:n++
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $r = New-Object W+R
  if ($script:h -and [W]::GetWindowRect($script:h, [ref]$r) -and ($r.Ri - $r.L) -gt 100 -and -not [W]::IsIconic($script:h)) {
    $x = [Math]::Max(0, $r.L); $y = [Math]::Max(0, $r.T)
    $w = [Math]::Min($b.Width, $r.Ri) - $x; $t = [Math]::Min($b.Height, $r.B) - $y
  } else { $x = 0; $y = 0; $w = $b.Width; $t = $b.Height }
  $bmp = New-Object Drawing.Bitmap $w, $t; $g = [Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size); $bmp.Save(("{0}\{1:00}-{2}.png" -f $out, $script:n, $name)); $g.Dispose(); $bmp.Dispose()
}
function Els {
  foreach ($e in [A]::Read($script:h)) { [pscustomobject]@{ name = $e.name; type = $e.type; r = [pscustomobject]@{ X = $e.x; Y = $e.y; Width = $e.w; Height = $e.t } } }
}
function Dump($name) { Els | ForEach-Object { "{0} | {1} | {2}" -f $_.type, ($_.name -replace "\s+", ' '), $_.r } | Out-File "$out\tree-$name.txt" -Encoding utf8 }
function Find($rx, $wait = 6) {
  $t = [DateTime]::Now.AddSeconds($wait)
  do {
    $m = @(Els | Where-Object { $_.name -match $rx -and $_.r.Width -gt 3 } | Sort-Object { $_.r.Width * $_.r.Height })
    if ($m.Count) { return $m[0] }
    Start-Sleep -Milliseconds 400
  } while ([DateTime]::Now -lt $t)
}
function ClickAt($x, $y) { [void][W]::SetCursorPos([int]$x, [int]$y); Start-Sleep -Milliseconds 120; [W]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 60; [W]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
function Click($rx, $step, $shot = '', $pause = 1200, [switch]$Big) {
  $e = Find $rx
  if ($e -and $Big) { $e = @(Els | Where-Object { $_.name -match $rx } | Sort-Object { -$_.r.Width * $_.r.Height })[0] }
  if (-not $e) { Note $step $false "not found: $rx"; Dump "miss-$($script:n)"; Shot "miss"; return $false }
  if (-not [W]::Ours($script:h, [int]($e.r.X + $e.r.Width / 2), [int]($e.r.Y + $e.r.Height / 2))) { Note $step $false 'covered by another window'; Shot 'covered'; return $false }
  ClickAt ($e.r.X + $e.r.Width / 2) ($e.r.Y + $e.r.Height / 2); Start-Sleep -Milliseconds $pause
  Note $step $true; if ($shot) { Shot $shot }; return $true
}
# the globe has no name of its own in the accessibility tree: it sits just left of the gear
function Globe($step) {
  $g = Find '^(الإعدادات|Settings|إغلاق الإعدادات|Close settings)$'
  if (-not $g) { Note $step $false 'no gear'; Shot 'miss'; return }
  $ar = [bool](Find '^هذا الجهاز$|^الاتصال$' 1); $x = if ($ar) { $g.r.X - 21 } else { $g.r.X + $g.r.Width + 21 }
  ClickAt $x ($g.r.Y + $g.r.Height / 2); Start-Sleep 1; Note $step ([bool](Find 'English' 3)); Dump 'language'
}
function Wheel($d) { $q = New-Object W+R; [void][W]::GetWindowRect($script:h, [ref]$q); [void][W]::SetCursorPos([int](($q.L + $q.Ri) / 2), [int](($q.T + $q.B) / 2)); 1..12 | ForEach-Object { [W]::mouse_event(0x800, 0, 0, $d, [UIntPtr]::Zero); Start-Sleep -Milliseconds 80 }; Start-Sleep 1 }
function Expect($rx, $step) { Note $step ([bool](Find $rx 5)) $rx }
function Gone($rx, $step) { Start-Sleep -Milliseconds 600; Note $step (-not (Find $rx 1)) $rx }
Add-Type @'
using System; using System.Runtime.InteropServices;
public class KB { [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra); [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type); }
'@
# like a real keyboard: SendKeys leaves out the scan codes that Flutter reads
function Press([int[]]$vk) {
  foreach ($v in $vk) { [KB]::keybd_event($v, [KB]::MapVirtualKey($v, 0), $(if ($v -eq 0x2E) { 1 } else { 0 }), [UIntPtr]::Zero); Start-Sleep -Milliseconds 60 }
  [array]::Reverse($vk)
  foreach ($v in $vk) { [KB]::keybd_event($v, [KB]::MapVirtualKey($v, 0), $(if ($v -eq 0x2E) { 3 } else { 2 }), [UIntPtr]::Zero); Start-Sleep -Milliseconds 60 }
  Start-Sleep -Milliseconds 700
}
function Keys($k) { [System.Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 700 }

try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { Write-Host $_ }
$app = 'KayanDesk'
function Svc { Get-CimInstance Win32_Service | Where-Object { $_.PathName -match 'Kayan' -and $_.State -eq 'Running' } }
function Procs($t) { Write-Host "  -- $t"; Get-CimInstance Win32_Process | Where-Object { $_.Name -match 'kayan' } | ForEach-Object { Write-Host "  $($_.ProcessId) s$($_.SessionId) $($_.Name) | $($_.ExecutablePath) | $($_.CommandLine)" } }
if ($Edition -like 'client-upgrade*') {
  # what customers have today: the published 1.0.8, then the new one over it, the way the silent update does it
  Start-Process (Get-ChildItem old -Filter '*.exe' | Select-Object -First 1).FullName '--silent-install'; Start-Sleep 45
  Note 'published 1.0.8 customer edition: service running (for information)' $true "running: $([bool](Svc))"
  Get-ChildItem "$env:ProgramFiles\KayanDesk" -Filter '*.exe' | ForEach-Object { Write-Host "  1.0.8 file: $($_.Name)" }
  Shot 'client-1.0.8'; $script:n = 1; Procs 'after 1.0.8'
  Note '1.0.8 update task present' ([bool](Get-ScheduledTask -TaskName 'KAYAN DESK Update' -ErrorAction SilentlyContinue))
  if ($Edition -eq 'client-upgrade-closed') { Keys '{ENTER}'; Start-Sleep 5; Shot 'dialog-closed'; Procs 'after closing the message' }
}
$pkg = Get-ChildItem pkg -Filter $(if ($Edition -like 'client*') { 'KAYAN-DESK-Client-*.exe' } else { 'KAYAN-DESK-1*.exe' }) | Select-Object -First 1
$t0 = Get-Date
if ($Edition -eq 'client-upgrade') {
  # the silent update task runs the installer as SYSTEM
  $null = Register-ScheduledTask -TaskName 'live-upgrade' -Action (New-ScheduledTaskAction -Execute $pkg.FullName -Argument '--silent-install') -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest)
  Start-ScheduledTask 'live-upgrade'
} else { Start-Process $pkg.FullName '--silent-install' }
$exe = $null
while (((Get-Date) - $t0).TotalSeconds -lt 60 -and -not $exe) {
  Start-Sleep 3
  $s = Get-CimInstance Win32_Service | Where-Object { $_.PathName -match 'Kayan' -and $_.State -eq 'Running' }
  if ($s) { $exe = ([regex]::Match($s.PathName, '[A-Z]:\\.*?\.exe')).Value }
}
Note 'install: service running' ([bool]$exe) "$exe after $([int]((Get-Date) - $t0).TotalSeconds) s"
if (-not $exe) {
  Shot 'install'; Procs 'after the failed install'; Get-CimInstance Win32_Service | Where-Object PathName -match 'ayan' | Out-String | Write-Host
  Get-ChildItem "$env:ProgramFiles\KayanDesk" | Out-String | Write-Host; exit 1
}
Start-Sleep 8
$dir = Split-Path $exe
Note 'install: version' ((Get-Content "$dir\kayan-version.txt" -Raw).Trim() -eq '1.0.11')
Note 'install: no leftover client exe' (-not (Test-Path "$dir\KayanDeskClient.exe"))
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut("$env:PUBLIC\Desktop\KayanDesk.lnk").TargetPath
Note 'install: desktop shortcut opens a real file' ($lnk -and (Test-Path $lnk)) "$lnk"
Note 'install: update task present' ([bool](Get-ScheduledTask -TaskName 'KAYAN DESK Update' -ErrorAction SilentlyContinue))
Note 'install: edition flag right' ((Test-Path "$dir\kayan-client.flag") -eq ($Edition -like 'client*'))
Get-Process 'KayanDesk*' -ErrorAction SilentlyContinue | Where-Object SessionId -ne 0 | Stop-Process -Force
Start-Sleep 2
if ($Edition -eq 'full') {
  # made-up devices so the lists are not empty
  $cfg = "$env:APPDATA\$app\config"; New-Item -ItemType Directory -Force "$cfg\peers" | Out-Null
  $i = 0
  foreach ($d in 'BRANCH-01', 'BRANCH-02', 'BRANCH-03', 'STORE-SERVER', 'CASHIER-01') {
    $i++; [IO.File]::WriteAllText("$cfg\peers\10000000$i.toml", "password = []`n[options]`n[ui_flutter]`n[info]`nusername = 'demo'`nhostname = '$d'`nplatform = 'Windows'`n[transfer]`nwrite_jobs = []`nread_jobs = []`n")
  }
}
Start-Process $exe
$t0 = Get-Date; $script:h = $null
while (((Get-Date) - $t0).TotalSeconds -lt 60 -and -not $script:h) {
  Start-Sleep -Milliseconds 300
  $ids = [int[]]@(Get-Process 'KayanDesk*' -ErrorAction SilentlyContinue | ForEach-Object Id)
  if ($ids.Count) { $m = [W]::Biggest($ids); if ($m -ne [IntPtr]::Zero) { $script:h = $m } }
}
Note 'window opened' ([bool]$script:h) "$([Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)) s"
if (-not $script:h) { Shot 'nowindow'; exit 1 }
[void][W]::SetForegroundWindow($script:h); Start-Sleep 8
$g = [W]::Biggest([int[]]@(Get-Process 'KayanDesk*' | ForEach-Object Id)); if ($g -ne [IntPtr]::Zero) { $script:h = $g }
$r = New-Object W+R; [void][W]::GetWindowRect($script:h, [ref]$r)
Note 'window size' $true "$($r.Ri - $r.L) x $($r.B - $r.T)"
$null = @(Els); Start-Sleep 3; Write-Host ([A]::Info)   # the first question turns the program's accessibility tree on
Shot 'home'; Dump 'home'
if (@(Els | Where-Object name).Count -lt 8) { Note 'the test can read the program' $false; Start-Sleep 5; Dump 'home2'; if (@(Els | Where-Object name).Count -lt 8) { Shot 'unreadable'; exit 1 } }

if ($Edition -eq 'full') {
  Expect 'هذا الجهاز' 'home: this device card'
  Expect 'جاهز' 'home: ready status'
  $null = Click '^مشاهدة فقط' 'mode: view only' 'mode-view'
  $null = Click '^نقل الملفات' 'mode: files' 'mode-files'
  $null = Click '^تحكم عن بعد' 'mode: control' 'mode-control'
  $null = Click '^اتصال$' 'connect with an empty ID only focuses the field' 'connect-empty' -Big
  Note 'no session window opened' ([W]::Biggest([int[]]@(Get-Process 'KayanDesk*' | ForEach-Object Id)) -eq $script:h -and @(Get-Process KayanDesk).Count -le 4) "$(@(Get-Process KayanDesk).Count) processes"
  $null = Click 'المزيد من طرق الاتصال' 'connect menu opens' 'connect-menu'; Keys '{ESC}'
  $null = Click '^إظهار كلمة المرور' 'show password' '' 800
  Expect 'إخفاء كلمة المرور' 'password can be hidden again'
  $null = Click '^إخفاء كلمة المرور' 'hide password'
  $null = Click '^نسخ المعرّف' 'copy ID'
  $clip = [System.Windows.Forms.Clipboard]::GetText(); Note 'clipboard holds an ID' ($clip -match '^\d{6,}$') "length $($clip.Length)"
  $null = Click '^لصق المعرّف' 'paste ID' 'paste'
  $field = { (@(Els | Where-Object { $_.type -eq 'role 42' }) | Sort-Object { $_.r.Y } | Select-Object -First 1).name }
  Note 'the field holds the pasted ID' ((& $field) -match '\d') (& $field)
  Press 0x11, 0x41; Shot 'select-all'; Press 0x2E; Note 'select all and Delete empties the field' (-not ((& $field) -match '\d')) (& $field); Shot 'after-delete'
  if ((& $field) -match '\d') { Keys '{BACKSPACE}'; Note 'Backspace' (-not ((& $field) -match '\d')) (& $field)
    Keys '123'; Press 0x11, 0x41; Press 0x2E; Note 'select all after typing' (-not ((& $field) -match '\d')) (& $field); Shot 'select-all-typed' }
  $null = Click '^كلمة مرور جديدة' 'new password'
  $null = Click 'طلب دعم كيان' 'support dialog' 'support'; Keys '{ESC}'
  $q = New-Object W+R; [void][W]::GetWindowRect($script:h, [ref]$q); ClickAt ($q.Ri - 90) ($q.B - 26); Start-Sleep 1; Shot 'protection'
  Expect 'لا يدخل أحد إلا' 'protection dialog text'; Keys '{ESC}'
  Gone 'لا يدخل أحد إلا' 'protection dialog closes with Esc'
  $null = Click '^الجلسات الأخيرة' 'tab: recent' 'recent'; Expect 'BRANCH-01' 'recent list shows devices'
  $null = Click '^بطاقات' 'view: cards' 'cards'
  $null = Click '^قائمة' 'view: list' 'list'
  $null = Click 'بحث عن جهاز' 'search field'
  Keys 'server'; Start-Sleep 1; Shot 'search'; Expect 'STORE-SERVER' 'search finds the device'; Gone 'BRANCH-01.*demo@' 'search hides the others'
  Keys '^a{DEL}'; Keys '{ESC}'
  $null = Click '^المفضلة' 'tab: favourites' 'favourites'
  $null = Click '^دفتر العناوين' 'tab: address book' 'addressbook'
  $null = Click '^أجهزتي' 'nav: my devices' 'mydevices'
  $null = Click '^غرفة المتابعة' 'nav: monitoring' 'monitoring'
  $null = Click '^الاتصال$' 'nav: connect'
  $null = Click '^الإعدادات' 'settings open' 'settings-general'; Dump 'settings'
  $null = Click '^غامق' 'dark mode' 'settings-dark'
  foreach ($s in @('الأمان', 'security'), @('الشاشة', 'display'), @('الحساب', 'account'), @('حول', 'about')) { $null = Click "^$($s[0])$" "settings: $($s[1])" "settings-$($s[1])" }
  $null = Click '^إغلاق الإعدادات' 'settings close' 'home-dark'
  $null = Click '^أجهزتي' 'dark: my devices' 'mydevices-dark'; $null = Click '^الاتصال$' 'nav: connect'
  Globe 'language menu'; Shot 'language'
  $null = Click '^English' 'switch to English' 'home-english-dark' 2500; Expect 'This device' 'English texts'
  $null = Click '^Settings' 'English settings' 'settings-english'
  $null = Click '^Light' 'light mode' 'settings-light'
  $null = Click '^Maximize' 'maximize in settings' 'settings-max' 1800
  $null = Click 'Previous home design' 'previous home design on' 'classic-on'
  $null = Click '^Home$' 'former design: home' 'former-home' 2500; Dump 'former'
  Gone '^View only' 'the former design has no mode tiles'
  $null = Click '^Settings$' 'former design: settings' 'former-settings' 2000
  $null = Click 'Previous home design' 'previous home design off' 'back-to-new' 2000
  $null = Click '^Close settings' 'settings close again' 'home-english'; Expect '^View only' 'the new design is back'
  $null = Click '^Restore' 'restore window' '' 1800
  Globe 'language menu (English)'; $null = Click 'العربية' 'switch to Arabic' 'home-arabic' 2500
  foreach ($z in @(800, 600), @(1300, 800)) { [void][W]::SetWindowPos($script:h, [IntPtr]::Zero, 40, 40, $z[0], $z[1], 0x14); Start-Sleep 2; Shot "size-$($z[0])x$($z[1])" }
  $null = Click '^تكبير' 'maximize' 'maximized' 1800
  $null = Click '^استعادة' 'restore'
  $null = Click '^إغلاق$' 'close to tray' '' 2500
  Note 'after close: window hidden, program still running' ((-not [W]::IsWindowVisible($script:h)) -and [bool](Get-Process $app -ErrorAction SilentlyContinue))
  Start-Process $exe; Start-Sleep 4
  Note 'opens again from the shortcut' ([W]::Biggest([int[]]@(Get-Process 'KayanDesk*' | ForEach-Object Id)) -ne [IntPtr]::Zero); Shot 'reopened'
} else {
  Expect '\d{3}.\d{3}' 'client: shows the ID'
  Note 'client: no connect button' (-not (Find '^اتصال$' 1))
  Start-Sleep 3; Shot 'client-later'
}
$all = Get-Process $app -ErrorAction SilentlyContinue
Note 'program alive at the end' ([bool]$all) "memory $([int](($all | Measure-Object WorkingSet64 -Sum).Sum / 1MB)) MB in $(@($all).Count) processes"
$bad = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error', 'Windows Error Reporting' } -ErrorAction SilentlyContinue | Where-Object Message -match 'Kayan'
Note 'no crash recorded by Windows' (-not $bad) "$($bad.Count)"
Get-ChildItem "$env:APPDATA\$app\log" -Recurse -Filter *.log -ErrorAction SilentlyContinue | Get-Content | Select-String 'ERROR|panic' | Select-Object -Last 40 | Out-File "$out\errors.txt" -Encoding utf8
$script:rows | ConvertTo-Json | Out-File "$out\result.json" -Encoding utf8
$f = @($script:rows | Where-Object { -not $_.ok }).Count
Write-Host "== $(@($script:rows).Count - $f) passed, $f failed"
if ($f) { exit 1 }
