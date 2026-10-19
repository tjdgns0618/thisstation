import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const releaseRepository = 'tjdgns0618/thisstation-releases';

class AppRelease {
  final String version, notes, url, sha256;
  final int build, size;
  const AppRelease({
    required this.version,
    required this.build,
    required this.notes,
    required this.url,
    required this.sha256,
    required this.size,
  });

  static AppRelease? parse(Map<String, dynamic> json, int installedBuild) {
    if (json['draft'] != false || json['prerelease'] != false) return null;
    final tag = json['tag_name'] as String? ?? '';
    final match = RegExp(r'^v(\d+\.\d+\.\d+)\+(\d+)$').firstMatch(tag);
    if (match == null) return null;
    final build = int.tryParse(match[2]!) ?? 0;
    if (build <= installedBuild) return null;
    for (final asset in (json['assets'] as List? ?? [])) {
      if (asset is! Map ||
          asset['name'] != 'thisstation.apk' ||
          asset['state'] != 'uploaded') {
        continue;
      }
      final url = asset['browser_download_url'] as String? ?? '';
      final expected =
          'https://github.com/$releaseRepository/releases/download/${Uri.encodeComponent(tag)}/thisstation.apk';
      // GitHub may leave '+' unescaped in browser_download_url.
      if (Uri.tryParse(url)?.toString() != expected &&
          url != expected.replaceAll('%2B', '+')) {
        continue;
      }
      final digest = asset['digest'] as String? ?? '';
      final size = asset['size'];
      if (!RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest) ||
          size is! int ||
          size <= 0 ||
          size > 300 * 1024 * 1024) {
        continue;
      }
      return AppRelease(
        version: match[1]!,
        build: build,
        notes: (json['body'] as String? ?? '').trim(),
        url: url,
        sha256: digest.substring(7),
        size: size,
      );
    }
    return null;
  }
}

class AppUpdateService {
  static const channel = MethodChannel('thisstation/app_update');
  final http.Client client;
  AppUpdateService({http.Client? client}) : client = client ?? http.Client();
  Future<AppRelease?> check() async {
    final info = await channel.invokeMapMethod<String, dynamic>('info');
    final build = (info?['versionCode'] as num).toInt();
    final response = await client
        .get(
          Uri.https(
            'api.github.com',
            '/repos/$releaseRepository/releases/latest',
          ),
          headers: {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw Exception('최신 버전을 확인하지 못했습니다. 잠시 후 다시 시도해 주세요.');
    }
    return AppRelease.parse(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      build,
    );
  }

  void dispose() => client.close();
}

class AppUpdateDialog extends StatefulWidget {
  final AppRelease release;
  const AppUpdateDialog({super.key, required this.release});
  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  bool _busy = false;
  double? _progress;
  String? _path, _message;
  @override
  void initState() {
    super.initState();
    AppUpdateService.channel.setMethodCallHandler((call) async {
      if (call.method == 'progress' && mounted) {
        setState(
          () => _progress = (call.arguments as num).toDouble().clamp(0, 1),
        );
      }
    });
  }

  @override
  void dispose() {
    AppUpdateService.channel.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _install() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final release = widget.release;
      _path ??= await AppUpdateService.channel.invokeMethod<String>(
        'download',
        {
          'url': release.url,
          'sha256': release.sha256,
          'size': release.size,
          'versionCode': release.build,
        },
      );
      if (_path == null) throw Exception('설치 파일을 저장하지 못했습니다.');
      final outcome = await AppUpdateService.channel.invokeMethod<String>(
        'install',
        {'path': _path},
      );
      if (!mounted) return;
      setState(
        () => _message = outcome == 'permission'
            ? '설정에서 ‘이 출처의 앱 설치 허용’을 켜고 돌아오면 설치 화면이 열립니다.'
            : 'Android 설치 화면에서 업데이트를 눌러 주세요. 취소했다면 아래 버튼으로 다시 열 수 있습니다.',
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _path = null;
          _progress = null;
          _message = error is PlatformException
              ? error.message
              : '업데이트를 진행하지 못했습니다. 네트워크를 확인한 뒤 다시 시도해 주세요.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text('새 버전 ${widget.release.version}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '최신 버전으로 업데이트할까요?\n약 ${(widget.release.size / 1024 / 1024).ceil()}MB를 다운로드합니다. 모바일 데이터가 사용될 수 있습니다.',
            ),
            if (widget.release.notes.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                widget.release.notes.length > 2000
                    ? '${widget.release.notes.substring(0, 2000)}…'
                    : widget.release.notes,
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress),
              const SizedBox(height: 8),
              Text(
                _progress == null
                    ? '다운로드 준비 중…'
                    : '다운로드 및 파일 확인 중… ${(_progress! * 100).round()}%',
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(_message!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('나중에'),
        ),
        FilledButton(
          onPressed: _busy ? null : _install,
          child: Text(_path == null ? '업데이트' : '설치 화면 열기'),
        ),
      ],
    ),
  );
}
