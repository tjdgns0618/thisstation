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
  final transferRoutes = <String?>[];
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
  Future<void> updateRideStatus(
    RideTracker tracker, {
    String? warning,
    List<BusRoute> transfers = const [],
  }) async {
    statuses.add(
      rideStatusPayload(tracker, warning: warning, transfers: transfers),
    );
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
    String? transferRoute,
  }) async {
    alerts.add(alert);
    transferRoutes.add(transferRoute);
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
  testWidgets('도착 정류장 기준으로 환승 버스를 계속 추가하고 안내에서 환승 번호를 보여준다', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late Journey saved;
    late List<TransferPlace> places;
    await tester.runAsync(() async {
      final repository = BusRepository('');
      final route = (await repository.search('7016')).first;
      saved = Journey(
        route: route,
        stops: journeyLegs(await repository.stops(route.id)).first
            .take(3)
            .toList(),
        demo: false,
      );
      places = await repository.transferPlaces(
        saved.stops.last,
        exceptRoute: route.id,
      );
      repository.dispose();
    });
    expect(places, isNotEmpty);
    expect(places.first.meters, lessThanOrEqualTo(200));
    SharedPreferences.setMockInitialValues({
      'journeys.v1': [jsonEncode(saved.toJson())],
    });
    final services = TestRideServices();
    await tester.pumpWidget(ThisStationApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bookmark_outline));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(ListTile, '7016'));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();

    // Add two transfers in a row: each is picked from where the last bus ends.
    final picked = <BusRoute>[];
    for (var n = 1; n <= 2; n++) {
      final add = find.byKey(const ValueKey('add-transfer'));
      await tester.ensureVisible(add);
      await tester.runAsync(() async {
        await tester.tap(add);
        await Future<void>.delayed(const Duration(milliseconds: 800));
      });
      await tester.pumpAndSettle();
      expect(find.text('환승할 버스 선택'), findsOneWidget);
      final option = find.byWidgetPredicate(
        (w) =>
            w is ListTile &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('transfer-') &&
            !picked.any(
              (r) => (w.key as ValueKey<String>).value.startsWith(
                'transfer-${r.id}-',
              ),
            ),
      );
      final key =
          (tester.widget<ListTile>(option.first).key as ValueKey<String>).value;
      final routeId = key.split('-')[1];
      await tester.runAsync(() async {
        await tester.tap(option.first);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();
      expect(find.text('출발과 도착을 선택하세요'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pick-target')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('1개 정류장 후').first);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, '이 경로로 설정'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      expect(find.text('환승 $n'), findsOneWidget);
      picked.add(
        await tester.runAsync(
          () async =>
              (await BusRepository('').search(''))
                  .firstWhere((r) => r.id == routeId),
        ) as BusRoute,
      );
    }
    expect(find.byKey(const ValueKey('remove-transfer')), findsOneWidget);

    await tester.ensureVisible(find.text('탑승했어요 · 안내 시작'));
    await tester.tap(find.text('탑승했어요 · 안내 시작'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ride-transfers')), findsOneWidget);
    expect(find.text('${picked[0].name}번'), findsWidgets);
    expect(find.text('${picked[1].name}번'), findsWidgets);
    expect(
      services.statuses.last['transfer'],
      '${picked[0].name} → ${picked[1].name}',
    );

    // Arriving at the transfer stop moves guidance to the next bus.
    services.fix(saved.stops[2], 1);
    services.fix(saved.stops[2], 2);
    await tester.pumpAndSettle();
    expect(services.transferRoutes, contains(picked[0].name));
    expect(find.textContaining('2/3번째 버스'), findsOneWidget);
    expect(services.statuses.last['route'], picked[0].name);
    expect(services.statuses.last['transfer'], picked[1].name);

    await tester.ensureVisible(find.byKey(const ValueKey('next-leg')));
    await tester.tap(find.byKey(const ValueKey('next-leg')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3/3번째 버스'), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-transfers')), findsNothing);
    expect(services.statuses.last['transfer'], '');
    expect(tester.takeException(), isNull);
  });

  group('앱이 다시 열려도 현재 경로를 유지한다', () {
    late Journey trip;
    Future<void> loadTrip(WidgetTester tester) async {
      await tester.runAsync(() async {
        final repository = BusRepository('');
        final route = (await repository.search('7016')).first;
        final leg = journeyLegs(await repository.stops(route.id)).first;
        trip = Journey(
          route: route,
          stops: leg.sublist(0, 3),
          demo: false,
          transfers: [
            Journey(route: route, stops: leg.sublist(2, 5), demo: false),
          ],
        );
        repository.dispose();
      });
    }

    Map<String, Object> saved(int? leg, Duration age) => {
      'journey.current.v1': jsonEncode({
        'journey': trip.toJson(),
        'leg': leg,
        'stop': 1,
        'savedAt': DateTime.now().subtract(age).millisecondsSinceEpoch,
      }),
    };

    testWidgets('선택한 경로는 앱을 다시 열어도 카드로 복원된다', (tester) async {
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await loadTrip(tester);
      SharedPreferences.setMockInitialValues(saved(null, Duration.zero));
      final services = TestRideServices();
      await tester.pumpWidget(ThisStationApp(services: services));
      await tester.pumpAndSettle();
      expect(find.text('환승 1'), findsOneWidget);
      expect(find.text('탑승했어요 · 안내 시작'), findsOneWidget);
      expect(services.onPosition, isNull);

      // Removing the transfer is saved, and so is clearing the route.
      await tester.ensureVisible(find.byKey(const ValueKey('remove-transfer')));
      await tester.tap(find.byKey(const ValueKey('remove-transfer')));
      await tester.pumpAndSettle();
      final restored = await tester.runAsync(CurrentRideStore().load);
      expect(restored!.journey.hasTransfers, isFalse);
      await tester.ensureVisible(find.text('다시 선택'));
      await tester.tap(find.text('다시 선택'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(CurrentRideStore().load), isNull);
    });

    testWidgets('안내 중에 종료되면 진행 중이던 버스부터 안내를 이어간다', (tester) async {
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await loadTrip(tester);
      SharedPreferences.setMockInitialValues(
        saved(1, const Duration(minutes: 20)),
      );
      final services = TestRideServices();
      await tester.pumpWidget(ThisStationApp(services: services));
      await tester.pumpAndSettle();
      expect(services.onPosition, isNotNull);
      expect(find.textContaining('2/2번째 버스'), findsOneWidget);
      expect(
        services.statuses.last['current'],
        trip.transfers.first.stops[1].name,
      );

      await tester.ensureVisible(find.text('안내 종료'));
      await tester.tap(find.text('안내 종료'));
      await tester.pumpAndSettle();
      final after = await tester.runAsync(CurrentRideStore().load);
      expect(after!.leg, isNull);
      expect(find.text('탑승했어요 · 안내 시작'), findsOneWidget);
    });

    testWidgets('오래된 안내는 자동으로 다시 시작하지 않는다', (tester) async {
      await loadTrip(tester);
      SharedPreferences.setMockInitialValues(
        saved(0, const Duration(hours: 5)),
      );
      final services = TestRideServices();
      await tester.pumpWidget(ThisStationApp(services: services));
      await tester.pumpAndSettle();
      expect(services.onPosition, isNull);
      expect(find.text('탑승했어요 · 안내 시작'), findsOneWidget);
      expect((await tester.runAsync(CurrentRideStore().load))!.leg, isNull);
    });
  });
}
