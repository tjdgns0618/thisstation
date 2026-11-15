import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/domain.dart';

BusStop stop(String id, int sequence, String direction) => BusStop(
  id: id,
  name: id,
  sequence: sequence,
  direction: direction,
  latitude: 35.1,
  longitude: 126.8,
  arsId: id,
);

void main() {
  test('회차 정류장은 도착 구간과 복귀 출발 구간에 같은 순번으로 포함된다', () {
    final source = [
      stop('A', 1, '회차 방면'),
      stop('회차', 2, '회차 방면'),
      stop('B', 3, '기점 방면'),
      stop('C', 4, '기점 방면'),
    ];
    final legs = journeyLegs(source);
    expect(legs.first.map((s) => s.id), ['A', '회차']);
    expect(legs.last.map((s) => s.id), ['회차', 'B', 'C']);
    expect(legs.last.map((s) => s.sequence), [2, 3, 4]);
    expect(legs.last.first.direction, '기점 방면');
    expect(source[1].direction, '회차 방면');
  });
  test('API가 회차 정류장을 반복하면 복귀 순번을 사용하고 중복 삽입하지 않는다', () {
    final legs = journeyLegs([
      stop('A', 1, '상행'),
      stop('회차', 2, '상행'),
      stop('회차', 3, '하행'),
      stop('B', 4, '하행'),
    ]);
    expect(legs.last.map((s) => s.sequence), [3, 4]);
    expect(legs.last.last.id, 'B');
  });
  test('환승은 개수 제한 없이 이어지고 저장 후에도 순서가 유지된다', () {
    BusRoute route(String id) =>
        BusRoute(id: id, name: id, start: '기점', end: '종점');
    Journey leg(String id) => Journey(
      route: route(id),
      stops: [stop('${id}a', 1, '종점'), stop('${id}b', 2, '종점')],
      demo: false,
    );
    var journey = leg('r0');
    for (var i = 1; i <= 6; i++) {
      journey = journey.withTransfer(leg('r$i'));
    }
    expect(journey.legs.map((l) => l.route.id), [
      for (var i = 0; i <= 6; i++) 'r$i',
    ]);
    expect(journey.legs.every((l) => !l.hasTransfers), isTrue);
    expect(journey.finalStop.id, 'r6b');
    final restored = Journey.fromJson(journey.toJson());
    expect(restored.key, journey.key);
    expect(restored.transfers.length, 6);
    expect(journey.withoutLastTransfer().legs.length, 6);
    expect(leg('x').key, 'x:1:2');
    expect(leg('x').toJson().containsKey('transfers'), isFalse);
  });
}
