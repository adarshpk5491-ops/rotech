import 'dart:typed_data' show BytesBuilder;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart' show bridge;

const repo = 'adarshpk5491-ops/rotech';
final firmware = ValueNotifier<String?>(null);
final progress = ValueNotifier<int?>(null);
bool newer(String tag, String installed) {
  List<int>? parts(String s) {
    if (!RegExp(r'^v?\d+\.\d+\.\d+$').hasMatch(s)) return null;
    return s.replaceFirst('v', '').split('.').map(int.parse).toList();
  }

  final a = parts(tag), b = parts(installed);
  if (a == null || b == null) return false;
  for (int i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

Future<Uint8List> download(Uri uri, int limit) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'Rotech-Android');
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('GitHub returned ${res.statusCode}');
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 20))) {
      if (data.length + chunk.length > limit) throw const FormatException();
      data.add(chunk);
    }
    return data.takeBytes();
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> latest() async => jsonDecode(
  utf8.decode(
    await download(
      Uri.https('api.github.com', '/repos/$repo/releases/latest'),
      512000,
    ),
  ),
) as Map<String, dynamic>;

String? assetUrl(Map<String, dynamic> release, String name) {
  final expected =
      'https://github.com/$repo/releases/download/${release['tag_name']}/$name';
  return (release['assets'] as List).any(
        (a) => a['browser_download_url'] == expected,
      )
      ? expected
      : null;
}

class RobotUpdate extends StatefulWidget {
  const RobotUpdate({super.key});
  @override
  State<RobotUpdate> createState() => _RobotUpdateState();
}

class _RobotUpdateState extends State<RobotUpdate> {
  String message = '';
  bool working = false;
  void status(String value) {
    if (mounted) setState(() => message = value);
  }

  Future<void> run() async {
    final installed = firmware.value;
    if (installed == null) {
      status(
        'Connect a robot with OTA firmware. Older boards need a USB flash first.',
      );
      return;
    }
    setState(() => working = true);
    status('Checking firmware…');
    try {
      final release = await latest();
      final assets = (release['assets'] as List).where(
        (a) => RegExp(r'^Rotech-ESP32-\d+\.\d+\.\d+\.bin$').hasMatch(a['name']),
      );
      if (assets.isEmpty) {
        status('No ESP32 image in the latest release.');
        return;
      }
      final asset = assets.first;
      final String name = asset['name'];
      final version = name.substring('Rotech-ESP32-'.length, name.length - 4);
      if (!newer(version, installed)) {
        status('Firmware v$installed is up to date.');
        return;
      }
      final url = assetUrl(release, name);
      final String digest = asset['digest'] ?? '';
      if (url == null || !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) {
        throw const FormatException();
      }
      status('Downloading firmware v$version…');
      final image = await download(Uri.parse(url), 0x1e0000);
      if (!mounted ||
          image.length != asset['size'] ||
          image.length < 1024 ||
          firmware.value != installed) {
        throw const FormatException();
      }
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Install firmware v$version?'),
          content: const Text(
            'Keep the robot stationary and powered. Hold BOOT on the ESP32 while tapping Install. Release BOOT when transfer begins. Keep this screen open.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Install'),
            ),
          ],
        ),
      );
      if (yes != true) {
        status('Update cancelled');
        return;
      }
      if (!mounted || firmware.value != installed) {
        throw const FormatException();
      }
      progress.value = 0;
      status('Release BOOT once progress starts.');
      await bridge.invokeMethod('ota', {
        'hash': digest.substring(7),
        'image': image,
      });
      status('Verified. Release BOOT and reconnect after restart.');
    } on PlatformException catch (e) {
      status(e.message ?? 'Transfer interrupted');
    } catch (_) {
      status('Could not load firmware. Check Bluetooth and internet.');
    } finally {
      progress.value = null;
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: firmware,
    builder: (_, v, child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(v == null ? 'ESP32 • Awaiting OTA-capable robot' : 'ESP32 • v$v'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: working ? null : run,
          icon: const Icon(Icons.memory),
          label: const Text('Check ESP32 firmware'),
        ),
        if (message.isNotEmpty) Text(message),
        ValueListenableBuilder<int?>(
          valueListenable: progress,
          builder: (_, p, child) => p == null
              ? const SizedBox.shrink()
              : Column(
                  children: [
                    LinearProgressIndicator(value: p / 100),
                    Text('$p%'),
                  ],
                ),
        ),
      ],
    ),
  );
}
