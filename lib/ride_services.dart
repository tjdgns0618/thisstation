import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';

import 'domain.dart';
import 'ride_status.dart';
import 'ride_alert.dart';

class RideServices {
  static const _statusChannel = MethodChannel('thisstation/ride_status');
  String? _lastStatus;
  Future<void> openRideStatusSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _statusChannel.invokeMethod<void>('settings');
  }

  Future<void> updateRideStatus(
    RideTracker tracker, {
    String? warning,
    List<BusRoute> transfers = const [],
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final payload = rideStatusPayload(
      tracker,
      warning: warning,
      transfers: transfers,
    );
    final signature = payload.toString();
    if (_lastStatus == signature) return;
    await _statusChannel.invokeMethod<void>('update', payload);
    _lastStatus = signature;
  }

  final _notifications = FlutterLocalNotificationsPlugin();
  StreamSubscription<Position>? _positions;
  bool _initialized = false;
  Future<void> start(
    void Function(Position) onPosition,
    void Function(Object) onError,
  ) async {
    if (kIsWeb) {
      throw Exception('실제 탑승 안내는 Android 앱에서 이용해 주세요.');
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('휴대폰의 위치 서비스를 켜 주세요.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw Exception('설정에서 위치 권한을 허용한 뒤 다시 시작해 주세요.');
    }
    if (permission == LocationPermission.denied) {
      throw Exception('탑승 안내를 시작하려면 위치 권한이 필요합니다.');
    }
    await prepareNotifications();
    await startPositions(onPosition, onError);
  }

  Future<void> prepareNotifications() async {
    if (kIsWeb) return;
    if (!_initialized) {
      await _notifications.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_bus'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      );
      _initialized = true;
    }
    final bool? allowed;
    if (defaultTargetPlatform == TargetPlatform.android) {
      allowed = await _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } else {
      allowed = await _notifications
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true, badge: false);
    }
    if (allowed == false) throw Exception('하차 알림을 받으려면 설정에서 알림 권한을 허용해 주세요.');
  }

  Future<void> startPositions(
    void Function(Position) onPosition,
    void Function(Object) onError,
  ) async {
    final LocationSettings settings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 5),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: '이번정류장 · 탑승 안내 중',
          notificationText: '내릴 정류장에 가까워지면 알려드릴게요.',
          notificationIcon: AndroidResource(
            name: 'ic_stat_bus',
            defType: 'drawable',
          ),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else {
      settings = AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        activityType: ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }
    await stop();
    _positions = Geolocator.getPositionStream(locationSettings: settings)
        .listen(onPosition, onError: onError);
  }

  Future<void> alert(
    RideAlert alert,
    String stop, {
    required String currentStop,
    required int remaining,
    String? transferRoute,
  }) async {
    if (kIsWeb) return;
    final message = rideAlertMessage(
      alert,
      stop,
      currentStop: currentStop,
      remaining: remaining,
      transferRoute: transferRoute,
    );
    await _notifications.show(
      3,
      message.title,
      message.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          message.urgent ? 'alighting_v2' : 'stop_progress_v1',
          message.urgent ? '하차·도착 강조 알림' : '정류장 도착 알림',
          channelDescription: message.urgent
              ? '목적지 사전 안내와 긴 진동'
              : '도착 정류장 이름과 남은 정류장 수',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList(
            message.urgent ? [0, 600, 200, 600, 200, 900] : [0, 180],
          ),
          onlyAlertOnce: false,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
        ),
      ),
    );
    if (message.urgent) await HapticFeedback.heavyImpact();
  }

  Future<void> stop() async {
    await _positions?.cancel();
    _positions = null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await _statusChannel.invokeMethod<void>('stop');
    }
    _lastStatus = null;
  }
}
