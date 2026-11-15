import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain.dart';
import 'app_theme.dart';
import 'repository.dart';
import 'ride_services.dart';
import 'ride_alert.dart';
import 'stop_map.dart';
import 'region_picker.dart';
import 'stop_boarding_sheet.dart';
import 'ride_widgets.dart';

import 'bus_style.dart';

import 'package:kakao_map_sdk/kakao_map_sdk.dart' show KakaoMapSdk;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BusRepository.loadRegions();
  const key = String.fromEnvironment('KAKAO_NATIVE_APP_KEY');
  if (key.isNotEmpty &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    await KakaoMapSdk.instance.initialize(key);
  }
  runApp(const ThisStationApp());
}

class ThisStationApp extends StatelessWidget {
  final RideServices? services;
  const ThisStationApp({super.key, this.services});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '이번정류장',
    debugShowCheckedModeBanner: false,
    theme: stationTheme(),
    home: HomePage(services: services),
  );
}

class HomePage extends StatefulWidget {
  final RideServices? services;
  const HomePage({super.key, this.services});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _query = TextEditingController();
  final _repository = BusRepository(
    const String.fromEnvironment('BUS_API_BASE_URL'),
  );
  final _store = FavoriteStore();
  final _currentStore = CurrentRideStore();
  late final RideServices _services;
  List<BusRoute>? _results;
  List<StopPlace>? _stopResults;
  List<Journey> _favorites = [];
  Journey? _journeyValue;
  Journey? get _journey => _journeyValue;
  set _journey(Journey? value) {
    if (identical(value, _journeyValue)) return;
    _journeyValue = value;
    _saveCurrent();
  }

  RideTracker? _tracker;
  Journey? _ride;
  int _rideLeg = 0;

  /// Guidance older than this is not resumed after the app was closed.
  static const _resumeWindow = Duration(hours: 3);

  void _saveCurrent() {
    final ride = _ride;
    unawaited(
      _currentStore
          .save(
            ride ?? _journeyValue,
            leg: ride == null ? null : _rideLeg,
            stop: ride == null ? 0 : _tracker?.currentIndex ?? 0,
          )
          .catchError((Object _) {}),
    );
  }

  Timer? _watchdog;
  Timer? _searchDebounce;
  bool _searching = false;
  String? _error, _rideMessage;
  bool _loading = false, _starting = false;
  DateTime? _startedAt;
  int _searchGeneration = 0;
  int _tab = 0;
  int _searchFilter = 0;

