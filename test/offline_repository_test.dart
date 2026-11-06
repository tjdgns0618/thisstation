import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/repository.dart';
import 'package:this_station/domain.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('개편 전 광주 즐겨찾기는 재사용된 노선 ID로 복원하지 않는다', () async {
    final old = Journey(
      route: const BusRoute(
        id: 'gj:2',
        name: '순환01A',
        type: '1',
        start: '기점',
        end: '종점',
      ),
      stops: demoStops,
      demo: false,
    );
    SharedPreferences.setMockInitialValues({
      'journeys.v1': [jsonEncode(old.toJson())],
    });
    expect(await FavoriteStore().load(), isEmpty);
  });
  test('예전에 저장한 체험 경로는 자주 가는 길에 다시 표시하지 않는다', () async {
    final old = Journey(route: demoRoute, stops: demoStops, demo: true);
    SharedPreferences.setMockInitialValues({
      'journeys.v1': [jsonEncode(old.toJson())],
    });
    expect(await FavoriteStore().load(), isEmpty);
    expect(
      (await SharedPreferences.getInstance()).getStringList('journeys.v1'),
      hasLength(1),
    );
  });
  test('광주 회차 정류장은 지도와 검색에서 복귀 방향 탑승을 제공한다', () async {
    final repository = BusRepository('')..region = BusRegion.gwangju;
    addTearDown(repository.dispose);
    final route = (await repository.search('1001')).first;
    final stops = await repository.stops(route.id);
    final boundary = stops.indexWhere(
      (s) => s.direction != stops.first.direction,
    );
    expect(boundary, greaterThan(0));
    final turn = stops[boundary - 1];
    final places = await repository.searchStops(turn.name);
    final place = places.firstWhere((p) => p.stop.id == turn.id);
    final boarding = place.boardings.firstWhere(
      (b) => b.route.id == route.id && b.stop.sequence == turn.sequence,
    );
    expect(boarding.stop.direction, stops[boundary].direction);
    expect(boarding.stop.id, turn.id);
  });
  test('정류장 이름·번호 검색은 방향별 정류장을 유지하고 선택한 지역을 따른다', () async {
    final repository = BusRepository('');
    addTearDown(repository.dispose);
    expect(await repository.searchStops('  '), isEmpty);
    final places = await repository.searchStops('서울역 버스환승센터');
    expect(places.length, greaterThan(1));
    expect(places.map((p) => p.stop.id).toSet().length, places.length);
    expect(places.every((p) => p.stop.name.contains('서울역버스환승센터')), isTrue);
    final numbered = await repository.searchStops(places.first.stop.arsId);
    expect(numbered.first.stop.arsId, places.first.stop.arsId);
    expect(numbered.first.boardings, isNotEmpty);
    repository.region = BusRegion.gwangju;
    expect(await repository.searchStops('서울역버스환승센터'), isEmpty);
    final gwangju = await repository.searchStops('무등산국립공원');
    expect(gwangju, isNotEmpty);
    expect(gwangju.every((p) => p.stop.id.startsWith('gj:')), isTrue);
  });
  test('미지원 지역 즐겨찾기는 화면에서 숨기고 저장 원본은 유지한다', () async {
    final saved = Journey(
      route: const BusRoute(
        id: 'tago:999:missing',
        name: '미지원',
        start: 'A',
        end: 'B',
      ),
      stops: demoStops.take(2).toList(),
      demo: false,
    );
    SharedPreferences.setMockInitialValues({
      'journeys.v1': [jsonEncode(saved.toJson())],
    });
    expect(await FavoriteStore().load(), isEmpty);
    expect(
      (await SharedPreferences.getInstance())
          .getStringList('journeys.v1')!
          .length,
      1,
    );
  });
  test('전국 지역 목록을 로드하고 TAGO 지역의 검색·지도·즐겨찾기를 구분한다', () async {
    final oldRegions = BusRegion.values;
    addTearDown(() => BusRegion.values = oldRegions);
    await BusRepository.loadRegions();
    final added = BusRegion.values
        .where((r) => r.name.startsWith('tago_'))
        .toList();
    expect(added, isNotEmpty);
    final repository = BusRepository('');
    addTearDown(repository.dispose);
    for (final region in added) {
      repository.region = region;
      final routes = await repository.search('');
      expect(routes, isNotEmpty, reason: region.label);
      expect(routes.every((r) => r.region == region), isTrue);
      final stops = await repository.stops(routes.first.id);
      expect(stops.length, greaterThan(1));
      final places = await repository.mapStops();
      expect(places, isNotEmpty, reason: region.label);
      expect(
        places.every(
          (p) => p.stop.id.startsWith('tago:${region.name.substring(5)}:'),
        ),
        isTrue,
        reason: region.label,
      );
      final boarding = places.first.boardings.first;
      expect(
        (await repository.stops(boarding.route.id)).any(
          (s) =>
              s.id == boarding.stop.id && s.sequence == boarding.stop.sequence,
        ),
        isTrue,
        reason: region.label,
      );
      final restored = Journey.fromJson(
        Journey(
          route: routes.first,
          stops: stops.take(2).toList(),
          demo: false,
        ).toJson(),
      );
      expect(restored.route.region, region);
      repository.region = BusRegion.seoul;
      expect(
        (await repository.stops(restored.route.id)).first.id,
        stops.first.id,
      );
    }
  });
  test('광주 검색·정류장·지도는 서울과 분리되고 다른 지역 즐겨찾기도 조회된다', () async {
    final repository = BusRepository('');
    addTearDown(repository.dispose);
    final seoul = (await repository.search('7016')).first;
    repository.region = BusRegion.gwangju;
    final routes = await repository.search('1001');
    expect(routes.first.region, BusRegion.gwangju);
    expect(routes.first.id, startsWith('gj:'));
    expect(await repository.search('7016'), isEmpty);
    final stops = await repository.stops(routes.first.id);
    expect(stops.first.name, '장등동');
    expect(routes.first.type, '8');
    expect(await repository.search('좌석02'), isEmpty);
    expect(stops.map((s) => s.direction).toSet().length, 2);
    final places = await repository.mapStops();
    expect(places, isNotEmpty);
    expect(places.every((p) => p.stop.id.startsWith('gj:')), isTrue);
    expect((await repository.stops(seoul.id)).first.name, '은평공영차고지');
  });
  test('저장된 노선에서 실제 정류장 순서와 좌표를 읽는다', () async {
    final repository = BusRepository('');
    addTearDown(repository.dispose);
    final routes = await repository.search('7016');
    expect(routes.first.name, '7016');
    final stops = await repository.stops(routes.first.id);
    expect(stops.length, greaterThan(2));
    expect(stops.first.name, '은평공영차고지');
    for (var i = 0; i < stops.length; i++) {
      expect(stops[i].latitude, inInclusiveRange(33, 39));
      expect(stops[i].longitude, inInclusiveRange(124, 132));
      if (i > 0) expect(stops[i].sequence, greaterThan(stops[i - 1].sequence));
    }
    expect(await repository.search('없는노선xyz'), isEmpty);
  });
  test('지도 정류장은 고유 ID로 묶고 탑승 가능한 노선 순번을 보존한다', () async {
    final repository = BusRepository('');
    addTearDown(repository.dispose);
    final places = await repository.mapStops();
    expect(places.map((p) => p.stop.id).toSet().length, places.length);
    final route = (await repository.search('7016')).first;
    final stops = await repository.stops(route.id);
    final place = places.singleWhere((p) => p.stop.id == stops.first.id);
    expect(
      place.boardings.any(
        (b) =>
            b.route.id == route.id && b.stop.sequence == stops.first.sequence,
      ),
      isTrue,
    );
    final sameName = places.where((p) => p.stop.name == '서울역버스환승센터');
    expect(sameName.map((p) => p.stop.id).toSet().length, sameName.length);
  });
}
