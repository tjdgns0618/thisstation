$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $taskRoot 'android/key.properties'))) {
    throw 'android/key.properties 및 업로드 키를 먼저 복원해 주세요.'
}
$taskKeyLine = Get-Content -LiteralPath (Join-Path $taskRoot '.env.kakao') | Where-Object { $_ -match '^\s*KAKAO_NATIVE_APP_KEY\s*=' } | Select-Object -First 1
$taskKey = ($taskKeyLine -split '=', 2)[1].Trim().Trim('"').Trim("'")
if ($taskKey -notmatch '^[0-9a-fA-F]{32}$') { throw '카카오 네이티브 앱 키 설정을 확인해 주세요.' }
$taskConfig = Join-Path $taskRoot '.tools/kakao-build.json'
@{ KAKAO_NATIVE_APP_KEY = $taskKey } | ConvertTo-Json -Compress | Set-Content -LiteralPath $taskConfig -Encoding utf8
$env:ANDROID_HOME = Join-Path $taskRoot '.tools/android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-21.0.12.8-hotspot'
Push-Location $taskRoot
try {
    & './.tools/flutter/bin/flutter.bat' build appbundle --release "--dart-define-from-file=$taskConfig"
    if ($LASTEXITCODE -ne 0) { throw 'Play AAB 빌드 실패' }
    New-Item -ItemType Directory -Force artifacts | Out-Null
    Copy-Item build/app/outputs/bundle/release/app-release.aab artifacts/thisstation-play.aab -Force
    Write-Output (Join-Path $taskRoot 'artifacts/thisstation-play.aab')
} finally { Pop-Location }
