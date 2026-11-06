# Google Play 내부 테스트 AAB

`./scripts/build-play.ps1`로 빌드합니다. 결과는 `artifacts/thisstation-play.aab`입니다.
현재 버전은 `pubspec.yaml`을 따릅니다. 다음 업로드부터 빌드 번호를 올려야 합니다.

앱 업데이트는 Google Play를 통해 배포합니다.
GitHub Releases 업데이트 확인·알림·APK 다운로드 및 설치 기능은 제거했습니다.
APK 설치 권한과 기존 GitHub Release 배포 스크립트도 제거했습니다.

릴리스 서명은 `android/key.properties`가 가리키는 업로드 키를 사용합니다.
현재 PC에서 생성한 `android/upload-keystore.jks`와 `android/key.properties`를
안전한 별도 장소에 함께 백업하세요. 두 파일은 Git에서 제외됩니다.
비밀번호가 들어 있는 key.properties를 공개하거나 AAB와 함께 배포하지 마세요.

Play Console의 내부 테스트 화면에 AAB를 올리고 Play App Signing을 설정합니다.
카카오 개발자 콘솔에는 **Play 앱 서명 인증서**의 SHA-1을 Base64로 변환한
Android 키 해시와 패키지 이름 `com.thisstation.this_station`을 등록해야 합니다.
업로드 인증서와 Play 앱 서명 인증서는 다를 수 있습니다.
Play 설치본에서 지도와 위치/하차 알림을 실제 기기로 확인하세요.
이 빌드는 기존 debug 서명 APK 위에 설치할 수 없을 수 있으며,
기존 앱 삭제 시 기기에 저장한 즐겨찾기가 사라집니다.
