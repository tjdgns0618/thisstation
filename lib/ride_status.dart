import 'domain.dart';
import 'bus_style.dart';

/// Shared presentation for the Android chip and its expanded notification.
/// [transfers] are the buses still to board after the current one, in order.
Map<String, Object?> rideStatusPayload(
  RideTracker tracker, {
  String? warning,
  List<BusRoute> transfers = const [],
}) {
  final journey = tracker.journey;
  final index = tracker.currentIndex;
  final hasWarning = warning != null && warning.isNotEmpty;
  return {
    'route': journey.route.name,
    'color': busAppearance(journey.route).color.toARGB32(),
    'current': journey.stops[index].name,
    'next': index + 1 < journey.stops.length
        ? journey.stops[index + 1].name
        : '',
    'target': journey.stops.last.name,
    'remaining': tracker.remaining,
    'total': journey.stops.length - 1,
    'progress': index,
    'remainingPercent': (tracker.remainingDistanceRatio * 100).round(),
    'demo': journey.demo,
    'transfer': transfers.map((r) => r.name).join(' → '),
    'warning': warning,
    'label': hasWarning
        ? '확인'
        : tracker.approaching || tracker.arrived
        ? '하차'
        : '${tracker.remaining}',
  };
}
