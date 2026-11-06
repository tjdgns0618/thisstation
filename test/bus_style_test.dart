import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/bus_style.dart';
import 'package:this_station/domain.dart';
import 'package:this_station/repository.dart';

BusRoute route(String id, String type, {String name = '7016'}) =>
    BusRoute(id: id, name: name, type: type, start: '기점', end: '종점');

void main() {
  test('같은 숫자 코드도 서울·광주 색상표를 구분한다', () {
    final seoul = busAppearance(route('100100001', '3'));
    final gwangju = busAppearance(route('gj:1', '3'));
    expect(seoul.label, '간선');
    expect(gwangju.label, '지선');
    expect(seoul.color, isNot(gwangju.color));
    expect(
      busAppearance(route('gj:2', '2')).foreground,
      const Color(0xFF172B29),
    );
    expect(busAppearance(route('100100002', '4')).color, gwangju.color);
  });
  test('TAGO는 문자 유형을 사용하고 분류 불명 노선은 중립색으로 유지한다', () {
    expect(busAppearance(route('tago:31010:1', '직행좌석버스')).label, '광역');
    expect(busAppearance(route('tago:31010:2', '')).label, '버스');
    expect(busAppearance(route('tago:31010:3', '3')).label, '버스');
    expect(busAppearance(route('100000008', '8')).label, '경기');
  });
  test('광주 개편 직행은 빨강이며 간선·지선과 구분한다', () {
    final direct = busAppearance(route('gj:239', '8', name: '1001'));
    expect(direct.label, '직행');
    expect(direct.color, const Color(0xFFD33E36));
    expect(busAppearance(route('gj:2', '2', name: '01')).label, '간선');
    expect(busAppearance(route('gj:2', '2')).color, const Color(0xFFF6C543));
  });
  test('모든 표시 팔레트는 배지 글자의 대비를 확보한다', () {
    for (final candidate in [
      for (final t in ['1', '2', '3', '4', '5', '6', '7', '8', '15', 'unknown'])
        route('1001', t),
      for (final t in ['1', '2', '3', '4', '5', '6', '8']) route('gj:1', t),
      for (final t in ['광역급행버스', '농어촌(일반)버스', '급행버스']) route('tago:31010:1', t),
    ]) {
      final style = busAppearance(candidate);
      final a = style.color.computeLuminance();
      final b = style.foreground.computeLuminance();
      final contrast = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
      expect(contrast, greaterThanOrEqualTo(4.5), reason: style.label);
    }
  });
  testWidgets('같은 노선의 방향별 경유 정보는 정류장 배지에서 중복 표시하지 않는다', (tester) async {
    final bus = route('1001', '4');
    final place = StopPlace(demoStops.first);
    place.boardings.addAll([
      StopBoarding(bus, demoStops.first),
      StopBoarding(bus, demoStops[1]),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: StopRouteBadges(place))),
    );
    expect(find.text('7016'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
