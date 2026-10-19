import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/domain.dart';
import 'package:this_station/ride_status.dart';

void main() {
  test('상단 표시와 펼친 알림에 현재·다음·하차 정류장을 전달한다', () {
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: demoStops, demo: true),
    );
    final payload = rideStatusPayload(tracker);
    expect(payload['label'], '4');
    expect(payload['current'], '서울역');
    expect(payload['next'], '숭례문');
    expect(payload['target'], '광화문');
    expect(payload['demo'], isTrue);
    expect(payload['total'], 4);
    expect(payload['remainingPercent'], 100);
  });
  test('원형 게이지는 정류장 개수가 아닌 이동 거리 비율로 줄어들고 역행하지 않는다', () {
    final stops = [
      for (final (i, latitude) in [35.0, 35.001, 35.01].indexed)
        BusStop(
          id: '$i',
          name: '정류장$i',
          sequence: i + 1,
          direction: '종점',
          latitude: latitude,
          longitude: 127,
        ),
    ];
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: stops, demo: false),
    );
    final clock = DateTime(2026, 10, 19, 10);
    void fix(double lat, int second, {double accuracy = 5}) => tracker.update(
      latitude: lat,
      longitude: 127,
      accuracy: accuracy,
      timestamp: clock.add(Duration(seconds: second)),
      now: clock.add(Duration(seconds: second)),
    );
    fix(35.001, 1);
    fix(35.001, 2);
    expect(tracker.remaining, 1);
    expect(rideStatusPayload(tracker)['remainingPercent'], 90);
    fix(35.0055, 3);
    expect(rideStatusPayload(tracker)['remainingPercent'], 45);
    expect(tracker.warning, isNull);
    fix(35.004, 4);
    expect(rideStatusPayload(tracker)['remainingPercent'], 45);
    fix(35.01, 5, accuracy: 200);
    expect(rideStatusPayload(tracker)['remainingPercent'], 45);
    fix(35.01, 6);
    fix(35.01, 7);
    expect(tracker.arrived, isTrue);
    expect(rideStatusPayload(tracker)['remainingPercent'], 0);
    expect(rideStatusPayload(tracker)['remaining'], 0);
  });
  test('경로와 먼 GPS는 게이지를 진행시키지 않는다', () {
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: demoStops, demo: false),
    );
    final clock = DateTime(2026, 10, 19, 10);
    tracker.update(
      latitude: 37.50,
      longitude: 127.10,
      accuracy: 5,
      timestamp: clock,
      now: clock,
    );
    expect(rideStatusPayload(tracker)['remainingPercent'], 100);
  });
  test('정류장 좌표가 모두 같아도 유효한 게이지 값을 제공한다', () {
    final stops = [
      for (var i = 0; i < 2; i++)
        BusStop(
          id: '$i',
          name: '$i',
          sequence: i + 1,
          direction: '종점',
          latitude: 35,
          longitude: 127,
        ),
    ];
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: stops, demo: false),
    );
    expect(rideStatusPayload(tracker)['remainingPercent'], 100);
    expect(tracker.remainingDistanceRatio.isFinite, isTrue);
  });
  test('위치 지연 중에는 남은 정류장 대신 위치 확인을 표시한다', () {
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: demoStops, demo: true),
    );
    expect(rideStatusPayload(tracker, warning: '위치 수신 지연')['label'], '확인');
  });
}
