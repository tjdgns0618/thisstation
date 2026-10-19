import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'domain.dart';
import 'repository.dart';
import 'ride_services.dart';
import 'ride_alert.dart';
import 'stop_map.dart';
import 'region_picker.dart';
import 'stop_boarding_sheet.dart';
import 'app_update.dart';
import 'bus_style.dart';

import 'package:kakao_map_sdk/kakao_map_sdk.dart' show KakaoMapSdk;

const ink = Color(0xFF172B29);
const green = Color(0xFF007F68);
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
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: green),
      scaffoldBackgroundColor: const Color(0xFFF5F7F3),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF5F7F3),
        foregroundColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          backgroundColor: green,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    ),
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
  late final RideServices _services;
  List<BusRoute>? _results;
  List<StopPlace>? _stopResults;
  List<Journey> _favorites = [];
  Journey? _journey;
  RideTracker? _tracker;
  Timer? _watchdog;
  Timer? _demoTimer;
  String? _error, _rideMessage;
  bool _loading = false, _starting = false;
  DateTime? _startedAt;
  int _searchGeneration = 0;
  int _tab = 0;
  final _updater = AppUpdateService();
  bool _checkingUpdate = false;
  @override
  void initState() {
    super.initState();
    _services = widget.services ?? RideServices();
    _loadFavorites();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate());
  }

  Future<void> _checkUpdate({bool manual = false}) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _checkingUpdate) {
      return;
    }
    _checkingUpdate = true;
    try {
      final release = await _updater.check();
      if (!mounted ||
          _tracker != null ||
          _starting ||
          _loading ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (release != null) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AppUpdateDialog(release: release),
        );
      } else if (manual) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('현재 최신 버전입니다.')));
      }
    } catch (_) {
      if (manual && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('업데이트를 확인하지 못했습니다. 인터넷 연결을 확인해 주세요.')),
        );
      }
    } finally {
      _checkingUpdate = false;
    }
  }

  Future<void> _loadFavorites() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final region = BusRegion.named(prefs.getString('bus.region') ?? 'seoul');
      final items = await _store.load();
      if (mounted) {
        setState(() {
          _favorites = items;
          _repository.region = region;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = '즐겨찾기를 불러오지 못했습니다.');
    }
  }

  Future<void> _changeRegion(BusRegion region) async {
    if (_tracker != null || _loading || _starting) return;
    setState(() {
      _repository.region = region;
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
    _demoTimer?.cancel();
    unawaited(_services.stop());
    _repository.dispose();
    _updater.dispose();
    _query.dispose();
    super.dispose();
  }

  String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');
  Future<void> _search() async {
    if (_loading || _starting) return;
    final value = _query.text.trim();
    if (value.isEmpty) return;
    FocusScope.of(context).unfocus();
    final generation = ++_searchGeneration;
    setState(() {
      _loading = true;
      _error = null;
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
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _selectStop(StopPlace place) async {
    final choice = await showStopBoardings(context, place);
    if (choice != null && mounted) {
      await _select(choice.route, boarding: choice.stop);
    }
  }

  Future<void> _select(
    BusRoute route, {
    bool demo = false,
    BusStop? boarding,
  }) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stops = demo ? demoStops : await _repository.stops(route.id);
      if (!mounted) return;
      if (stops.length < 2) throw Exception('안내 가능한 정류장 정보가 없습니다.');
      final result = await Navigator.of(context).push<Journey>(
        MaterialPageRoute(
          builder: (_) => JourneySetup(
            route: route,
            stops: stops,
            demo: demo,
            boarding: boarding,
          ),
        ),
      );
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
    if (saved.demo) {
      setState(() => _journey = saved);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stops = await _repository.stops(saved.route.id);
      List<BusStop>? current;
      for (final leg in journeyLegs(stops)) {
        final start = leg.indexWhere(
          (s) =>
              s.id == saved.stops.first.id &&
              s.sequence == saved.stops.first.sequence,
        );
        final end = leg.indexWhere(
          (s) =>
              s.id == saved.stops.last.id &&
              s.sequence == saved.stops.last.sequence,
        );
        if (start >= 0 && end > start) {
          current = leg.sublist(start, end + 1);
          break;
        }
      }
      final currentStops = current;
      if (currentStops == null) {
        throw Exception('노선이 변경되었습니다. 버스를 검색해 경로를 다시 선택해 주세요.');
      }
      if (mounted) {
        setState(
          () => _journey = Journey(
            route: saved.route,
            stops: currentStops,
            demo: false,
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _start() async {
    final journey = _journey;
    if (journey == null || _starting) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    final tracker = RideTracker(journey);
    try {
      if (journey.demo) await _services.prepareNotifications();
      if (!journey.demo) {
        await _services.start(
          (p) {
            if (!mounted || _tracker != tracker) return;
            final alerts = tracker.update(
              latitude: p.latitude,
              longitude: p.longitude,
              accuracy: p.accuracy,
              timestamp: p.timestamp,
            );
            setState(() => _rideMessage = tracker.warning);
            unawaited(_updateStatus(tracker, warning: tracker.warning));
            _notifyAlerts(alerts, tracker);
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
      }
      if (!mounted) {
        await _services.stop();
        return;
      }
      setState(() {
        _tracker = tracker;
        _startedAt = DateTime.now();
        _rideMessage = null;
      });
      await _updateStatus(tracker);
      _watchdog = Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted &&
            !journey.demo &&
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
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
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
    final message = rideAlertMessage(
      alert,
      target,
      currentStop: current,
      remaining: remaining,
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
      );
    } catch (_) {
      if (mounted && _tracker == tracker) {
        setState(() => _rideMessage = '알림을 보내지 못했습니다. 화면의 하차 안내를 확인해 주세요.');
      }
    }
  }

  Future<void> _updateStatus(RideTracker tracker, {String? warning}) async {
    try {
      await _services.updateRideStatus(tracker, warning: warning);
    } catch (_) {
      if (mounted && _tracker == tracker) {
        setState(
          () => _rideMessage = '상단 탑승 표시를 갱신하지 못했습니다. 앱 안에서 안내를 확인해 주세요.',
        );
      }
    }
  }

  void _toggleDemoTimer() {
    if (_demoTimer != null) {
      _demoTimer!.cancel();
      setState(() => _demoTimer = null);
      return;
    }
    setState(() {
      _demoTimer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (_tracker == null || _tracker!.arrived) {
          _demoTimer?.cancel();
          if (mounted) setState(() => _demoTimer = null);
        } else {
          _advanceDemo();
        }
      });
    });
  }

  void _advanceDemo() {
    final tracker = _tracker!;
    final index = (tracker.currentIndex + 1).clamp(
      0,
      tracker.journey.stops.length - 1,
    );
    final stop = tracker.journey.stops[index];
    final now = DateTime.now();
    tracker.update(
      latitude: stop.latitude,
      longitude: stop.longitude,
      accuracy: 5,
      timestamp: now.subtract(const Duration(milliseconds: 1)),
      now: now,
    );
    final alerts = tracker.update(
      latitude: stop.latitude,
      longitude: stop.longitude,
      accuracy: 5,
      timestamp: now,
      now: now,
    );
    setState(() {});
    unawaited(_updateStatus(tracker));
    if (tracker.arrived) {
      _demoTimer?.cancel();
      setState(() => _demoTimer = null);
    }
    _notifyAlerts(alerts, tracker);
  }

  Future<void> _end() async {
    _watchdog?.cancel();
    _demoTimer?.cancel();
    _demoTimer = null;
    await _services.stop();
    if (mounted) {
      setState(() {
        _tracker = null;
        _rideMessage = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.directions_bus_filled_rounded, color: green),
          SizedBox(width: 10),
          Text('이번정류장', style: TextStyle(fontWeight: FontWeight.w800)),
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
          onPressed: _tracker != null || _loading || _starting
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
          label: '탑승 안내',
        ),
        NavigationDestination(icon: Icon(Icons.map_outlined), label: '지도'),
      ],
    ),
    body: _tab == 1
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
                      Text(
                        '${_repository.region.label} 버스',
                        style: const TextStyle(
                          color: green,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        '내릴 때가 되면,\n알려드릴게요.',
                        style: TextStyle(
                          fontSize: 34,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '타는 버스와 내릴 정류장을 고르고\n조금 더 편안한 이동을 시작하세요.',
                        style: TextStyle(color: Color(0xFF657570), height: 1.6),
                      ),
                      const SizedBox(height: 28),
                      TextField(
                        controller: _query,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _search(),
                        decoration: InputDecoration(
                          hintText: '버스 번호 또는 정류장 이름',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: IconButton(
                            tooltip: '검색',
                            onPressed: _loading || _starting ? null : _search,
                            icon: const Icon(Icons.arrow_forward),
                          ),
                        ),
                      ),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: LinearProgressIndicator(),
                        ),
                      if (_results != null) ...[
                        const SizedBox(height: 16),
                        if (_results!.isEmpty && _stopResults!.isEmpty)
                          Text(
                            '검색 결과가 없습니다. ${_repository.region.label} 버스 번호나 정류장 이름을 확인해 주세요.',
                          ),
                        if (_results!.isNotEmpty)
                          Text(
                            '버스 ${_results!.length}개',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ..._results!.map(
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
                              onTap: _loading || _starting
                                  ? null
                                  : () => _select(r),
                            ),
                          ),
                        ),
                        if (_stopResults!.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            '정류장 ${_stopResults!.length}개',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (_stopResults!.length > 50)
                            const Text(
                              '상위 50개를 표시합니다. 정류장 이름을 더 구체적으로 입력해 주세요.',
                            ),
                          ..._stopResults!
                              .take(50)
                              .map(
                                (place) => Card(
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.location_on_outlined,
                                      color: green,
                                    ),
                                    title: Text(place.stop.name),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '정류장 ${place.stop.arsId} · 탑승 노선 ${place.boardings.map((b) => b.route.id).toSet().length}개',
                                        ),
                                        StopRouteBadges(place),
                                      ],
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: _loading || _starting
                                        ? null
                                        : () => _selectStop(place),
                                  ),
                                ),
                              ),
                        ],
                      ],
                      const SizedBox(height: 22),
                      if (_journey != null) _journeyCard(_journey!),
                      if (_favorites.any(
                        (j) => j.route.region == _repository.region,
                      )) ...[
                        const SizedBox(height: 20),
                        const Text(
                          '자주 가는 길',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ..._favorites
                            .where((j) => j.route.region == _repository.region)
                            .map(
                              (j) => Card(
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.bookmark,
                                    color: green,
                                  ),
                                  title: Align(
                                    alignment: Alignment.centerLeft,
                                    child: RouteBadge(j.route),
                                  ),
                                  subtitle: Text(
                                    '${j.stops.first.name} → ${j.stops.last.name}${j.demo ? ' · 체험' : ''}',
                                  ),
                                  onTap: _loading || _starting
                                      ? null
                                      : () => _useFavorite(j),
                                  trailing: IconButton(
                                    tooltip: '즐겨찾기 삭제',
                                    onPressed: () => _toggleFavorite(j),
                                    icon: const Icon(Icons.close),
                                  ),
                                ),
                              ),
                            ),
                      ],
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _loading || _starting
                            ? null
                            : () => _select(demoRoute, demo: true),
                        icon: const Icon(Icons.play_circle_outline),
                        label: const Text('서울 이동 체험하기'),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '체험 모드는 예시 정류장으로 동작합니다.\n실제 운행 정보나 위치를 사용하지 않습니다.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.grey,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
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
                        color: Colors.grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );
  Widget _journeyCard(Journey j) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: RouteBadge(
                    j.route,
                    text: '${j.route.name}${j.demo ? ' · 체험' : '번'}',
                  ),
                ),
              ),
              IconButton(
                tooltip: '즐겨찾기 저장',
                onPressed: () => _toggleFavorite(j),
                icon: Icon(
                  _favorites.any((s) => s.key == j.key)
                      ? Icons.bookmark
                      : Icons.bookmark_border,
                  color: green,
                ),
              ),
            ],
          ),
          Text(
            '${j.stops.first.direction} · ${j.stops.length - 1}개 정류장 이동',
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 20),
          Text('탑승  ${j.stops.first.name}'),
          const SizedBox(height: 12),
          Text(
            '하차  ${j.stops.last.name}',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          const Text(
            '선택한 정류장에서 해당 방향 버스에 탄 뒤 시작해 주세요.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _starting || _loading ? null : _start,
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(
              _starting
                  ? '안내 준비 중…'
                  : j.demo
                  ? '탑승 안내 체험'
                  : '탑승했어요 · 안내 시작',
            ),
          ),
          TextButton(
            onPressed: _starting ? null : () => setState(() => _journey = null),
            child: const Text('다시 선택'),
          ),
        ],
      ),
    ),
  );
  Widget _rideCard() {
    final tracker = _tracker!;
    final j = tracker.journey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          j.demo ? '체험 안내 중 · 실제 위치 아님' : '탑승 안내 중 · GPS 추정',
          style: const TextStyle(color: green, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RouteBadge(j.route),
              const SizedBox(height: 20),
              Text(
                (tracker.approaching || tracker.arrived)
                    ? '내릴 준비를\n해 주세요.'
                    : '${tracker.remaining}개 정류장\n남았어요.',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                '하차 정류장  ${j.stops.last.name}',
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
              const SizedBox(height: 18),
              LinearProgressIndicator(
                value: tracker.currentIndex / (j.stops.length - 1),
                backgroundColor: Colors.white24,
                color: const Color(0xFF89DCC3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_rideMessage != null) Notice(_rideMessage!),
        const SizedBox(height: 12),
        ...List.generate(
          j.stops.length,
          (i) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              i == tracker.currentIndex
                  ? Icons.directions_bus
                  : i < tracker.currentIndex
                  ? Icons.check_circle
                  : Icons.radio_button_unchecked,
              color: i <= tracker.currentIndex ? green : Colors.grey,
            ),
            title: Text(
              j.stops[i].name,
              style: TextStyle(
                fontWeight: i == tracker.currentIndex || i == j.stops.length - 1
                    ? FontWeight.bold
                    : FontWeight.normal,
              ),
            ),
            trailing: Text(
              i == tracker.currentIndex
                  ? '현재 위치 근처'
                  : i == j.stops.length - 1
                  ? '하차'
                  : '',
              style: const TextStyle(color: green, fontSize: 12),
            ),
          ),
        ),
        if (j.demo)
          FilledButton.icon(
            onPressed: tracker.arrived ? null : _advanceDemo,
            icon: const Icon(Icons.fast_forward),
            label: const Text('다음 정류장으로 이동'),
          ),
        if (j.demo) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: tracker.arrived ? null : _toggleDemoTimer,
            icon: Icon(
              _demoTimer == null
                  ? Icons.play_circle_outline
                  : Icons.pause_circle_outline,
            ),
            label: Text(
              _demoTimer == null ? '자동 이동 체험 · 8초마다 이동' : '자동 이동 일시정지',
            ),
          ),
          const Text(
            '자동 이동을 시작하고 홈으로 나가면\n상단 탑승 표시가 바뀌는 것을 확인할 수 있어요.',
            style: TextStyle(color: Colors.grey, fontSize: 12, height: 1.5),
          ),
        ],
        const SizedBox(height: 12),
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
          style: TextStyle(color: Colors.grey, fontSize: 12, height: 1.6),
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
          onPressed: _tracker != null
              ? null
              : () {
                  Navigator.pop(context);
                  _checkUpdate(manual: true);
                },
          child: const Text('업데이트 확인'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('확인'),
        ),
      ],
    ),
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
      color: error ? const Color(0xFFFFEAE6) : const Color(0xFFE2F1E8),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error ? Icons.error_outline : Icons.notifications_active_outlined,
          size: 20,
          color: error ? Colors.deepOrange : green,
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
  final bool demo;
  final BusStop? boarding;
  const JourneySetup({
    super.key,
    required this.route,
    required this.stops,
    required this.demo,
    this.boarding,
  });
  @override
  State<JourneySetup> createState() => _JourneySetupState();
}

