import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:this_station/app_update.dart';

Map<String, dynamic> release({int build = 3}) => {
  'tag_name': 'v1.0.2+$build',
  'draft': false,
  'prerelease': false,
  'body': '정류장 검색을 개선했습니다.',
  'assets': [
    <String, dynamic>{
      'name': 'thisstation.apk',
      'state': 'uploaded',
      'size': 1024,
      'browser_download_url':
          'https://github.com/$releaseRepository/releases/download/v1.0.2%2B$build/thisstation.apk',
      'digest': 'sha256:${List.filled(64, 'a').join()}',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () => messenger.setMockMethodCallHandler(AppUpdateService.channel, null),
  );

  test('정식 공개 Release의 빌드 번호를 비교하고 같은 버전과 구버전은 무시한다', () {
    expect(AppRelease.parse(release(), 2)?.build, 3);
    expect(AppRelease.parse(release(), 3), isNull);
    expect(AppRelease.parse(release(), 4), isNull);
    expect(AppRelease.parse({...release(), 'draft': true}, 2), isNull);
    expect(AppRelease.parse({...release(), 'prerelease': true}, 2), isNull);
    expect(AppRelease.parse({...release(), 'tag_name': 'v1.0.2'}, 2), isNull);
  });
  test('다른 사이트의 APK 주소·누락된 해시·초과 크기를 거부한다', () {
    for (final change in [
      {'browser_download_url': 'https://example.com/file.apk'},
      {'digest': null},
      {'size': 400 * 1024 * 1024},
      {'state': 'new'},
    ]) {
      final data = release();
      (data['assets'] as List)[0].addAll(change);
      expect(AppRelease.parse(data, 2), isNull);
    }
  });
  test('실제 설치 버전을 읽고 공개 최신 Release를 인증 토큰 없이 조회한다', () async {
    messenger.setMockMethodCallHandler(
      AppUpdateService.channel,
      (_) async => {'versionCode': 2, 'versionName': '1.0.1'},
    );
    final service = AppUpdateService(
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.github.com/repos/$releaseRepository/releases/latest',
        );
        expect(
          request.headers.keys.any((k) => k.toLowerCase() == 'authorization'),
          isFalse,
        );
        return http.Response.bytes(utf8.encode(jsonEncode(release())), 200);
      }),
    );
    addTearDown(service.dispose);
    expect((await service.check())?.notes, '정류장 검색을 개선했습니다.');
  });
  testWidgets('안내를 나중에 닫으면 다운로드하지 않는다', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(AppUpdateService.channel, (call) async {
      calls.add(call.method);
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  AppUpdateDialog(release: AppRelease.parse(release(), 2)!),
            ),
            child: const Text('확인'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });
  test('아직 Release가 없으면 안내하지 않고 API 오류는 구분한다', () async {
    messenger.setMockMethodCallHandler(
      AppUpdateService.channel,
      (_) async => {'versionCode': 2},
    );
    final empty = AppUpdateService(
      client: MockClient((_) async => http.Response('', 404)),
    );
    final limited = AppUpdateService(
      client: MockClient((_) async => http.Response('', 403)),
    );
    addTearDown(empty.dispose);
    addTearDown(limited.dispose);
    expect(await empty.check(), isNull);
    await expectLater(limited.check(), throwsException);
  });
  testWidgets('파일 검증에 실패하면 설치를 호출하지 않고 재시도할 수 있다', (tester) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(AppUpdateService.channel, (call) async {
      calls.add(call.method);
      throw PlatformException(
        code: 'UPDATE_DOWNLOAD',
        message: '파일 검증에 실패했습니다.',
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateDialog(release: AppRelease.parse(release(), 2)!),
      ),
    );
    await tester.tap(find.text('업데이트'));
    await tester.pumpAndSettle();
    expect(calls, ['download']);
    expect(find.text('파일 검증에 실패했습니다.'), findsOneWidget);
    await tester.tap(find.text('업데이트'));
    await tester.pumpAndSettle();
    expect(calls, ['download', 'download']);
  });
  testWidgets('동의 후 다운로드한 파일만 설치하고 권한 안내를 표시한다', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(AppUpdateService.channel, (call) async {
      calls.add(call);
      return call.method == 'download' ? '/cache/updates/3.apk' : 'permission';
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdateDialog(release: AppRelease.parse(release(), 2)!),
      ),
    );
    await tester.tap(find.text('업데이트'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['download', 'install']);
    expect(calls.last.arguments['path'], '/cache/updates/3.apk');
    expect(find.textContaining('이 출처의 앱 설치 허용'), findsOneWidget);
  });
}