  @override
  void initState() {
    super.initState();
    _services = widget.services ?? RideServices();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final region = BusRegion.named(prefs.getString('bus.region') ?? 'seoul');
      final items = await _store.load();
      final current = await _currentStore.load();
      if (!mounted) return;
      final restore = current != null && current.journey.route.region == region
          ? current
          : null;
      setState(() {
        _favorites = items;
        _repository.region = region;
        if (restore != null && _journey == null) _journey = restore.journey;
      });
      final leg = restore?.leg;
      if (restore != null &&
          leg != null &&
          DateTime.now().difference(restore.savedAt) < _resumeWindow &&
          identical(_journey, restore.journey)) {
        // The app was closed mid-ride: continue from the bus in progress.
        await _start(leg: leg, stop: restore.stop);
      } else if (restore?.leg != null) {
        _saveCurrent();
      }
    } catch (_) {
      if (mounted) setState(() => _error = '즐겨찾기를 불러오지 못했습니다.');
    }
  }

  Future<void> _changeRegion(BusRegion region) async {
    if (_tracker != null || (_loading && !_searching) || _starting) return;
    _searchDebounce?.cancel();
    setState(() {
      _loading = false;
      _searching = false;
      _repository.region = region;
      _searchFilter = 0;
      _results = null;
      _stopResults = null;
      _journey = null;
      _error = null;
      _query.clear();
      _searchGeneration++;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('bus.region', region.name);
  }

  Future<void> _pickRegion() async {
    _searchDebounce?.cancel();
    final region = await showModalBottomSheet<BusRegion>(
      context: context,
      isScrollControlled: true,
      builder: (_) => RegionPicker(selected: _repository.region),
    );
    if (region != null && mounted) await _changeRegion(region);
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _searchDebounce?.cancel();
    unawaited(_services.stop());
    _repository.dispose();

    _query.dispose();
    super.dispose();
  }

  String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchGeneration++;
    setState(() {
      _searchFilter = 0;
      _results = null;
      _stopResults = null;
      _error = null;
      if (_searching) _loading = false;
      _searching = false;
    });
    if (value.trim().isNotEmpty) {
      _searchDebounce = Timer(
        const Duration(milliseconds: 250),
        () => _search(keepKeyboard: true),
      );
    }
  }

  Future<void> _search({bool keepKeyboard = false}) async {
    _searchDebounce?.cancel();
    if ((_loading && !_searching) || _starting) return;
    final value = _query.text.trim();
    if (value.isEmpty) return;
    if (!keepKeyboard) FocusScope.of(context).unfocus();
    final generation = ++_searchGeneration;
    setState(() {
      _searching = true;
      _loading = true;
      _error = null;
      _searchFilter = 0;
      _results = null;
      _stopResults = null;
    });
    try {
      final (routes, stops) = await (
        _repository.search(value),
        _repository.searchStops(value),
      ).wait;
      if (mounted && generation == _searchGeneration) {
        setState(() {
          _results = routes;
          _stopResults = stops;
        });
      }
    } catch (error) {
      if (mounted && generation == _searchGeneration) {
        setState(() => _error = _message(error));
      }
    } finally {
      if (mounted && generation == _searchGeneration) {
        setState(() {
          _loading = false;
          _searching = false;
        });
      }
    }
  }

  Future<void> _selectStop(StopPlace place) async {
    final choice = await showStopBoardings(context, place);
    if (choice != null && mounted) {
      await _select(choice.route, boarding: choice.stop);
    }
  }

  Future<Journey?> _setupLeg(BusRoute route, {BusStop? boarding}) async {
    final stops = await _repository.stops(route.id);
    if (!mounted) return null;
    if (stops.length < 2) throw Exception('안내 가능한 정류장 정보가 없습니다.');
    return Navigator.of(context).push<Journey>(
      MaterialPageRoute(
        builder: (_) =>
            JourneySetup(route: route, stops: stops, boarding: boarding),
      ),
    );
  }

  /// Picks the next bus from stops at or near where the current route ends.
  Future<void> _addTransfer() async {
    final journey = _journey;
    if (journey == null || _loading || _starting || _tracker != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final last = journey.legs.last;
      final places = await _repository.transferPlaces(
        last.stops.last,
        exceptRoute: last.route.id,
      );
      if (!mounted) return;
      setState(() => _loading = false);
      final choice = await showTransferBoardings(
        context,
        last.stops.last,
        places,
      );
      if (choice == null || !mounted) return;
      setState(() => _loading = true);
      final next = await _setupLeg(choice.route, boarding: choice.stop);
      if (mounted && next != null && identical(_journey, journey)) {
        setState(() => _journey = journey.withTransfer(next));
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _select(BusRoute route, {BusStop? boarding}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _setupLeg(route, boarding: boarding);
      if (mounted && result != null) {
        setState(() {
          _journey = result;
          _tab = 0;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleFavorite(Journey journey) async {
    final items = [..._favorites];
    if (items.any((j) => j.key == journey.key)) {
      items.removeWhere((j) => j.key == journey.key);
    } else {
      items.add(journey);
    }
    try {
      await _store.save(items);
      if (mounted) setState(() => _favorites = items);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _useFavorite(Journey saved) async {
    if (saved.demo || _tracker != null || _loading || _starting) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final legs = <Journey>[];
      for (final leg in saved.legs) {
        final stops = await _repository.stops(leg.route.id);
        List<BusStop>? current;
        for (final part in journeyLegs(stops)) {
          final start = part.indexWhere(
            (s) =>
                s.id == leg.stops.first.id &&
                s.sequence == leg.stops.first.sequence,
          );
          final end = part.indexWhere(
            (s) =>
                s.id == leg.stops.last.id &&
                s.sequence == leg.stops.last.sequence,
          );
          if (start >= 0 && end > start) {
            current = part.sublist(start, end + 1);
            break;
          }
        }
        if (current == null) {
          throw Exception(
            '${leg.route.name}번 노선이 변경되었습니다. 버스를 검색해 경로를 다시 선택해 주세요.',
          );
        }
        legs.add(Journey(route: leg.route, stops: current, demo: false));
      }
      if (mounted) {
        setState(() {
          _journey = Journey(
            route: legs.first.route,
            stops: legs.first.stops,
            demo: false,
            transfers: legs.skip(1).toList(),
          );
          _tab = 0;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _start({int leg = 0, int stop = 0}) async {
    final journey = _journey;
    if (journey == null || _starting) return;
    leg = leg.clamp(0, journey.legs.length - 1);
    setState(() {
      _starting = true;
      _error = null;
    });
    final tracker = RideTracker(journey.legs[leg])
      // Resume from the last confirmed stop; matching only looks ahead.
      ..currentIndex = stop.clamp(0, journey.legs[leg].stops.length - 2);
    try {
      await _services.start(
        (p) {
          final current = _tracker;
          if (!mounted || current == null || _ride != journey) return;
          final alerts = current.update(
            latitude: p.latitude,
            longitude: p.longitude,
            accuracy: p.accuracy,
            timestamp: p.timestamp,
          );
          setState(() => _rideMessage = current.warning);
          unawaited(_updateStatus(current, warning: current.warning));
          _notifyAlerts(alerts, current);
          if (alerts.contains(RideAlert.stop)) _saveCurrent();
          // Once the transfer stop is confirmed, guide the next bus.
          if (current.arrived && _rideLeg < journey.legs.length - 1) {
            _nextLeg();
          }
        },
        (error) {
          if (mounted) {
            setState(
              () => _rideMessage = '위치 수신이 중단되었습니다. 안내를 종료하고 위치 권한을 확인해 주세요.',
            );
          }
          unawaited(_services.stop());
        },
      );
      if (!mounted) {
        await _services.stop();
        return;
      }
      setState(() {
        _ride = journey;
        _rideLeg = leg;
        _tracker = tracker;
        _startedAt = DateTime.now();
        _rideMessage = leg > 0 || stop > 0
            ? '${tracker.journey.route.name}번 안내를 이어서 시작합니다.'
            : null;
      });
      _saveCurrent();
      await _updateStatus(tracker);
      _watchdog = Timer.periodic(const Duration(seconds: 10), (_) {
        final tracker = _tracker;
        if (mounted &&
            tracker != null &&
            DateTime.now()
                    .difference(tracker.lastFix ?? _startedAt!)
                    .inSeconds >
                45) {
          setState(
            () => _rideMessage = '위치가 45초 이상 갱신되지 않았습니다. 버스 안내를 확인해 주세요.',
          );
          unawaited(
            _updateStatus(
              tracker,
              warning: '위치 수신이 지연되고 있습니다. 버스 안내를 확인해 주세요.',
            ),
          );
        }
      });
    } catch (error) {
      await _services.stop();
      // A failed (re)start must not resume again on the next launch.
      _saveCurrent();
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// Bus routes still to board after the current leg.
  List<BusRoute> get _upcomingRoutes {
    final ride = _ride;
    if (ride == null) return const [];
    return ride.legs.skip(_rideLeg + 1).map((l) => l.route).toList();
  }

  void _nextLeg() {
    final ride = _ride;
    if (ride == null || _rideLeg >= ride.legs.length - 1) return;
    final next = RideTracker(ride.legs[_rideLeg + 1]);
    setState(() {
      _rideLeg++;
      _tracker = next;
      _startedAt = DateTime.now();
      _rideMessage =
          '${next.journey.stops.first.name}에서 ${next.journey.route.name}번으로 환승해 주세요.';
    });
    _saveCurrent();
    unawaited(_updateStatus(next));
  }

  void _notifyAlerts(List<RideAlert> alerts, RideTracker tracker) {
    if (alerts.isEmpty) return;
    final alert = alerts.contains(RideAlert.arrival)
        ? RideAlert.arrival
        : alerts.contains(RideAlert.prepare)
        ? RideAlert.prepare
        : RideAlert.stop;
    unawaited(_notify(alert, tracker));
  }

  Future<void> _notify(RideAlert alert, RideTracker tracker) async {
    final target = tracker.journey.stops.last.name;
    final current = tracker.journey.stops[tracker.currentIndex].name;
    final remaining = tracker.remaining;
    final upcoming = _upcomingRoutes;
    final transferRoute = upcoming.isEmpty ? null : upcoming.first.name;
    final message = rideAlertMessage(
      alert,
      target,
      currentStop: current,
      remaining: remaining,
      transferRoute: transferRoute,
    );
    if (mounted && _tracker == tracker) {
      setState(() => _rideMessage = message.body);
    }
    try {
      await _services.alert(
        alert,
        target,
        currentStop: current,
        remaining: remaining,
        transferRoute: transferRoute,
      );
    } catch (_) {
      if (mounted && _tracker == tracker) {
        setState(() => _rideMessage = '알림을 보내지 못했습니다. 화면의 하차 안내를 확인해 주세요.');
      }
    }
  }

  Future<void> _updateStatus(RideTracker tracker, {String? warning}) async {
    try {
      await _services.updateRideStatus(
        tracker,
        warning: warning,
        transfers: _tracker == tracker ? _upcomingRoutes : const [],
      );
    } catch (_) {
      if (mounted && _tracker == tracker) {
        setState(
          () => _rideMessage = '상단 탑승 표시를 갱신하지 못했습니다. 앱 안에서 안내를 확인해 주세요.',
        );
      }
    }
  }

  Future<void> _end() async {
    _watchdog?.cancel();
    await _services.stop();
    if (mounted) {
      setState(() {
        _tracker = null;
        _ride = null;
        _rideLeg = 0;
        _rideMessage = null;
      });
      _saveCurrent();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.directions_bus_filled_rounded, color: ink),
          SizedBox(width: 10),
          Text('이번정류장', style: TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('region-picker'),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: Text(
              _repository.region.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          icon: const Icon(Icons.expand_more),
          onPressed: _tracker != null || (_loading && !_searching) || _starting
              ? null
              : _pickRegion,
        ),
        IconButton(
          tooltip: '앱 안내',
          onPressed: _info,
          icon: const Icon(Icons.info_outline),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (value) => setState(() => _tab = value),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.directions_bus_outlined),
          label: '버스 찾기',
        ),
        NavigationDestination(icon: Icon(Icons.map_outlined), label: '지도'),
        NavigationDestination(
          icon: Icon(Icons.bookmark_outline),
          label: '자주 가는 길',
        ),
      ],
    ),
    body: _tab == 2
        ? _favoritesPage()
        : _tab == 1
        ? StopMap(
            key: ValueKey(_repository.region),
            repository: _repository,
            onBoarding: (choice) async {
              if (_tracker != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('진행 중인 안내를 종료한 뒤 새 경로를 선택해 주세요.'),
                  ),
                );
                return;
              }
              await _select(choice.route, boarding: choice.stop);
            },
          )
        : SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                  children: [
                    if (_tracker == null) ...[
                      Offstage(
                        offstage: _query.text.trim().isNotEmpty,
                        child: Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: parchment,
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: lime,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '${_repository.region.label} 버스',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  const Icon(
                                    Icons.notifications_active_outlined,
                                    size: 22,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 28),
                              const Text(
                                '내릴 때가 되면,\n알려드릴게요.',
                                style: TextStyle(
                                  fontSize: 34,
                                  height: 1.25,
                                  letterSpacing: -1.02,
                                  fontWeight: FontWeight.w500,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                '타는 버스와 내릴 정류장을 고르고\n조금 더 편안한 이동을 시작하세요.',
                                style: TextStyle(color: graphite, height: 1.6),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      const Text(
                        '어떤 버스를 타시나요?',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _query,
                        textInputAction: TextInputAction.search,
                        onChanged: _onSearchChanged,
                        onSubmitted: (_) => _search(),
                        decoration: InputDecoration(
                          hintText: '버스 번호 또는 정류장 이름',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: IconButton(
                            tooltip: '검색',
                            onPressed: _loading || _starting ? null : _search,
                            style: IconButton.styleFrom(
                              backgroundColor: lime,
                              foregroundColor: ink,
                            ),
                            icon: const Icon(Icons.arrow_forward),
                          ),
                        ),
                      ),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: LinearProgressIndicator(),
                        ),
                      ..._searchResults(),
                      const SizedBox(height: 22),
                      if (_journey != null) _journeyCard(_journey!),
                    ] else
                      _rideCard(),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Notice(_error!, error: true),
                      ),
                    const SizedBox(height: 24),
                    Text(
                      '${_repository.region.label} 노선은 앱에 저장되어 인터넷 없이 사용할 수 있습니다.\n노선 정보 기준: 2026.10.14 · ${_repository.region.source}\n위치는 내 위치 탐색과 탑승 안내에 사용합니다. 지도 배경은 인터넷으로 불러옵니다.',
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: graphite,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );
  List<Widget> _searchResults() {
    final routes = _results;
    final stops = _stopResults;
    if (routes == null || stops == null) return [];
    final all = _searchFilter == 0;
    final stopsFirst = !RegExp(r'^\d+$').hasMatch(_query.text.trim());
    Widget more(String label, int count, int filter) => Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => setState(() => _searchFilter = filter),
        child: Text('$label $count개 모두 보기'),
      ),
    );
    final busSection = <Widget>[
      const SizedBox(height: 16),
      Text(
        '버스 ${routes.length}개',
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      if (routes.isEmpty) const Text('일치하는 버스가 없습니다.'),
      ...routes
          .take(all ? 3 : routes.length)
          .map(
            (r) => Card(
              child: ListTile(
                title: Align(
                  alignment: Alignment.centerLeft,
                  child: RouteBadge(r),
                ),
                subtitle: Text(
                  '${busAppearance(r).label} · ${r.start} ↔ ${r.end}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _loading || _starting ? null : () => _select(r),
              ),
            ),
          ),
      if (all && routes.length > 3) more('버스', routes.length, 1),
    ];
    final stopSection = <Widget>[
      const SizedBox(height: 16),
      Text(
        '정류장 ${stops.length}개',
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      if (stops.isEmpty) const Text('일치하는 정류장이 없습니다.'),
      if (!all && stops.length > 50)
        const Text('상위 50개를 표시합니다. 정류장 이름을 더 구체적으로 입력해 주세요.'),
      ...stops
          .take(all ? 3 : 50)
          .map(
            (place) => Card(
              child: ListTile(
                leading: const Icon(Icons.location_on_outlined, color: ink),
                title: Text(place.stop.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '정류장 ${place.stop.arsId} · 탑승 노선 ${place.boardings.map((b) => b.route.id).toSet().length}개',
                    ),
                    StopRouteBadges(place),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _loading || _starting ? null : () => _selectStop(place),
              ),
            ),
          ),
      if (all && stops.length > 3) more('정류장', stops.length, 2),
    ];
    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          for (final (index, label) in [
            (0, '전체'),
            (1, '버스 ${routes.length}'),
            (2, '정류장 ${stops.length}'),
          ])
            ChoiceChip(
              key: ValueKey('search-filter-$index'),
              label: Text(label),
              selected: _searchFilter == index,
              onSelected: (_) => setState(() => _searchFilter = index),
            ),
        ],
      ),
      if (all) ...[
        if (stopsFirst) ...stopSection else ...busSection,
        if (stopsFirst) ...busSection else ...stopSection,
      ] else if (_searchFilter == 1)
        ...busSection
      else
        ...stopSection,
    ];
  }

  Widget _favoritesPage() {
    final items = _favorites
        .where((j) => !j.demo && j.route.region == _repository.region)
        .toList();
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                '자주 가는 길',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w500,
                  color: ink,
                ),
              ),
              const SizedBox(height: 8),
              Text('${_repository.region.label}에 저장한 경로를 빠르게 다시 선택하세요.'),
              const SizedBox(height: 20),
              if (_loading) const LinearProgressIndicator(),
              if (_tracker != null) ...[
                const Notice('안내 중입니다. 새 경로를 선택하려면 진행 중인 안내를 먼저 종료해 주세요.'),
                TextButton(
                  onPressed: () => setState(() => _tab = 0),
                  child: const Text('현재 안내 보기'),
                ),
              ],
              if (items.isEmpty) ...[
                const SizedBox(height: 40),
                const Icon(Icons.bookmark_outline, size: 48, color: ink),
                const SizedBox(height: 16),
                const Text(
                  '저장한 길이 없습니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 8),
                const Text(
                  '버스나 지도에서 경로를 고른 뒤\n책갈피 버튼을 눌러 저장해 보세요.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => setState(() => _tab = 0),
                  child: const Text('경로 찾으러 가기'),
                ),
              ],
              ...items.map(
                (j) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.bookmark, color: ink),
                    title: RouteChain(
                      j.legs.map((l) => l.route).toList(),
                      compact: true,
                    ),
                    subtitle: Text(
                      j.hasTransfers
                          ? '${j.stops.first.name} → ${j.finalStop.name} · 환승 ${j.transfers.length}회'
                          : '${j.stops.first.name} → ${j.stops.last.name}',
                    ),
                    onTap: _loading || _starting || _tracker != null
                        ? null
                        : () => _useFavorite(j),
                    trailing: IconButton(
                      tooltip: '즐겨찾기 삭제',
                      onPressed: _loading || _starting
                          ? null
                          : () => _toggleFavorite(j),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Notice(_error!, error: true),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _journeyCard(Journey j) {
    final legs = j.legs;
    return Card(
      color: parchment,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: RouteChain(legs.map((l) => l.route).toList())),
                IconButton(
                  tooltip: '즐겨찾기 저장',
                  onPressed: () => _toggleFavorite(j),
                  icon: Icon(
                    _favorites.any((s) => s.key == j.key)
                        ? Icons.bookmark
                        : Icons.bookmark_border,
                    color: ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final (i, leg) in legs.indexed) ...[
              if (i > 0)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 10),
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.transfer_within_a_station, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        '환승 $i',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          transferWalkLabel(
                            legs[i - 1].stops.last,
                            leg.stops.first,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: graphite, fontSize: 13),
                        ),
                      ),
                      if (i == legs.length - 1)
                        IconButton(
                          key: const ValueKey('remove-transfer'),
                          tooltip: '환승 삭제',
                          visualDensity: VisualDensity.compact,
                          onPressed: _starting || _loading
                              ? null
                              : () => setState(
                                  () => _journey = j.withoutLastTransfer(),
                                ),
                          icon: const Icon(Icons.close, size: 20),
                        )
                      else
                        const SizedBox(height: 40),
                    ],
                  ),
                ),
              LegBlock(leg, last: i == legs.length - 1),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const ValueKey('add-transfer'),
              onPressed: _starting || _loading ? null : _addTransfer,
              icon: const Icon(Icons.add),
              label: Text('${legs.last.stops.last.name}에서 환승 추가'),
            ),
            const SizedBox(height: 16),
            const Text(
              '선택한 정류장에서 해당 방향 버스에 탄 뒤 시작해 주세요.',
              style: TextStyle(fontSize: 12, color: graphite),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _starting || _loading ? null : _start,
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(_starting ? '안내 준비 중…' : '탑승했어요 · 안내 시작'),
            ),
            TextButton(
              onPressed: _starting
                  ? null
                  : () => setState(() => _journey = null),
              child: const Text('다시 선택'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rideCard() {
    final tracker = _tracker!;
    final j = tracker.journey;
    final upcoming = _upcomingRoutes;
    final legCount = _ride?.legs.length ?? 1;
    final alighting = tracker.approaching || tracker.arrived;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          legCount > 1
              ? '탑승 안내 중 · GPS 추정 · ${_rideLeg + 1}/$legCount번째 버스'
              : '탑승 안내 중 · GPS 추정',
          style: const TextStyle(color: ink, fontWeight: FontWeight.w500),
        ),
        if (legCount > 1) ...[
          const SizedBox(height: 12),
          LegSteps(_ride!.legs.map((l) => l.route).toList(), current: _rideLeg),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: charcoal,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  RouteBadge(j.route, text: '${j.route.name}번'),
                  if (upcoming.isNotEmpty)
                    Wrap(
                      key: const ValueKey('ride-transfers'),
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          '환승',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        for (final route in upcoming) ...[
                          const Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: Colors.white70,
                          ),
                          RouteBadge(
                            route,
                            compact: true,
                            text: '${route.name}번',
                          ),
                        ],
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      alighting
                          ? '내릴 준비를\n해 주세요.'
                          : '${tracker.remaining}개 정류장\n남았어요.',
                      style: TextStyle(
                        color: alighting ? lime : Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  RemainingRing(
                    remaining: tracker.remaining,
                    ratio: tracker.remainingDistanceRatio,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      upcoming.isEmpty
                          ? Icons.place_outlined
                          : Icons.transfer_within_a_station,
                      color: lime,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            upcoming.isEmpty
                                ? '하차 정류장  ${j.stops.last.name}'
                                : '환승 정류장  ${j.stops.last.name}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            upcoming.isEmpty
                                ? '버스 안내 방송과 실제 정류장을 함께 확인해 주세요.'
                                : '하차 후 ${upcoming.first.name}번 탑승 · ${transferWalkLabel(j.stops.last, _ride!.legs[_rideLeg + 1].stops.first)}',
                            style: const TextStyle(
                              color: Colors.white70,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_rideMessage != null) Notice(_rideMessage!),
        const SizedBox(height: 20),
        const Text(
          '정류장 목록',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        StopTimeline(
          stops: j.stops,
          current: tracker.currentIndex,
          nextRoute: upcoming.isEmpty ? null : upcoming.first,
        ),
        const SizedBox(height: 12),
        if (upcoming.isNotEmpty) ...[
          FilledButton.icon(
            key: const ValueKey('next-leg'),
            onPressed: _nextLeg,
            icon: const Icon(Icons.transfer_within_a_station),
            label: Text('${upcoming.first.name}번 탔어요 · 다음 안내'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(onPressed: _end, child: const Text('안내 종료')),
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          TextButton.icon(
            onPressed: () async {
              try {
                await _services.openRideStatusSettings();
              } catch (_) {
                if (mounted) {
                  setState(
                    () => _rideMessage = '휴대폰 설정의 앱 알림에서 실시간 알림을 확인해 주세요.',
                  );
                }
              }
            },
            icon: const Icon(Icons.settings_outlined),
            label: const Text('상단 표시 설정 · 실시간 알림'),
          ),
        const SizedBox(height: 12),
        const Text(
          'GPS 오차나 우회로 안내가 늦어질 수 있습니다.\n버스의 안내 방송과 실제 정류장을 함께 확인해 주세요.',
          style: TextStyle(color: graphite, fontSize: 12, height: 1.6),
        ),
      ],
    );
  }

  void _info() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('이번정류장 · 첫 버전'),
      content: const Text(
        '지원 지역 버스의 하차 안내를 돕는 앱입니다.\n\n지역을 선택한 뒤 노선과 방향, 탑승·하차 정류장을 직접 선택합니다. 위치로 가까운 정류장을 추정하고 두 정류장 이내와 목적지 접근 시 알림을 보냅니다.\n\n앱 강제 종료 시 안내가 중단됩니다. 위치나 알림 권한을 해제하면 알림을 받을 수 없습니다.\n\n즐겨찾기는 기기에만 저장됩니다.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('확인'),
        ),
      ],
    ),
  );
}

/// Bus numbers of a journey in boarding order, e.g. [152] → [720].
class RouteChain extends StatelessWidget {
  final List<BusRoute> routes;
  final bool compact;
  const RouteChain(this.routes, {super.key, this.compact = false});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (i, route) in routes.indexed) ...[
        if (i > 0) Icon(Icons.arrow_forward, size: compact ? 14 : 18),
        RouteBadge(
          route,
          compact: compact || i > 0,
          text: compact ? null : '${route.name}번',
        ),
      ],
    ],
  );
}

class Notice extends StatelessWidget {
  final String text;
  final bool error;
  const Notice(this.text, {super.key, this.error = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: parchment,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error ? Icons.error_outline : Icons.notifications_active_outlined,
          size: 20,
          color: ink,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
      ],
    ),
  );
}

class JourneySetup extends StatefulWidget {
  final BusRoute route;
  final List<BusStop> stops;
  final BusStop? boarding;
  const JourneySetup({
    super.key,
    required this.route,
    required this.stops,
    this.boarding,
  });
  @override
  State<JourneySetup> createState() => _JourneySetupState();
}

class _JourneySetupState extends State<JourneySetup> {
  late final List<List<BusStop>> _legs;
  int _leg = 0, _start = 0;
  int? _target;
  Future<void> _pickStop({required bool boarding}) async {
    final stops = _legs[_leg];
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _StopPicker(
        stops: stops,
        start: boarding ? 0 : _start + 1,
        end: boarding ? stops.length - 1 : stops.length,
        boarding: boarding,
        selected: boarding ? _start : _target,
        boardingIndex: _start,
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      if (boarding) {
        if (_start != selected) _target = null;
        _start = selected;
      } else {
        _target = selected;
      }
    });
  }

  Widget _stopField(String label, BusStop? stop, bool boarding) => Card(
    child: ListTile(
      key: ValueKey(boarding ? 'pick-boarding' : 'pick-target'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Icon(
        boarding ? Icons.trip_origin : Icons.location_on_outlined,
        color: ink,
      ),
      title: Text(label),
      subtitle: Text(
        stop == null
            ? '하차 정류장을 선택하세요'
            : '${stop.name} (${stop.arsId.isEmpty ? stop.sequence : stop.arsId})',
        style: const TextStyle(
          fontSize: 16,
          color: ink,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _pickStop(boarding: boarding),
    ),
  );
  @override
  void initState() {
    super.initState();
    _legs = journeyLegs(widget.stops);
    final boarding = widget.boarding;
    if (boarding != null) {
      for (var leg = 0; leg < _legs.length; leg++) {
        final start = _legs[leg].indexWhere(
          (s) => s.id == boarding.id && s.sequence == boarding.sequence,
        );
        if (start >= 0 && start < _legs[leg].length - 1) {
          _leg = leg;
          _start = start;
          break;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_legs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('정류장 선택')),
        body: const Center(child: Text('이 노선의 방향 정보를 확인할 수 없습니다.')),
      );
    }
    final stops = _legs[_leg];
    return Scaffold(
      appBar: AppBar(title: Text('${widget.route.name} · 경로 설정')),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 552),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _target == null
                          ? '도착 정류장을 선택하면 경로를 설정할 수 있어요.'
                          : '${_target! - _start}개 정류장 이동',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _target == null
                        ? null
                        : () => Navigator.pop(
                            context,
                            Journey(
                              route: widget.route,
                              stops: stops.sublist(_start, _target! + 1),
                              demo: false,
                            ),
                          ),
                    child: const Text('이 경로로 설정'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  '출발과 도착을 선택하세요',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '타는 버스의 방향을 먼저 확인해 주세요.',
                  style: const TextStyle(color: graphite),
                ),
                const SizedBox(height: 24),
                DropdownButtonFormField<int>(
                  initialValue: _leg,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '진행 방향'),
                  items: List.generate(
                    _legs.length,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${_legs[i].first.direction.isEmpty ? _legs[i].last.name : _legs[i].first.direction} · ${i + 1}구간',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  onChanged: (v) => setState(() {
                    _leg = v!;
                    _start = 0;
                    _target = null;
                  }),
                ),
                const SizedBox(height: 16),
                _stopField('출발 · 탑승 정류장', stops[_start], true),
                const SizedBox(height: 8),
                _stopField(
                  '도착 · 하차 정류장',
                  _target == null ? null : stops[_target!],
                  false,
                ),
                if (_target != null) ...[
                  const SizedBox(height: 24),
                  Text(
                    '${stops[_start].name} → ${stops[_target!].name}',
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StopPicker extends StatefulWidget {
  final List<BusStop> stops;
  final int start, end, boardingIndex;
  final int? selected;
  final bool boarding;
  const _StopPicker({
    required this.stops,
    required this.start,
    required this.end,
    required this.boardingIndex,
    required this.selected,
    required this.boarding,
  });
  @override
  State<_StopPicker> createState() => _StopPickerState();
}

class _StopPickerState extends State<_StopPicker> {
  String _query = '';
  @override
  Widget build(BuildContext context) {
    final matches = [
      for (var i = widget.start; i < widget.end; i++)
        if (widget.stops[i].name.toLowerCase().contains(_query) ||
            widget.stops[i].arsId.contains(_query))
          i,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.boarding ? '탑승 정류장 선택' : '하차 정류장 선택',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: '정류장 이름 또는 번호 검색',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('검색 결과가 없습니다.'))
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final i = matches[index];
                        final stop = widget.stops[i];
                        return ListTile(
                          title: Text(stop.name),
                          subtitle: Text(
                            '${widget.boarding ? '순번 ${stop.sequence}' : '${i - widget.boardingIndex}개 정류장 후'}${stop.arsId.isEmpty ? '' : ' · ${stop.arsId}'}',
                          ),
                          selected: i == widget.selected,
                          trailing: Icon(
                            i == widget.selected
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                          ),
                          onTap: () => Navigator.pop(context, i),
                        );
                      },
                    ),
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}
