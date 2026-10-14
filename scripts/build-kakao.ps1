param([switch]$Install)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$taskKeyLine = Get-Content -LiteralPath (Join-Path $taskRoot '.env.kakao') | Where-Object { $_ -match '^\s*KAKAO_NATIVE_APP_KEY\s*=' } | Select-Object -First 1
$taskKey = ($taskKeyLine -split '=', 2)[1].Trim().Trim('"').Trim("'")
if ($taskKey -notmatch '^[0-9a-fA-F]{32}$') { throw '카카오 네이티브 앱 키 설정을 확인해 주세요.' }
$taskConfig = Join-Path $taskRoot '.tools\kakao-build.json'
@{KAKAO_NATIVE_APP_KEY=$taskKey} | ConvertTo-Json -Compress | Set-Content -LiteralPath $taskConfig -Encoding utf8
$env:ANDROID_HOME = Join-Path $taskRoot '.tools\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-21.0.12.8-hotspot'
Push-Location $taskRoot
try {
    & '.\.tools\flutter\bin\flutter.bat' build apk --debug --target-platform android-arm64 --no-pub "--dart-define-from-file=$taskConfig"
    if ($LASTEXITCODE -ne 0) { throw '앱 빌드 실패' }
    if ($Install) {
        & '.\.tools\android-sdk\platform-tools\adb.exe' install -r 'build/app/outputs/flutter-apk/app-debug.apk'
        if ($LASTEXITCODE -ne 0) { throw '앱 설치 실패' }
    }
} finally { Pop-Location }
