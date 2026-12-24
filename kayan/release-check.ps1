# KAYAN DESK release gate. Checks one built installer before it may be published.
#   powershell -File kayan\release-check.ps1 -File <installer.exe> [-Publisher "CN=..."] [-Dev]
# Public release (default): every check must pass, including a valid Authenticode signature from -Publisher.
# -Dev: the same report, but an unsigned build is allowed and is labelled DEV BUILD - NOT FOR DISTRIBUTION.
# It never signs anything and holds no key.
param([Parameter(Mandatory)][string]$File, [string]$Publisher = '', [switch]$Dev)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$want = (Get-Content (Join-Path $PSScriptRoot 'VERSION') -Raw).Trim()
$fails = @(); $warns = @()
if ((Split-Path $File -Leaf) -match 'LAB') { 'RESULT: REFUSED - the laboratory edition is never published'; exit 1 }
$v = (Get-Item $File).VersionInfo
if ($v.ProductName -ne 'KAYAN DESK') { $fails += "ProductName is '$($v.ProductName)', expected 'KAYAN DESK'" }
if ($v.ProductVersion -ne $want) { $fails += "ProductVersion is '$($v.ProductVersion)', expected '$want'" }
if ($v.LegalCopyright -notmatch 'Purslane' -or $v.LegalCopyright -notmatch 'AGPL') { $fails += 'copyright line must keep the upstream holder and name AGPL-3.0' }
if (-not (Test-Path (Join-Path $root 'LICENCE'))) { $fails += 'LICENCE (AGPL-3.0) missing from the source tree' }
$sig = Get-AuthenticodeSignature $File
if ($sig.Status -ne 'Valid') { if ($Dev) { $warns += "not signed ($($sig.Status))" } else { $fails += "Authenticode signature is $($sig.Status)" } }
elseif ($Publisher -and $sig.SignerCertificate.Subject -notlike "*$Publisher*") { $fails += "signed by '$($sig.SignerCertificate.Subject)', expected '$Publisher'" }
elseif (-not $Publisher -and -not $Dev) { $fails += 'pass -Publisher to check who signed it' }
$hash = (Get-FileHash $File -Algorithm SHA256).Hash.ToLower()
$manifest = Join-Path (Split-Path $File) 'kayan-update.json'
if (Test-Path $manifest) { if ((Get-Content $manifest -Raw) -notmatch $hash) { $fails += 'sha256 is not the one in kayan-update.json' } } else { $warns += 'no kayan-update.json next to the file: update-package integrity not checked' }
"file:    $File"; "sha256:  $hash"; "product: $($v.ProductName) $($v.ProductVersion)  (file version $($v.FileVersion))"; "signed:  $($sig.Status)"
foreach ($w in $warns) { "WARN  $w" }
foreach ($f in $fails) { "FAIL  $f" }
if ($fails.Count) { 'RESULT: REFUSED - do not publish'; exit 1 }
if ($warns.Count -and $Dev) { 'RESULT: DEV BUILD - NOT FOR DISTRIBUTION'; exit 0 }
'RESULT: OK for release'; exit 0
