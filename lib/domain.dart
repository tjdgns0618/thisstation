import 'dart:math' as math;

class BusRegion {
  static const seoul = BusRegion(
    'seoul',
    '서울',
    'seoul_bus',
    37.5665,
    126.9780,
    '서울특별시 버스정보시스템',
  );
  static const gwangju = BusRegion(
    'gwangju',
    '광주광역시',
    'gwangju_bus',
    35.1601,
    126.8514,
    '광주광역시 버스정보시스템',
  );
  static List<BusRegion> values = [seoul, gwangju];
  static BusRegion named(String name) =>
      values.firstWhere((r) => r.name == name, orElse: () => seoul);
  static BusRegion forRoute(String id) => id.startsWith('tago:')
      ? values.firstWhere(
          (r) => r.name == 'tago_${id.split(':')[1]}',
          orElse: () => throw const FormatException('이 지역 데이터는 앱에서 제공하지 않습니다.'),
        )
      : id.startsWith('gj:')
      ? gwangju
      : seoul;
  factory BusRegion.fromJson(Map<String, dynamic> j) => BusRegion(
    j['name'] as String,
    j['label'] as String,
    j['asset'] as String,
    (j['latitude'] as num).toDouble(),
    (j['longitude'] as num).toDouble(),
    j['source'] as String,
  );

  final String name, label, asset, source;
  final double latitude, longitude;
  const BusRegion(
    this.name,
    this.label,
    this.asset,
    this.latitude,
    this.longitude,
    this.source,
  );
  @override
  bool operator ==(Object other) => other is BusRegion && name == other.name;
  @override
  int get hashCode => name.hashCode;
}

class BusRoute {
  BusRegion get region => BusRegion.forRoute(id);
  final String id, name, type, start, end;
  const BusRoute({
    required this.id,
    required this.name,
    this.type = '3',
    required this.start,
    required this.end,
  });
  factory BusRoute.fromJson(Map<String, dynamic> j) => BusRoute(
    id: j['id'] as String,
    name: j['name'] as String,
    type: j['type'] as String? ?? '3',
    start: j['start'] as String? ?? '',
    end: j['end'] as String? ?? '',
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'start': start,
    'end': end,
  };
}

class BusStop {
  final String id, name, direction, arsId;
  final int sequence;
  final double latitude, longitude;
  const BusStop({
    required this.id,
    required this.name,
    required this.sequence,
    required this.direction,
    required this.latitude,
    required this.longitude,
    this.arsId = '',
  });
  factory BusStop.fromJson(Map<String, dynamic> j) => BusStop(
    id: j['id'] as String,
    name: j['name'] as String,
    sequence: (j['sequence'] as num).toInt(),
    direction: j['direction'] as String? ?? '',
    latitude: (j['latitude'] as num).toDouble(),
    longitude: (j['longitude'] as num).toDouble(),
    arsId: j['arsId'] as String? ?? '',
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sequence': sequence,
    'direction': direction,
    'latitude': latitude,
    'longitude': longitude,
    'arsId': arsId,
  };
}

List<List<BusStop>> journeyLegs(List<BusStop> stops) {
  final legs = <List<BusStop>>[];
  for (var i = 0; i < stops.length; i++) {
    final stop = stops[i];
    if (legs.isEmpty || legs.last.last.direction != stop.direction) {
      final leg = <BusStop>[];
      // A turning stop belongs to both the arriving and departing legs.
      // If the source repeats it in the new direction, use that occurrence.
      if (i > 0 && stops[i - 1].id != stop.id) {
        final turn = stops[i - 1];
        leg.add(
          BusStop(
            id: turn.id,
            name: turn.name,
            sequence: turn.sequence,
            direction: stop.direction,
            latitude: turn.latitude,
            longitude: turn.longitude,
            arsId: turn.arsId,
          ),
        );
      }
      legs.add(leg);
    }
    legs.last.add(stop);
  }
  return legs.where((leg) => leg.length >= 2).toList();
}

/// A ride on one bus, optionally followed by any number of transfer rides.
/// [route] and [stops] always describe the first bus.
class Journey {
  final BusRoute route;
  final List<BusStop> stops;
  final bool demo;
  final List<Journey> transfers;
  Journey({
    required this.route,
    required this.stops,
    required this.demo,
    List<Journey> transfers = const [],
  }) : transfers = List.unmodifiable(transfers.expand((t) => t.legs)) {
    if (stops.length < 2) throw ArgumentError('두 개 이상의 정류장이 필요합니다.');
  }

