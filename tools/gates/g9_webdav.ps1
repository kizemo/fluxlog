[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$HelperDir = Join-Path $RepoRoot 'tools\gates\g9webdav'
$WorkDir = Join-Path $HelperDir '_work'
$DartExe = 'F:\soft\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe'
$GateName = 'G9'

function Out-Line {
  param([string]$Text)
  Write-Output $Text
}

function Test-Ps1Format {
  param([string]$Path, [string]$Gate)
  $bytes = [IO.File]::ReadAllBytes($Path)
  $ascii = 0
  foreach ($b in $bytes) {
    if ($b -gt 127) { $ascii = $ascii + 1 }
  }
  $bom = 0
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    $bom = 1
  }
  $loneLf = 0
  for ($i = 0; $i -lt $bytes.Length; $i++) {
    if ($bytes[$i] -eq 10) {
      if ($i -eq 0 -or $bytes[$i - 1] -ne 13) { $loneLf = $loneLf + 1 }
    }
  }
  [Console]::Out.WriteLine('PS1_FILE_BYTES=' + $bytes.Length)
  [Console]::Out.WriteLine('PS1_ASCII_VIOLATIONS=' + $ascii)
  [Console]::Out.WriteLine('PS1_CRLF_VIOLATIONS=' + $loneLf)
  [Console]::Out.WriteLine('PS1_BOM=' + $bom)
  if ($ascii -gt 0 -or $loneLf -gt 0 -or $bom -gt 0) { return $false }
  return $true
}

Out-Line ('[' + $GateName + '] webdav transport: fixture-backed contract for device identity, atomic upload, pairing, idempotency, ciphertext hygiene, error taxonomy, offline resilience')

$selfPath = $PSCommandPath
if ([string]::IsNullOrEmpty($selfPath)) { $selfPath = $MyInvocation.MyCommand.Path }
$selfOk = Test-Ps1Format -Path $selfPath -Gate $GateName
if (-not $selfOk) {
  Out-Line ($GateName + '_FATAL=PS1_FORMAT')
  Out-Line ($GateName + '_VIOLATIONS=1')
  Out-Line ($GateName + '_VERDICT=FAIL')
  exit 1
}

if (-not (Test-Path -LiteralPath $DartExe)) {
  Out-Line ($GateName + '_FATAL=DART_NOT_FOUND')
  Out-Line ($GateName + '_VIOLATIONS=1')
  Out-Line ($GateName + '_VERDICT=FAIL')
  exit 1
}

$helper = Join-Path $HelperDir 'g9_webdav.dart'
if (-not (Test-Path -LiteralPath $helper)) {
  Out-Line ($GateName + '_FATAL=HELPER_NOT_FOUND')
  Out-Line ($GateName + '_VIOLATIONS=1')
  Out-Line ($GateName + '_VERDICT=FAIL')
  exit 1
}

New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'

Push-Location $RepoRoot
try {
  $raw = & $DartExe run $helper $WorkDir 2>&1 | Out-String -Width 400
  $rc = $LASTEXITCODE
} finally {
  Pop-Location
}

$lines = $raw -split "`r?`n"
foreach ($line in $lines) {
  if ($line.Trim().Length -gt 0) { Out-Line $line.TrimEnd() }
}

$countLine = $lines | Where-Object { $_ -match ('^' + $GateName + '_VIOLATION_COUNT=\d+$') } | Select-Object -Last 1
$fatalLine = $lines | Where-Object { $_ -match ('^' + $GateName + '_DART_FATAL=') } | Select-Object -Last 1

$count = 0
if (-not [string]::IsNullOrEmpty($fatalLine)) {
  $count = 1
  Out-Line ($GateName + '_FATAL=DART_HELPER_FATAL')
} elseif ([string]::IsNullOrEmpty($countLine)) {
  $count = 1
  Out-Line ($GateName + '_FATAL=VIOLATION_COUNT_MISSING')
} else {
  $count = [int]($countLine -replace ('^' + $GateName + '_VIOLATION_COUNT='), '')
}

if ($rc -ne 0 -and $rc -ne 1) {
  $count = 1
  Out-Line ($GateName + '_FATAL=DART_EXIT_CODE=' + $rc)
} elseif ($rc -ne 0 -and $count -eq 0) {
  $count = 1
  Out-Line ($GateName + '_FATAL=EXIT_CODE_CONTRADICTS_COUNT')
} elseif ($rc -eq 0 -and $count -gt 0) {
  Out-Line ($GateName + '_WARN=EXIT_ZERO_WITH_VIOLATIONS')
}

Out-Line ($GateName + '_VIOLATIONS=' + $count)
if ($count -eq 0) {
  Out-Line ($GateName + '_VERDICT=PASS')
  exit 0
}
Out-Line ($GateName + '_VERDICT=FAIL')
exit 1
