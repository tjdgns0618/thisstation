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
  test('정류장 진행 알림은 도착 확인 후 한 번만 발생한다', () {
    expect(fix(1, 1), isEmpty);
    expect(fix(1, 2), [RideAlert.stop]);
    expect(fix(1, 3), isEmpty);
    expect(fix(1, 4), isEmpty);
    expect(tracker.remaining, 3);
  });
  test('목적지가 멀어도 직전 정류장에서는 미리 알리고 실제 도착과 구분한다', () {
    final stops = [
      for (var i = 0; i < 5; i++)
        BusStop(
          id: '$i',
          name: '정류장$i',
          sequence: i + 1,
          direction: '종점',
          latitude: 35 + i * .01,
          longitude: 127,
        ),
    ];
    final ride = RideTracker(
      Journey(route: demoRoute, stops: stops, demo: false),
    );
    List<RideAlert> at(int index, int second) => ride.update(
      latitude: stops[index].latitude,
      longitude: 127,
      accuracy: 5,
      timestamp: clock.add(Duration(seconds: second)),
      now: clock.add(Duration(seconds: second)),
    );
    at(3, 1);
    expect(at(3, 2), contains(RideAlert.arrival));
    expect(ride.approaching, isTrue);
    expect(ride.arrived, isFalse);
    expect(ride.remaining, 1);
    expect(at(3, 3), isEmpty);
    at(4, 4);
    expect(at(4, 5), [RideAlert.stop]);
    expect(ride.arrived, isTrue);
  });
  test('정류장 사이에서도 목적지 350m 이내의 유효한 GPS 두 번으로 미리 알린다', () {
    final stops = [
      for (var i = 0; i < 3; i++)
        BusStop(
          id: '$i',
          name: '정류장$i',
          sequence: i + 1,
          direction: '종점',
          latitude: 35 + i * .01,
          longitude: 127,
        ),
    ];
    final ride = RideTracker(
      Journey(route: demoRoute, stops: stops, demo: false),
    );
    List<RideAlert> near(int second, {double accuracy = 5}) => ride.update(
      latitude: 35.0173,
      longitude: 127,
      accuracy: accuracy,
      timestamp: clock.add(Duration(seconds: second)),
      now: clock.add(Duration(seconds: second)),
    );
    expect(near(1), isEmpty);
    expect(near(2, accuracy: 200), isEmpty);
    expect(near(3), isEmpty);
    expect(near(4), [RideAlert.arrival]);
    expect(ride.currentIndex, 0);
    expect(ride.arrived, isFalse);
    expect(near(5), isEmpty);
  });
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
    expect(fix(2, 2), [RideAlert.stop, RideAlert.prepare]);
    expect(fix(2, 3), isEmpty);
    fix(4, 4);
    expect(fix(4, 5), [RideAlert.stop, RideAlert.arrival]);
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
