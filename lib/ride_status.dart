import 'domain.dart';
import 'bus_style.dart';

/// Shared presentation for the Android chip and its expanded notification.
Map<String, Object?> rideStatusPayload(RideTracker tracker, {String? warning}) {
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
    'warning': warning,
    'label': hasWarning
        ? '확인'
        : tracker.approaching || tracker.arrived
        ? '하차'
        : '${tracker.remaining}',
  };
}
