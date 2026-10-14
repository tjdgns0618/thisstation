import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:kakao_map_sdk/kakao_map_sdk.dart';
import 'package:geolocator/geolocator.dart';

import 'domain.dart';
import 'repository.dart';

class StopMap extends StatefulWidget {
  final BusRepository repository;
  final Future<void> Function(StopBoarding) onBoarding;
  const StopMap({
    super.key,
    required this.repository,
    required this.onBoarding,
  });
  @override
  State<StopMap> createState() => _StopMapState();
}

class _StopMapState extends State<StopMap> {
  KakaoMapController? _controller;
  final _mapKey = GlobalKey();
  final _markers = <String, Poi>{};
  PoiStyle? _stopStyle, _locationStyle;
  Poi? _locationMarker;
  bool _refreshing = false, _refreshAgain = false;
  final _query = TextEditingController();
  List<StopPlace>? _places;
  List<StopPlace> _visible = [];
  LatLng _center = const LatLng(37.5665, 126.9780);
  LatLng? _location;
  String? _error;
  bool _locating = false, _tileError = false;
  Timer? _debounce;
  @override
  void initState() {
    super.initState();
    final region = widget.repository.region;
    _center = LatLng(region.latitude, region.longitude);
    _load();
  }

  Future<void> _load() async {
    try {
      final places = await widget.repository.mapStops();
      if (!mounted) return;
      setState(() => _places = places);
      _refresh();
    } catch (_) {
      if (mounted) setState(() => _error = '정류장 정보를 불러오지 못했습니다.');
    }
  }

  Future<void> _refresh() async {
    if (!mounted || _places == null) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      final controller = _controller;
      final mapBox = _mapKey.currentContext?.findRenderObject();
      List<LatLng> corners = [];
      if (controller != null && mapBox is RenderBox && mapBox.hasSize) {
        final scale = defaultTargetPlatform == TargetPlatform.android
            ? MediaQuery.devicePixelRatioOf(context)
            : 1.0;
        final width = (mapBox.size.width * scale).round();
        final height = (mapBox.size.height * scale).round();
        corners = (await Future.wait([
          controller.fromScreenPoint(0, 0),
          controller.fromScreenPoint(width, 0),
          controller.fromScreenPoint(0, height),
          controller.fromScreenPoint(width, height),
        ])).whereType<LatLng>().toList();
      }
      if (!mounted) return;
      final query = _query.text.trim();
      final matches = _places!.where((p) {
        if (query.isNotEmpty) {
          return p.stop.name.contains(query) || p.stop.arsId.contains(query);
        }
        return corners.length != 4
            ? _distance(p) < 1500
            : p.stop.latitude >=
                      corners.map((c) => c.latitude).reduce(math.min) &&
                  p.stop.latitude <=
                      corners.map((c) => c.latitude).reduce(math.max) &&
                  p.stop.longitude >=
                      corners.map((c) => c.longitude).reduce(math.min) &&
                  p.stop.longitude <=
                      corners.map((c) => c.longitude).reduce(math.max);
      }).toList();
      matches.sort((a, b) => _distance(a).compareTo(_distance(b)));
      setState(() => _visible = matches.take(100).toList());
      if (controller != null && _stopStyle != null) {
        final ids = _visible.map((p) => p.stop.id).toSet();
        for (final id in _markers.keys.toList()) {
          if (!ids.contains(id)) {
            await controller.labelLayer.removePoi(_markers.remove(id)!);
          }
        }
        for (final p in _visible) {
          if (!mounted) return;
          if (!_markers.containsKey(p.stop.id)) {
            _markers[p.stop.id] = await controller.labelLayer.addPoi(
              LatLng(p.stop.latitude, p.stop.longitude),
              style: _stopStyle!,
              id: p.stop.id,
              onClick: () => _select(p),
            );
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '지도 정보를 갱신하지 못했습니다. 정류장 목록에서 선택해 주세요.');
      }
    } finally {
      _refreshing = false;
      if (_refreshAgain && mounted) {
        _refreshAgain = false;
        unawaited(_refresh());
      }
    }
  }

