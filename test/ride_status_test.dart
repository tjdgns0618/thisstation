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
  });
  test('위치 지연 중에는 남은 정류장 대신 위치 확인을 표시한다', () {
    final tracker = RideTracker(
      Journey(route: demoRoute, stops: demoStops, demo: true),
    );
    expect(rideStatusPayload(tracker, warning: '위치 수신 지연')['label'], '확인');
  });
}
