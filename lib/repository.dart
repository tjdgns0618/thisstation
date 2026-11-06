import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'domain.dart';

class BusRepository {
  static Future<void> loadRegions() async {
    final rows =
        jsonDecode(await rootBundle.loadString('assets/regions.json')) as List;
    BusRegion.values = rows
        .map((r) => BusRegion.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  final String baseUrl;
  final http.Client client;
  BusRegion region = BusRegion.seoul;
  final _localData = <BusRegion, Future<Map<String, dynamic>>>{};
  Future<Map<String, dynamic>> _data([BusRegion? selected]) {
    final city = selected ?? region;
    final cached = _localData[city];
    if (cached != null) return cached;
    if (_localData.length >= 3) _localData.remove(_localData.keys.first);
    return _localData[city] ??= rootBundle
        .loadString('assets/${city.asset}.json')
        .then((value) => jsonDecode(value) as Map<String, dynamic>);
  }

  bool get _remote => baseUrl.isNotEmpty && region == BusRegion.seoul;
  BusRegion? _mapRegion;
  Future<List<StopPlace>>? _mapPlaces;
  Future<List<StopPlace>> mapStops() {
    if (_mapRegion == region && _mapPlaces != null) return _mapPlaces!;
    _mapRegion = region;
    return _mapPlaces = _buildMapStops(region);
  }

  Future<List<StopPlace>> _buildMapStops(BusRegion selected) async {
    final data = await _data(selected);
    final routes = {
      for (final row in data['routes'] as List)
        row['id'] as String: BusRoute.fromJson(row as Map<String, dynamic>),
    };
    final places = <String, StopPlace>{};
    for (final entry in (data['stops'] as Map<String, dynamic>).entries) {
      final route = routes[entry.key]!;
      final stops = (entry.value as List)
          .map((row) => BusStop.fromJson(row as Map<String, dynamic>))
          .toList();
      for (var i = 0; i < stops.length; i++) {
        final stop = stops[i];
        if (stop.name.contains('미정차') ||
            stop.arsId.isEmpty ||
            stop.arsId == '00000') {
          continue;
        }
        places.putIfAbsent(stop.id, () => StopPlace(stop));
      }
      for (final leg in journeyLegs(stops)) {
        for (final stop in leg.take(leg.length - 1)) {
          if (stop.name.contains('미정차') ||
              stop.arsId.isEmpty ||
              stop.arsId == '00000') {
            continue;
          }
          places[stop.id]?.boardings.add(StopBoarding(route, stop));
        }
      }
    }
    return places.values.toList();
  }

  BusRepository(this.baseUrl, {http.Client? client})
    : client = client ?? http.Client();
  Future<List<dynamic>> _get(String path, [Map<String, String>? query]) async {
    if (baseUrl.isEmpty) {
      throw Exception('서울 API 서버 주소가 설정되지 않았습니다. 서버 연결을 확인해 주세요.');
    }
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path')
        .replace(queryParameters: query);
    final response = await client.get(uri).timeout(const Duration(seconds: 12));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(body is Map ? body['error'] : '버스 정보를 불러오지 못했습니다.');
    }
    if (body is! List) throw const FormatException('서버 응답 형식이 올바르지 않습니다.');
    return body;
  }

  Future<List<BusRoute>> search(String query) async {
    final List<dynamic> rows = !_remote
        ? (await _data())['routes'] as List<dynamic>
        : await _get('/routes', {'query': query});
    final result = rows
        .map((j) => BusRoute.fromJson(j as Map<String, dynamic>))
        .where(
          (r) =>
              _remote ||
              r.name.toLowerCase().contains(query.trim().toLowerCase()),
        )
        .toList();
    result.sort(
      (a, b) => a.name == query
          ? -1
          : b.name == query
          ? 1
          : a.name.compareTo(b.name),
    );
    return result;
  }

  Future<List<StopPlace>> searchStops(String query) async {
    String normalized(String value) =>
        value.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final term = normalized(query);
    if (term.isEmpty) return [];
    final places = (await mapStops())
        .where(
          (p) =>
              normalized(p.stop.name).contains(term) ||
              p.stop.arsId.toLowerCase().contains(term),
        )
        .toList();
    int rank(StopPlace place) =>
        normalized(place.stop.name) == term ||
            place.stop.arsId.toLowerCase() == term
        ? 0
        : 1;
    places.sort((a, b) {
      final order = rank(a).compareTo(rank(b));
      if (order != 0) return order;
      final name = a.stop.name.compareTo(b.stop.name);
      return name != 0 ? name : a.stop.arsId.compareTo(b.stop.arsId);
    });
    return places;
  }

  Future<List<BusStop>> stops(String routeId) async {
    final city = BusRegion.forRoute(routeId);
    final List<dynamic> rows = baseUrl.isEmpty || city != BusRegion.seoul
        ? (((await _data(city))['stops'] as Map<String, dynamic>)[routeId]
                  as List<dynamic>? ??
              [])
        : await _get('/routes/$routeId/stops');
    return rows
        .map((j) => BusStop.fromJson(j as Map<String, dynamic>))
        .toList();
  }

  void dispose() {
    _localData.clear();
    _mapPlaces = null;
    client.close();
  }
}

class StopPlace {
  final BusStop stop;
  final List<StopBoarding> boardings = [];
  StopPlace(this.stop);
}

class StopBoarding {
  final BusRoute route;
  final BusStop stop;
  StopBoarding(this.route, this.stop);
}

class FavoriteStore {
  Future<List<Journey>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <Journey>[];
    Map<String, dynamic>? gwangju;
    for (final value in prefs.getStringList('journeys.v1') ?? <String>[]) {
      try {
        final journey = Journey.fromJson(
          jsonDecode(value) as Map<String, dynamic>,
        );
        // Keep unavailable regions in storage, but do not render them in this build.
        if (journey.demo || !BusRegion.values.contains(journey.route.region)) {
          continue;
        }
        // BIS IDs and routes can change. Do not restore a different route
        // under an old saved number, colour, or boarding/alighting sequence.
        if (journey.route.region == BusRegion.gwangju) {
          gwangju ??= jsonDecode(
            await rootBundle.loadString('assets/gwangju_bus.json'),
          ) as Map<String, dynamic>;
          final matches = (gwangju['routes'] as List).where(
            (r) =>
                r['id'] == journey.route.id &&
                r['name'] == journey.route.name &&
                r['type'] == journey.route.type,
          );
          if (matches.isEmpty) continue;
          final stops = (gwangju['stops'] as Map)[journey.route.id] as List;
          if (journey.stops.any(
            (saved) => !stops.any(
              (s) =>
                  s['sequence'] == saved.sequence &&
                  s['id'] == saved.id &&
                  s['direction'] == saved.direction,
            ),
          )) {
            continue;
          }
        }
        result.add(journey);
      } on Object {
        /* Ignore an invalid saved entry. */
      }
    }
    return result;
  }

  Future<void> save(List<Journey> journeys) async {
    final prefs = await SharedPreferences.getInstance();
    final success = await prefs.setStringList(
      'journeys.v1',
      journeys.map((j) => jsonEncode(j.toJson())).toList(),
    );
    if (!success) throw Exception('즐겨찾기를 저장하지 못했습니다.');
  }
}
