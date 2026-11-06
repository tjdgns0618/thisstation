import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:this_station/repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:this_station/main.dart';
import 'package:this_station/ride_services.dart';
import 'package:this_station/domain.dart';
import 'package:this_station/ride_status.dart';

class TestRideServices extends RideServices {
  final alerts = <RideAlert>[];
  final statuses = <Map<String, Object?>>[];
  bool stopped = false;
  void Function(Position)? onPosition;
  @override
  Future<void> start(
    void Function(Position) callback,
    void Function(Object) onError,
  ) async {
    onPosition = callback;
  }

  void fix(BusStop stop, int tick) {
    onPosition!(
      Position(
        latitude: stop.latitude,
        longitude: stop.longitude,
        timestamp: DateTime.now().add(Duration(milliseconds: tick)),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
  }

  @override
  Future<void> updateRideStatus(RideTracker tracker, {String? warning}) async {
    statuses.add(rideStatusPayload(tracker, warning: warning));
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<void> prepareNotifications() async {}
  @override
  Future<void> alert(
    RideAlert alert,
    String stop, {
    required String currentStop,
    required int remaining,
  }) async {
    alerts.add(alert);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('회차지점을 고르면 복귀 방향의 탑승 정류장으로 선택된다', (tester) async {
    final stops = [
      for (var i = 0; i < 4; i++)
        BusStop(
          id: 's$i',
          name: i == 1 ? '회차지점' : '정류장$i',
          sequence: i + 1,
          direction: i < 2 ? '회차 방면' : '기점 방면',
          latitude: 35.1,
          longitude: 126.8,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: JourneySetup(route: demoRoute, stops: stops, boarding: stops[1]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('기점 방면 · 2구간'), findsOneWidget);
    expect(find.textContaining('회차지점 ('), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-target')));
    await tester.pumpAndSettle();
    expect(find.text('정류장2'), findsOneWidget);
    expect(find.text('정류장3'), findsOneWidget);
    expect(find.text('정류장0'), findsNothing);
  });
  testWidgets('정류장 이름 검색에서 버스를 고르면 탑승 정류장이 미리 선택된다', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ThisStationApp(services: TestRideServices()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '은평공영차고지');
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('검색'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-filter-0')), findsOneWidget);
    final busFilter = find.byKey(const ValueKey('search-filter-1'));
    await tester.ensureVisible(busFilter);
    await tester.tap(busFilter);
    await tester.pumpAndSettle();
    expect(find.text('일치하는 버스가 없습니다.'), findsOneWidget);
    final stopFilter = find.byKey(const ValueKey('search-filter-2'));
    await tester.tap(stopFilter);
    await tester.pumpAndSettle();
    final station = find.widgetWithText(ListTile, '은평공영차고지').first;
    await tester.ensureVisible(station);
    await tester.pumpAndSettle();
    await tester.tap(station);
    await tester.pumpAndSettle();
    final bus = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListTile),
        )
        .first;
    await tester.runAsync(() async {
      await tester.tap(bus);
      await tester.pump(const Duration(milliseconds: 400));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(
      tester.widget<JourneySetup>(find.byType(JourneySetup)).boarding!.name,
      '은평공영차고지',
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('저장한 광주 지역을 복원하고 서울로 전환하면 검색을 초기화한다', (tester) async {
    SharedPreferences.setMockInitialValues({'bus.region': 'gwangju'});
    await tester.pumpWidget(ThisStationApp(services: TestRideServices()));
    await tester.pumpAndSettle();
    expect(find.text('광주광역시 버스'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '02');
    await tester.tap(find.byKey(const ValueKey('region-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('서울').last);
    await tester.pumpAndSettle();
    expect(find.text('서울 버스'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(
      (await SharedPreferences.getInstance()).getString('bus.region'),
      'seoul',
    );
  });
  testWidgets('자주 가는 길 탭에서 저장 경로를 골라 실제 안내와 종료로 이어진다', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Journey saved;
    await tester.runAsync(() async {
      final repository = BusRepository('');
      final route = (await repository.search('7016')).first;
      saved = Journey(
        route: route,
        stops: (await repository.stops(route.id)).take(3).toList(),
        demo: false,
      );
      repository.dispose();
    });
    SharedPreferences.setMockInitialValues({
      'journeys.v1': [jsonEncode(saved.toJson())],
    });
    final services = TestRideServices();
    await tester.pumpWidget(ThisStationApp(services: services));
    await tester.pumpAndSettle();
    expect(find.text('서울 이동 체험하기'), findsNothing);
    expect(find.text('버스 찾기'), findsOneWidget);
    expect(find.text('7016'), findsNothing);
    await tester.tap(find.byIcon(Icons.bookmark_outline));
    await tester.pumpAndSettle();
    expect(find.text('7016'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(ListTile, '7016'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await tester.ensureVisible(find.text('탑승했어요 · 안내 시작'));
    await tester.tap(find.text('탑승했어요 · 안내 시작'));
    await tester.pumpAndSettle();
    services.fix(saved.stops[1], 1);
    services.fix(saved.stops[1], 2);
    await tester.pumpAndSettle();
    expect(services.alerts, [RideAlert.arrival]);
    await tester.tap(find.byIcon(Icons.bookmark_outline));
    await tester.pumpAndSettle();
    expect(find.text('현재 안내 보기'), findsOneWidget);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, '7016')).onTap,
      isNull,
    );
    services.fix(saved.stops[2], 3);
    services.fix(saved.stops[2], 4);
    await tester.pumpAndSettle();
    expect(services.statuses.last['remaining'], 0);
    await tester.tap(find.text('현재 안내 보기'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('안내 종료'));
    await tester.tap(find.text('안내 종료'));
    await tester.pumpAndSettle();
    expect(services.stopped, isTrue);
    await tester.tap(find.byIcon(Icons.bookmark_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('즐겨찾기 삭제'));
    await tester.pumpAndSettle();
    expect(find.text('저장한 길이 없습니다.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('검색 버튼 없이 입력하면 결과가 나오고 지우면 초기화한다', (tester) async {
    await tester.pumpWidget(ThisStationApp(services: TestRideServices()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7016');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('은평차고지'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.textContaining('은평차고지'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('지도에서 고른 탑승 정류장의 방향과 순번을 유지한다', (tester) async {
    final stops = [
      for (var i = 0; i < 5; i++)
        BusStop(
          id: 's$i',
          name: '정류장$i',
          sequence: i + 1,
          direction: i < 2 ? '동쪽' : '서쪽',
          latitude: 37.5,
          longitude: 127,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: JourneySetup(route: demoRoute, stops: stops, boarding: stops[3]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('서쪽 · 2구간'), findsOneWidget);
    expect(find.textContaining('정류장3 ('), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-target')));
    await tester.pumpAndSettle();
    expect(find.text('정류장4'), findsOneWidget);
    expect(find.text('정류장0'), findsNothing);
  });
}
