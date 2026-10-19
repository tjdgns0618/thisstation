# APK 업데이트 배포

소스는 비공개 `tjdgns0618/thisstation`에 유지하고, APK만 공개 `tjdgns0618/thisstation-releases`의 GitHub Releases에 배포합니다. 앱에 GitHub 토큰을 넣지 않습니다.

앱 실행 시 정식 최신 Release를 확인합니다. 오프라인·API 오류 때는 앱 사용을 방해하지 않습니다. 안내를 ‘나중에’로 닫거나 앱 정보에서 수동 확인할 수 있습니다. 다운로드에 동의하면 파일을 받고 SHA-256·크기·앱 ID·빌드 번호·기존 서명을 검사합니다. Android의 설치 출처 허용이 필요하면 설정을 열고, 복귀 후 설치 화면을 엽니다. 마지막 업데이트 확인은 사용자가 직접 누릅니다. 동의 전에는 다운로드나 설치를 시작하지 않습니다.

배포 규칙:

- `pubspec.yaml`의 버전과 빌드 번호를 모두 올립니다. 예: `1.0.2+3`.
- Release 태그는 `v1.0.2+3`, APK 이름은 `thisstation.apk`입니다. 초안·사전 배포·해시 없는 파일은 안내하지 않습니다.
- 변경 사항을 UTF-8 텍스트 파일에 적습니다.
- `./scripts/publish-android.ps1 -NotesFile ./artifacts/release-notes.txt`는 빌드·서명 검사 후 업로드한 초안의 GitHub SHA-256을 로컬 파일과 비교합니다.
- 검토 후 처음부터 `-Publish`로 실행하거나, 검증된 초안을 GitHub에서 공개하면 업데이트 대상으로 잡힙니다. 같은 태그를 다시 생성하지 말고 필요하면 초안을 GitHub에서 공개하세요.
- 커밋·푸시만으로 APK가 배포되지는 않습니다. 새 버전 빌드와 Release 발행이 필요합니다.

현재는 기존 설치본과 호환되는 개발용 서명으로 배포합니다. `android/update-signing-sha256.txt`는 기존 인증서의 공개 지문이며, 배포 스크립트는 다른 인증서의 APK 업로드를 막습니다. 현재 PC의 Android debug keystore를 안전하게 별도 백업하고, 다른 PC에서는 동일한 키를 복원해야 합니다. 키·비밀번호·`.env`는 Git이나 공개 배포 저장소에 올리지 않습니다. 서명을 바꾸면 기존 앱 위에 업데이트할 수 없습니다.

이 APK 방식은 직접 배포용입니다. 추후 Google Play 배포 시에는 별도 배포 구성을 만들고 해당 스토어의 앱 내 업데이트 방식을 사용합니다.

검증: Release 응답 파싱·버전 비교·잘못된 URL/해시/크기 거부·사용자 동의 전 다운로드 금지·다운로드 후 설치 호출·권한 안내를 자동 테스트합니다. 2026-10-19 Samsung SM-S938N에서 업데이트 기능이 포함된 빌드 1 테스트 설치본으로 공개 Release를 감지하고, 실제 다운로드·검증·설치 출처 허용·설치를 거쳐 1.0.1(빌드 2)로 변경되는 것을 확인했습니다. 최종 설치 확인은 사용자가 직접 진행했습니다.

참고: [GitHub Releases API](https://docs.github.com/en/rest/releases/releases), [Release asset digest](https://docs.github.com/en/rest/releases/assets), [Android 설치 허용](https://developer.android.com/reference/android/content/pm/PackageManager#canRequestPackageInstalls()), [FileProvider](https://developer.android.com/reference/androidx/core/content/FileProvider).
