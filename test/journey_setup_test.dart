import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_station/main.dart';
import 'package:this_station/domain.dart';

void main() {
  final stops = List.generate(
    80,
    (i) => BusStop(
      id: 's$i',
      name: '정류장$i',
      sequence: i + 1,
      direction: '종점 방면',
      latitude: 35.1,
      longitude: 126.8,
      arsId: '${1000 + i}',
    ),
  );
  testWidgets('긴 노선도 검색 후 즉시 하단 버튼으로 올바른 경로를 설정한다', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Journey? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<Journey>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        JourneySetup(route: demoRoute, stops: stops),
                  ),
                );
              },
              child: const Text('설정 열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('설정 열기'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, '이 경로로 설정');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(find.text('정류장79'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pick-target')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1079');
    await tester.pumpAndSettle();
    await tester.tap(find.text('정류장79'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('79개 정류장 이동'), findsOneWidget);
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result!.stops.length, 80);
    expect(result!.stops.last.id, 's79');
    expect(tester.takeException(), isNull);
  });

  testWidgets('출발 변경은 도착 선택을 초기화하고 이전 정류장을 제외한다', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: JourneySetup(route: demoRoute, stops: stops),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('pick-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('정류장2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-boarding')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1005');
    await tester.pumpAndSettle();
    await tester.tap(find.text('정류장5'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '이 경로로 설정'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('pick-target')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '1002');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없습니다.'), findsOneWidget);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(find.text('정류장5 (1005)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