  Future<void> _ready(KakaoMapController controller) async {
    try {
      _controller = controller;
      final icon = await KImage.fromWidget(
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF007F68), width: 2),
          ),
          child: const Icon(
            Icons.directions_bus,
            color: Color(0xFF007F68),
            size: 20,
          ),
        ),
        const Size(30, 30),
        context: context,
      );
      if (!mounted) return;
      _stopStyle = PoiStyle(icon: icon, anchor: const KPoint(.5, .5));
      final dot = await KImage.fromWidget(
        Container(
          decoration: BoxDecoration(
            color: Colors.blue,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
          ),
        ),
        const Size(18, 18),
        context: context,
      );
      if (!mounted) return;
      _locationStyle = PoiStyle(icon: dot, anchor: const KPoint(.5, .5));
      await _refresh();
    } catch (_) {
      if (mounted) setState(() => _error = '정류장 표시를 준비하지 못했습니다. 목록에서 선택해 주세요.');
    }
  }

  Future<void> _move(LatLng position, int zoom) async {
    _center = position;
    await _controller?.moveCamera(
      CameraUpdate.newCenterPosition(position, zoomLevel: zoom),
    );
    await _refresh();
  }

  double _distance(StopPlace p) => distanceMeters(
    _center.latitude,
    _center.longitude,
    p.stop.latitude,
    p.stop.longitude,
  );

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('휴대폰의 위치 기능을 켜 주세요.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        throw Exception('앱 설정에서 위치 권한을 허용해 주세요.');
      }
      if (permission == LocationPermission.denied) {
        throw Exception('위치 권한을 허용하면 내 주변을 볼 수 있습니다. 지도 이동으로도 선택할 수 있습니다.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      _location = LatLng(position.latitude, position.longitude);
      _center = _location!;
      await _move(_center, 16);
      final controller = _controller;
      if (controller != null && _locationStyle != null && mounted) {
        if (_locationMarker != null) {
          await controller.labelLayer.removePoi(_locationMarker!);
        }
        _locationMarker = await controller.labelLayer.addPoi(
          _location!,
          style: _locationStyle!,
          id: 'my-location',
        );
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => _error = '현재 위치 수신이 늦어지고 있습니다. 야외에서 다시 시도해 주세요.');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _select(StopPlace place) async {
    final choice = await showModalBottomSheet<StopBoarding>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .55,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      place.stop.name,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text('정류장 ${place.stop.arsId} · 이곳에서 탈 버스를 선택하세요.'),
                  ],
                ),
              ),
              Expanded(
                child: place.boardings.isEmpty
                    ? const Center(child: Text('이 정류장에서 시작할 수 있는 경로가 없습니다.'))
                    : ListView.builder(
                        itemCount: place.boardings.length,
                        itemBuilder: (context, i) {
                          final b = place.boardings[i];
                          return ListTile(
                            leading: const Icon(Icons.directions_bus),
                            title: Text('${b.route.name}번'),
                            subtitle: Text(
                              '${b.stop.direction} 방향 · 순번 ${b.stop.sequence}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(context, b),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) {
      await _controller?.pause();
      try {
        await widget.onBoarding(choice);
      } finally {
        if (mounted) await _controller?.resume();
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: _query,
          decoration: const InputDecoration(
            hintText: '정류장 이름 또는 번호 검색',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 250), _refresh);
          },
        ),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(_error!, style: const TextStyle(color: Colors.red)),
        ),
      Expanded(
        flex: 3,
        child: Stack(
          children: [
            if (const String.fromEnvironment('KAKAO_NATIVE_APP_KEY').isEmpty)
              const Center(child: Text('카카오 지도 키를 설정해 주세요.'))
            else
              KakaoMap(
                key: _mapKey,
                option: KakaoMapOption(position: _center, zoomLevel: 16),
                onMapReady: _ready,
                onMapError: (_) {
                  if (mounted) {
                    setState(() {
                      _tileError = true;
                      _error = '카카오 지도를 불러오지 못했습니다. 인터넷 연결과 앱 키 등록을 확인해 주세요.';
                    });
                  }
                },
                onCameraMoveEnd: (camera, _) {
                  _center = camera.position;
                  _debounce?.cancel();
                  _debounce = Timer(
                    const Duration(milliseconds: 200),
                    _refresh,
                  );
                },
              ),
            Positioned(
              top: 12,
              right: 12,
              child: FloatingActionButton.small(
                heroTag: 'my-location',
                tooltip: '내 위치',
                onPressed: _locating ? null : _locate,
                child: _locating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
              ),
            ),
            if (_places == null)
              const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          _tileError
              ? '지도를 불러오려면 인터넷이 필요합니다. 정류장 목록은 계속 사용할 수 있습니다.'
              : '지도를 이동하거나 정류장을 눌러 선택하세요 · 최대 100곳',
        ),
      ),
      Expanded(
        flex: 2,
        child: _visible.isEmpty
            ? const Center(
                child: Text('이 지역에 정류장이 없습니다. 지도를 이동하거나 이름으로 검색해 주세요.'),
              )
            : ListView.builder(
                itemCount: _visible.length,
                itemBuilder: (context, i) {
                  final p = _visible[i];
                  return ListTile(
                    leading: const Icon(Icons.directions_bus_outlined),
                    title: Text(p.stop.name),
                    subtitle: Text(
                      '${p.stop.arsId} · 지도 중심에서 ${(_distance(p) / 1000).toStringAsFixed(1)}km',
                    ),
                    trailing: IconButton(
                      tooltip: '지도에서 보기',
                      icon: const Icon(Icons.place_outlined),
                      onPressed: () {
                        _move(LatLng(p.stop.latitude, p.stop.longitude), 17);
                      },
                    ),
                    onTap: () => _select(p),
                  );
                },
              ),
      ),
    ],
  );
}
