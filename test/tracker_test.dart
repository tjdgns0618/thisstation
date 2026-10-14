import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/domain.dart';

void main() {
  late RideTracker tracker;
  final clock = DateTime(2026, 10, 13, 10);
  setUp(
    () => tracker = RideTracker(
      Journey(route: demoRoute, stops: demoStops, demo: true),
    ),
  );
  List<RideAlert> fix(int i, int second, {double accuracy = 5}) =>
      tracker.update(
        latitude: demoStops[i].latitude,
        longitude: demoStops[i].longitude,
        accuracy: accuracy,
        timestamp: clock.add(Duration(seconds: second)),
        now: clock.add(Duration(seconds: second)),
      );
  test('GPS 흔들림 한 번으로 진행하지 않고, 두 번 확인하면 전진한다', () {
    fix(1, 1);
    expect(tracker.currentIndex, 0);
    fix(1, 2);
    expect(tracker.currentIndex, 1);
    fix(0, 3);
    fix(0, 4);
    expect(tracker.currentIndex, 1);
  });
  test('하차 준비와 도착 알림을 각각 한 번만 보낸다', () {
    fix(2, 1);
    expect(fix(2, 2), [RideAlert.prepare]);
    expect(fix(2, 3), isEmpty);
    fix(4, 4);
    expect(fix(4, 5), [RideAlert.arrival]);
    expect(tracker.arrived, isTrue);
    expect(tracker.remaining, 0);
    expect(fix(4, 6), isEmpty);
  });
  test('정확도가 낮은 GPS로 진행하거나 알림을 보내지 않는다', () {
    fix(4, 1, accuracy: 200);
    fix(4, 2, accuracy: 200);
    expect(tracker.currentIndex, 0);
    expect(tracker.warning, isNotNull);
    expect(tracker.arrived, isFalse);
  });
  test('오래된 위치와 중복 위치를 확정 근거로 쓰지 않는다', () {
    tracker.update(
      latitude: demoStops[4].latitude,
      longitude: demoStops[4].longitude,
      accuracy: 5,
      timestamp: clock,
      now: clock.add(const Duration(minutes: 2)),
    );
    expect(tracker.lastFix, isNull);
    fix(2, 1);
    fix(2, 1);
    expect(tracker.currentIndex, 0);
  });
  test('경로 밖의 위치로 정류장을 건너뛰지 않는다', () {
    for (var i = 1; i < 3; i++) {
      tracker.update(
        latitude: 37.50,
        longitude: 127.10,
        accuracy: 5,
        timestamp: clock.add(Duration(seconds: i)),
        now: clock.add(Duration(seconds: i)),
      );
    }
    expect(tracker.currentIndex, 0);
    expect(tracker.warning, isNotNull);
  });
  test('즐겨찾기 저장에 경로와 정류장 순서가 보존된다', () {
    final journey = Journey(route: demoRoute, stops: demoStops, demo: true);
    final restored = Journey.fromJson(journey.toJson());
    expect(restored.key, journey.key);
    expect(restored.stops.last.name, '광화문');
  });
}
