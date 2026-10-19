param(
    [Parameter(Mandatory = $true)][string]$NotesFile,
    [switch]$SkipBuild,
    [switch]$Publish
)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$taskNotesPath = (Resolve-Path -LiteralPath $NotesFile).Path
$taskRepo = 'tjdgns0618/thisstation-releases'
Push-Location $taskRoot
try {
    $taskVersionLine = Get-Content pubspec.yaml | Where-Object { $_ -match '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$' }
    if ($taskVersionLine -notmatch '^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') { throw 'pubspec 버전 형식은 1.0.1+2처럼 작성해 주세요.' }
    $taskVersion = $Matches[1]
    $taskBuild = [long]$Matches[2]
    $taskTag = "v$taskVersion+$taskBuild"
    if (-not $SkipBuild) { & (Join-Path $PSScriptRoot 'build-kakao.ps1') }
    $env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-21.0.12.8-hotspot'
    $taskApk = 'build/app/outputs/flutter-apk/app-debug.apk'
    $taskBadging = & '.tools/android-sdk/build-tools/36.0.0/aapt.exe' dump badging $taskApk
    if ($LASTEXITCODE -ne 0) { throw 'APK 정보를 읽지 못했습니다.' }
    $taskPackage = $taskBadging | Select-Object -First 1
    if ($taskPackage -notmatch "name='com.thisstation.this_station' versionCode='$taskBuild' versionName='$([regex]::Escape($taskVersion))'") { throw 'APK의 앱 ID 또는 버전이 pubspec과 다릅니다. 다시 빌드해 주세요.' }
    $taskSignature = & '.tools/android-sdk/build-tools/36.0.0/apksigner.bat' verify --print-certs $taskApk
    if ($LASTEXITCODE -ne 0) { throw 'APK 서명 검증에 실패했습니다.' }
    $taskCert = (Get-Content android/update-signing-sha256.txt -Raw).Trim()
    if (-not ($taskSignature -match "certificate SHA-256 digest: $taskCert$")) { throw '기존 배포와 서명이 다릅니다. 원래 서명 키를 복원해야 합니다.' }
    $taskLatestRaw = & gh api "repos/$taskRepo/releases/latest" 2>$null
    if ($LASTEXITCODE -eq 0) {
        $taskLatest = $taskLatestRaw | ConvertFrom-Json
        if ($taskLatest.tag_name -match '\+(\d+)$' -and [long]$Matches[1] -ge $taskBuild) { throw '기존 배포보다 큰 빌드 번호가 필요합니다.' }
    }
    Copy-Item -LiteralPath $taskApk -Destination artifacts/thisstation.apk -Force
    $taskHash = (Get-FileHash artifacts/thisstation.apk -Algorithm SHA256).Hash.ToLowerInvariant()
    & gh release create $taskTag artifacts/thisstation.apk --repo $taskRepo --draft --title "이번정류장 $taskVersion" --notes-file $taskNotesPath
    if ($LASTEXITCODE -ne 0) { throw '배포 초안 생성 또는 업로드에 실패했습니다.' }
    # Draft releases may not have a resolvable tag until publication.
    $taskReleaseRaw = & gh api "repos/$taskRepo/releases?per_page=100"
    if ($LASTEXITCODE -ne 0) { throw '업로드한 배포를 확인하지 못했습니다. 초안을 확인해 주세요.' }
    $taskRelease = $taskReleaseRaw | ConvertFrom-Json | Where-Object tag_name -eq $taskTag | Select-Object -First 1
    $taskAsset = $taskRelease.assets | Where-Object name -eq 'thisstation.apk'
    if ($taskAsset.digest -ne "sha256:$taskHash" -or $taskAsset.size -ne (Get-Item artifacts/thisstation.apk).Length) { throw 'GitHub 업로드 파일의 해시 또는 크기가 다릅니다. 초안을 공개하지 않습니다.' }
    if ($Publish) {
        & gh release edit $taskTag --repo $taskRepo --draft=false --latest
        if ($LASTEXITCODE -ne 0) { throw '초안 공개에 실패했습니다.' }
    }
    Write-Output "검증 완료: $taskTag (공개: $Publish)"
} finally { Pop-Location }
