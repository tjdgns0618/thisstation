param(
    [string]$DeviceId = '',
    [string]$ApiBaseUrl = ''
)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$taskSdk = Join-Path $taskRoot '.tools\android-sdk'
$taskFlutter = Join-Path $taskRoot '.tools\flutter\bin\flutter.bat'
if (Test-Path -LiteralPath $taskSdk) {
    $env:ANDROID_HOME = $taskSdk
    $env:ANDROID_SDK_ROOT = $taskSdk
}
if (-not (Test-Path -LiteralPath $taskFlutter)) {
    $taskFlutter = (Get-Command flutter -ErrorAction Stop).Source
}
if (-not $env:JAVA_HOME) {
    $taskJava = (Get-Command java -ErrorAction Stop).Source
    $env:JAVA_HOME = Split-Path -Parent (Split-Path -Parent $taskJava)
}
$taskArguments = @('run')
if ($DeviceId) { $taskArguments += @('-d', $DeviceId) }
if ($ApiBaseUrl) {
    $taskAdb = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
    if ($ApiBaseUrl -eq 'http://127.0.0.1:8787' -and (Test-Path -LiteralPath $taskAdb)) {
        $taskAdbArguments = @()
        if ($DeviceId) { $taskAdbArguments += @('-s', $DeviceId) }
        & $taskAdb @taskAdbArguments reverse tcp:8787 tcp:8787
        if ($LASTEXITCODE -ne 0) { throw '개발 서버 포트 연결에 실패했습니다.' }
    }
    $taskArguments += "--dart-define=BUS_API_BASE_URL=$ApiBaseUrl"
}
Push-Location $taskRoot
try {
    & $taskFlutter @taskArguments
    if ($LASTEXITCODE -ne 0) { throw 'Flutter 실행에 실패했습니다.' }
} finally { Pop-Location }