class _JourneySetupState extends State<JourneySetup> {
  late final List<List<BusStop>> _legs;
  int _leg = 0, _start = 0;
  int? _target;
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
      appBar: AppBar(title: Text('${widget.route.name} · 정류장 선택')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  '어디에서 내리세요?',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.demo
                      ? '실제 노선이 아닌 예시 이동 경로입니다.'
                      : '타는 버스의 방향을 먼저 확인해 주세요.',
                  style: const TextStyle(color: Colors.grey),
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
                DropdownButtonFormField<int>(
                  key: ValueKey('boarding-$_leg'),
                  initialValue: _start,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '탑승 정류장'),
                  items: List.generate(
                    stops.length - 1,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${stops[i].name} (${stops[i].arsId.isEmpty ? stops[i].sequence : stops[i].arsId})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  onChanged: (v) => setState(() {
                    _start = v!;
                    _target = null;
                  }),
                ),
                const SizedBox(height: 24),
                const Text(
                  '하차 정류장',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ...List.generate(stops.length - _start - 1, (offset) {
                  final i = offset + _start + 1;
                  return Card(
                    color: _target == i
                        ? const Color(0xFFE2F1E8)
                        : Colors.white,
                    child: ListTile(
                      title: Text(stops[i].name),
                      subtitle: Text(
                        '${i - _start}개 정류장 후 · 순번 ${stops[i].sequence}',
                      ),
                      trailing: Icon(
                        _target == i
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                        color: _target == i ? green : Colors.grey,
                      ),
                      onTap: () => setState(() => _target = i),
                    ),
                  );
                }),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _target == null
                      ? null
                      : () => Navigator.pop(
                          context,
                          Journey(
                            route: widget.route,
                            stops: stops.sublist(_start, _target! + 1),
                            demo: widget.demo,
                          ),
                        ),
                  child: const Text('이 경로로 설정'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