  /// Every bus ride in order; each leg has no transfers of its own.
  List<Journey> get legs => [
    transfers.isEmpty ? this : Journey(route: route, stops: stops, demo: demo),
    ...transfers,
  ];
  bool get hasTransfers => transfers.isNotEmpty;
  BusStop get finalStop => legs.last.stops.last;
  Journey withTransfer(Journey next) => Journey(
    route: route,
    stops: stops,
    demo: demo,
    transfers: [...transfers, next],
  );
  Journey withoutLastTransfer() => Journey(
    route: route,
    stops: stops,
    demo: demo,
    transfers: transfers.isEmpty
        ? const []
        : transfers.sublist(0, transfers.length - 1),
  );

  String get key => [
    '${route.id}:${stops.first.sequence}:${stops.last.sequence}',
    for (final t in transfers)
      '${t.route.id}:${t.stops.first.sequence}:${t.stops.last.sequence}',
  ].join('>');
  Map<String, dynamic> toJson() => {
    'route': route.toJson(),
    'stops': stops.map((s) => s.toJson()).toList(),
    'demo': demo,
    if (transfers.isNotEmpty)
      'transfers': transfers.map((t) => t.toJson()).toList(),
  };
  factory Journey.fromJson(Map<String, dynamic> j) => Journey(
    route: BusRoute.fromJson(j['route'] as Map<String, dynamic>),
    stops: (j['stops'] as List)
        .map((s) => BusStop.fromJson(s as Map<String, dynamic>))
        .toList(),
    demo: j['demo'] as bool,
    transfers: [
      for (final t in j['transfers'] as List? ?? const [])
        Journey.fromJson(t as Map<String, dynamic>),
    ],
  );
}

double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  double rad(double n) => n * math.pi / 180;
  final a =
      math.pow(math.sin(rad(lat2 - lat1) / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(rad(lon2 - lon1) / 2), 2);
  return 6371000 *
      2 *
      math.atan2(math.sqrt(a.clamp(0, 1)), math.sqrt((1 - a).clamp(0, 1)));
}

enum RideAlert { stop, prepare, arrival }

/// Forward-only matching to nearby stops; never matches the opposite leg of a route.
/// Two fixes confirm a stop to reduce GPS jitter. Sparse fixes can skip stops.
class RideTracker {
  final Journey journey;
  late final List<double> _routeMeters = _cumulativeMeters();
  double _travelledMeters = 0;
  List<double> _cumulativeMeters() {
    final result = <double>[0];
    for (var i = 1; i < journey.stops.length; i++) {
      final a = journey.stops[i - 1], b = journey.stops[i];
      result.add(
        result.last +
            distanceMeters(a.latitude, a.longitude, b.latitude, b.longitude),
      );
    }
    return result;
  }

  double get remainingDistanceRatio {
    if (_routeMeters.last <= 0) return remaining / (journey.stops.length - 1);
    if (arrived) return 0;
    return (1 - _travelledMeters / _routeMeters.last).clamp(.01, 1);
  }

  bool _updateDistance(double latitude, double longitude) {
    if (arrived) {
      _travelledMeters = _routeMeters.last;
      return true;
    }
    final a = journey.stops[currentIndex], b = journey.stops[currentIndex + 1];
    final segment = _routeMeters[currentIndex + 1] - _routeMeters[currentIndex];
    _travelledMeters = math.max(_travelledMeters, _routeMeters[currentIndex]);
    if (segment < 1) return false;
    final fromStart = distanceMeters(
      a.latitude,
      a.longitude,
      latitude,
      longitude,
    );
    final fromEnd = distanceMeters(
      b.latitude,
      b.longitude,
      latitude,
      longitude,
    );
    final projection =
        ((fromStart * fromStart + segment * segment - fromEnd * fromEnd) /
                (2 * segment))
            .clamp(0, segment);
    final crossTrack = math.sqrt(
      math.max(0, fromStart * fromStart - projection * projection),
    );
    // Only estimate distance along the next confirmed leg, never a nearby loop.
    if (crossTrack <= 120 && fromStart <= segment + 120) {
      _travelledMeters = math.max(
        _travelledMeters,
        _routeMeters[currentIndex] + projection,
      );
      return true;
    }
    return false;
  }

