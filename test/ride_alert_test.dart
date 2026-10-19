import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:this_station/domain.dart';
import 'package:this_station/ride_alert.dart';
import 'package:this_station/ride_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('정류장 알림은 짧은 진동, 하차 알림은 강조 채널과 긴 진동을 요청한다', () async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final notifications = <MethodCall>[];
    final haptics = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      notifications.add(call);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      haptics.add(call);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final service = RideServices();
    await service.alert(
      RideAlert.stop,
      '광화문',
      currentStop: '숭례문',
      remaining: 3,
    );
    expect(notifications.single.arguments['title'], contains('숭례문'));
    expect(
      notifications.single.arguments['platformSpecifics']['channelId'],
      'stop_progress_v1',
    );
    expect(haptics, isEmpty);
    await service.alert(
      RideAlert.arrival,
      '광화문',
      currentStop: '서울신문사',
      remaining: 1,
    );
    final urgent = notifications.last.arguments['platformSpecifics'];
    expect(urgent['channelId'], 'alighting_v2');
    expect(urgent['enableVibration'], isTrue);
    expect(urgent['vibrationPattern'], [0, 600, 200, 600, 200, 900]);
    expect(urgent['playSound'], isTrue);
    expect(urgent['onlyAlertOnce'], isFalse);
    expect(haptics.single.method, 'HapticFeedback.vibrate');
  });
  test('매 정류장 알림에는 현재 정류장·목적지·남은 수가 포함된다', () {
    final message = rideAlertMessage(
      RideAlert.stop,
      '광화문',
      currentStop: '숭례문',
      remaining: 3,
    );
    expect(message.title, contains('숭례문 도착'));
    expect(message.body, contains('광화문까지 3개'));
    expect(message.urgent, isFalse);
  });
  test('하차 사전 알림과 최종 도착은 강조 진동 대상으로 구분한다', () {
    final early = rideAlertMessage(
      RideAlert.arrival,
      '광화문',
      currentStop: '서울신문사',
      remaining: 1,
    );
    expect(early.title, contains('미리 내릴 준비'));
    expect(early.body, contains('서울신문사'));
    expect(early.urgent, isTrue);
    final end = rideAlertMessage(
      RideAlert.stop,
      '광화문',
      currentStop: '광화문',
      remaining: 0,
    );
    expect(end.title, contains('하차 정류장입니다'));
    expect(end.urgent, isTrue);
    expect(end.body, isNot(contains('남았어요')));
  });
}
