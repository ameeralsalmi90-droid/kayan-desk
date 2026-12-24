param([switch]$Register)
# KAYAN DESK silent update. Runs as SYSTEM every 6 hours (scheduled task "KAYAN DESK Update",
# created by the installer). Installs a newer version only when its signature verifies with the
# KAYAN public key below and its SHA-256 matches. ASCII only (Windows PowerShell 5.1).
$ErrorActionPreference = 'Stop'
if ($Register) {
  # Called by the installer: (re)create the task. Runs on battery, catches up after the PC was off,
  # and a random delay of up to 30 minutes spreads branch downloads.
  $me = $MyInvocation.MyCommand.Path
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $me + '"')
  $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10) -RepetitionInterval (New-TimeSpan -Hours 6) -RandomDelay (New-TimeSpan -Minutes 30)
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1) -MultipleInstances IgnoreNew
  $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  Register-ScheduledTask -TaskName 'KAYAN DESK Update' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
  return
}
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
# SYSTEM's own profile folder: ordinary users cannot create or change anything there
$work = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'KayanDeskUpdate'
$log = Join-Path $work 'update.log'
# Read by the program, which then says that the update waits for the session. Never a reason to fail.
$waits = Join-Path $dir 'kayan-update-waits.txt'
function Set-KdWaits([string]$v) {
  try { if ($v) { Set-Content -Path $waits -Value $v -Encoding ASCII } elseif (Test-Path $waits) { Remove-Item $waits -Force } } catch { }
}
New-Item -ItemType Directory -Force $work | Out-Null
function Write-KdLog([string]$m) { Add-Content -Path $log -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $m) }
# A remote session (either direction) must not be cut by an update: a connection window is open, or a
# KayanDesk process talks to something other than the KAYAN server's sign-in ports and the web.
function Test-KdSession {
  $p = @(Get-CimInstance Win32_Process -Filter "Name='KayanDesk.exe'" -ErrorAction SilentlyContinue)
  if (-not $p) { return $false }
  if ($p | Where-Object { $_.CommandLine -match '\s--cm(\s|$)' }) { return $true }
  $ids = @($p | ForEach-Object { [int]$_.ProcessId })
  $idle = 80, 443, 21114, 21115, 21116, 21118
  return [bool](Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Where-Object {
    $ids -contains [int]$_.OwningProcess -and $idle -notcontains [int]$_.RemotePort -and $_.RemoteAddress -notmatch '^(127\.|::1$)' })
}
try {
  if ((Test-Path $log) -and (Get-Item $log).Length -gt 1MB) { Remove-Item $log -Force }
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $base = 'https://github.com/ameeralsalmi90-droid/kayan-desk/releases/latest/download'
  $edition = if (Test-Path (Join-Path $dir 'kayan-client.flag')) { 'client' } else { 'tech' }
  $current = (Get-Content (Join-Path $dir 'kayan-version.txt') -Raw).Trim()
  $dl = Join-Path $work 'update'
  $pend = Join-Path $work 'pending.txt'
  # Result of the previous update: the installer stops this task while it runs, so the outcome is
  # written here, on the next run, by the newly installed version.
  if (Test-Path $pend) {
    $want = (Get-Content $pend -Raw).Trim()
    $task = [bool](Get-ScheduledTask -TaskName 'KAYAN DESK Update' -ErrorAction SilentlyContinue)
    if ($want -eq $current) { Write-KdLog "installed $current, task ok: $task" } else { Write-KdLog "update to $want did not complete (still $current)" }
    Remove-Item $pend -Force
  }
  # Old installers and helper files are never needed again once a run starts
  if (Test-Path $dl) { Get-ChildItem $dl -File | Remove-Item -Force -ErrorAction SilentlyContinue }
  Remove-Item (Join-Path $work 'finish.ps1') -Force -ErrorAction SilentlyContinue
  $m = Invoke-RestMethod -Uri "$base/latest.json" -UseBasicParsing -TimeoutSec 60
  if (-not ([version]$m.version -gt [version]$current)) { Set-KdWaits ''; return }
  $e = $m.$edition
  if ($e.file -notmatch '^[A-Za-z0-9._-]+\.exe$') { throw "bad file name" }
  $payload = 'kayan-desk|' + $m.version + '|' + $edition + '|' + $e.file + '|' + $e.sha256.ToLower()
  $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
  $rsa.PersistKeyInCsp = $false
  $rsa.FromXmlString('<RSAKeyValue><Modulus>k/5dWIbXPKuuuRl3c1p3J+nuo9htOib7uTJtlVjShqSL3E27vATougeQ5yD0vb1+g90BUT/K5ppENDxzbZvNwr6iYk9bVCMt/s8W38bF5QCfvClOPCaXsLSqU97qsAupH2ApCUCo+Kktii/ktWYjDQUO0jqT+W7rFG4DgCGQ/Jw3mXOSph4mGMhPPVy4HpZNBUahYayrMI4YzDweaYCBuSktKdbQnFX6Jp96iIjOyDLkpvPW/WxjcKi+hhYS1MeNcYnGiGJu2JPO2so8u5e0tL2ji6tfNc8mjJWp5CBIm/vrZP7QhOXooCadR7DYrLKaeRFZmkRavNiHH1cN4A9pVVK+MuXd4BrxC89pLHPWb/YT6OtnMdyQYtDW5RVbwOmOIMKK8yGsxyNwwZy3G2nsuJPf/l03J4B2G4ix3DCdql4uFLnG5cC0qfsit499BkbSMLUbaqp6QTbDFO0XM9Z2+xE6mMmzoAj5wIY2ZysHSC4WU+K2Z8PSRxoV796qYg+D</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>')
  $ok = $rsa.VerifyData([Text.Encoding]::UTF8.GetBytes($payload), 'SHA256', [Convert]::FromBase64String($e.sig))
  if (-not $ok) { throw "signature check failed for $($m.version)" }
  New-Item -ItemType Directory -Force $dl | Out-Null
  $exe = Join-Path $dl $e.file
  Invoke-WebRequest -Uri "$base/$($e.file)" -OutFile $exe -UseBasicParsing -TimeoutSec 900
  $hash = (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower()
  if ($hash -ne $e.sha256.ToLower()) { Remove-Item $exe -Force; throw "sha256 mismatch for $($e.file)" }
  # Wait for the session to end (40 minutes at most, then the next run). After a day the update goes in anyway.
  $held = Join-Path $work 'held.txt'
  if (Test-KdSession) {
    Set-KdWaits $m.version
    if (-not (Test-Path $held)) { Set-Content -Path $held -Value $m.version -Encoding ASCII; Write-KdLog "$($m.version) waits: a session is open" }
    $until = (Get-Date).AddMinutes(40)
    while ((Get-Date) -lt $until -and (Test-KdSession)) { Start-Sleep -Seconds 30 }
    if ((Test-KdSession) -and (Get-Item $held).CreationTime -gt (Get-Date).AddHours(-24)) { return }
  }
  Remove-Item $held -Force -ErrorAction SilentlyContinue
  Set-KdWaits ''
  Write-KdLog "updating $current -> $($m.version) ($edition)"
  Set-Content -Path $pend -Value $m.version -Encoding ASCII
  # The installer replaces the program and recreates this task (which stops this run); it is not waited for
  Start-Process -FilePath $exe -ArgumentList '--silent-install' -WindowStyle Hidden
} catch {
  Write-KdLog ("error: " + $_.Exception.Message)
}