  int currentIndex = 0;
  int _candidate = -1, _hits = 0;
  bool _prepared = false, _arrived = false, _approaching = false;
  int _approachHits = 0;
  DateTime? lastFix;
  String? warning;
  RideTracker(this.journey);
  int get remaining => journey.stops.length - 1 - currentIndex;
  bool get arrived => _arrived;
  bool get approaching => _approaching;
  List<RideAlert> update({
    required double latitude,
    required double longitude,
    required double accuracy,
    required DateTime timestamp,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    if (clock.difference(timestamp).inSeconds > 30 ||
        timestamp.isAfter(clock.add(const Duration(seconds: 5))) ||
        (lastFix != null && !timestamp.isAfter(lastFix!))) {
      return [];
    }
    lastFix = timestamp;
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        !accuracy.isFinite ||
        accuracy < 0 ||
        accuracy > 80) {
      warning = '위치 정확도가 낮습니다. 버스 안내를 함께 확인해 주세요.';
      _hits = 0;
      _approachHits = 0;
      return [];
    }
    final followsSegment = _updateDistance(latitude, longitude);
    final target = journey.stops.last;
    final targetDistance = distanceMeters(
      latitude,
      longitude,
      target.latitude,
      target.longitude,
    );
    final nearTarget = targetDistance <= 350 && remaining <= 2;
    _approachHits = nearTarget ? _approachHits + 1 : 0;
    List<RideAlert> approachAlert(List<RideAlert> alerts) {
      if (!_approaching &&
          ((_hits >= 2 && remaining <= 1) ||
              (targetDistance <= 350 &&
                  remaining <= 2 &&
                  (_approachHits >= 2 || _hits >= 2)))) {
        _approaching = true;
        alerts.add(RideAlert.arrival);
      }
      return alerts;
    }

    int nearest = currentIndex;
    double distance = double.infinity;
    for (
      var i = currentIndex;
      i < journey.stops.length && i <= currentIndex + 4;
      i++
    ) {
      final s = journey.stops[i];
      final d = distanceMeters(latitude, longitude, s.latitude, s.longitude);
      if (d < distance) {
        distance = d;
        nearest = i;
      }
    }
    if (distance > 250) {
      warning = nearTarget || followsSegment
          ? null
          : '경로에서 벗어났거나 위치를 확인하기 어렵습니다.';
      _candidate = -1;
      _hits = 0;
      return approachAlert([]);
    }
    warning = null;
    if (_candidate == nearest) {
      _hits++;
    } else {
      _candidate = nearest;
      _hits = 1;
    }
    if (_hits < 2) return approachAlert([]);
    final advanced = nearest > currentIndex;
    currentIndex = nearest;
    _arrived = remaining == 0;
    _updateDistance(latitude, longitude);
    final alerts = <RideAlert>[if (advanced) RideAlert.stop];
    if (remaining <= 2 && !_prepared) {
      _prepared = true;
      alerts.add(RideAlert.prepare);
    }
    return approachAlert(alerts);
  }
}

// Illustrative sequence only. Not an actual bus timetable or verified route.
const demoRoute = BusRoute(
  id: 'demo-01',
  name: '서울 체험',
  start: '서울역',
  end: '광화문',
);
const demoStops = [
  BusStop(
    id: 'demo-a',
    name: '서울역',
    sequence: 1,
    direction: '광화문 방면',
    latitude: 37.5551,
    longitude: 126.9723,
  ),
  BusStop(
    id: 'demo-b',
    name: '숭례문',
    sequence: 2,
    direction: '광화문 방면',
    latitude: 37.5598,
    longitude: 126.9753,
  ),
  BusStop(
    id: 'demo-c',
    name: '시청',
    sequence: 3,
    direction: '광화문 방면',
    latitude: 37.5656,
    longitude: 126.9770,
  ),
  BusStop(
    id: 'demo-d',
    name: '서울신문사',
    sequence: 4,
    direction: '광화문 방면',
    latitude: 37.5684,
    longitude: 126.9777,
  ),
  BusStop(
    id: 'demo-e',
    name: '광화문',
    sequence: 5,
    direction: '광화문 방면',
    latitude: 37.5715,
    longitude: 126.9769,
  ),
];
