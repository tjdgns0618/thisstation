# iPhone / cloud build

The unsigned iOS release build passed on Codemagic on 2026-10-14 (Flutter 3.47.7, Mac mini M2, build 6acf041c546ce6236cee6255). Xcode generated Runner.app (55.9 MB), and analysis and all 15 Flutter tests passed. Physical iPhone map authentication, background GPS, notifications and signing remain unverified. Windows cannot compile or sign this app. The app supports iOS 15+ in its project settings. Seoul/Gwangju routes, GPS alighting notifications and Kakao native maps are shared with Android. iOS Live Activities / Dynamic Island are not implemented.

## Before the first build

1. Add iOS bundle ID `com.thisstation.thisStation` to the same native app key in Kakao Developers. Enable Kakao Maps for the app.
2. Upload the project to your GitHub repository. Do not upload `.env*`, `.tools`, build output or device screenshots from `artifacts`.
3. Connect that repository in Codemagic and select configuration from `codemagic.yaml`.
4. Create environment group `kakao` and add `KAKAO_NATIVE_APP_KEY` as a secure environment variable.
5. Run `ios-validate`. This compiles without signing, so its `.app` is not installable on a normal iPhone. Fix any Xcode/CocoaPods/SDK diagnostics from this first cloud run.

## Install using TestFlight

1. Enroll in Apple Developer Program and create the app in App Store Connect with the bundle ID above.
2. Add an App Store Connect API integration in Codemagic named `thisstation-apple`. Keep the private API key in Codemagic, never in the repository or chat.
3. Configure automatic signing, then run `ios-signed` to generate an IPA. Use a monotonically increasing build number for each upload.
4. Upload the IPA to App Store Connect with an approved publishing workflow. The supplied workflow only creates artifacts; it does not automatically publish.
5. After processing, add TestFlight testers. External testing may require beta review.

## Device checks

- Map authentication, pan/zoom, current location and stop selection in both cities.
- Location and notification permissions, including denial and disabling device location.
- Start navigation while foregrounded; lock the screen and verify continuing location delivery and audible destination notifications.
- End navigation and confirm the background location indicator stops.
- Test adjacent stops, direction changes, weak GPS and loss of network.
- Force quitting terminates guidance; demonstrate this limitation to testers.

Sources: https://docs.codemagic.io/yaml-quick-start/building-a-flutter-app/ and https://apis.map.kakao.com/ios_v2/docs/getting-started/basics/02_auth/
