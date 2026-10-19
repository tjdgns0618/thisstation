import 'domain.dart';

class RideAlertMessage {
  final String title, body;
  final bool urgent;
  const RideAlertMessage(this.title, this.body, {required this.urgent});
}

RideAlertMessage rideAlertMessage(
  RideAlert alert,
  String target, {
  required String currentStop,
  required int remaining,
}) {
  final progress = '$currentStop 도착 · $remaining개 정류장 남았어요.';
  if (remaining == 0) {
    return RideAlertMessage(
      '$target 도착 · 하차 정류장입니다',
      '$currentStop에 도착했습니다. 버스 안내와 주변을 확인하고 내려 주세요.',
      urgent: true,
    );
  }
  return switch (alert) {
    RideAlert.stop => RideAlertMessage(
      '$currentStop 도착 · $remaining개 남음',
      '$target까지 $remaining개 정류장 남았어요.',
      urgent: false,
    ),
    RideAlert.prepare => RideAlertMessage(
      '$target까지 $remaining개 정류장 · 하차 준비',
      '$progress 내릴 준비를 해 주세요.',
      urgent: true,
    ),
    RideAlert.arrival => RideAlertMessage(
      '곧 $target · 미리 내릴 준비를 해 주세요',
      '현재 $currentStop · $remaining개 정류장 남았어요. 목적지에 접근 중입니다.',
      urgent: true,
    ),
  };
}
