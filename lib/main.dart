import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'updates.dart';
import 'lock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final c = Config();
  await c.load();
  runApp(Rotech(c));
}

class Rotech extends StatefulWidget {
  const Rotech(this.c, {super.key});
  final Config c;
  @override
  State<Rotech> createState() => _RotechState();
}

class _RotechState extends State<Rotech> with WidgetsBindingObserver {
  Config get c => widget.c;
  Color get accent => colors[c.icon];
  String status = 'Offline';
  int? battery, pressed, pointer;
  Timer? heartbeat;
  bool get online => status == 'Connected';
  bool get busy => status == 'Scanning' || status == 'Connecting';
  final nav = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bridge.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'status') {
        firmware.value = null;
        stop(send: false);
        setState(() {
          status = call.arguments;
          battery = null;
        });
      } else if (call.method == 'progress') {
        progress.value = call.arguments;
      } else if (call.method == 'version' && online) {
        firmware.value = call.arguments;
      } else if (call.method == 'battery' && online) {
        final n = call.arguments as int;
        setState(() => battery = n <= 100 ? n : null);
      }
    });
    if (c.auto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) check(nav.currentState!.overlay!.context, automatic: true);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stop();
  }

  @override
  void dispose() {
    heartbeat?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> check(BuildContext ctx, {bool automatic = false}) async {
    try {
      final release = await latest();
      final String tag = release['tag_name'];
      final apk = (release['assets'] as List).where(
        (a) => RegExp(r'^Rotech-[\d.]+(-debug)?\.apk$').hasMatch(a['name']),
      );
      final url = apk.isEmpty ? null : assetUrl(release, apk.first['name']);
      if (!ctx.mounted ||
          automatic && (online || busy || nav.currentState!.canPop())) {
        return;
      }
      if (!newer(tag, c.version)) {
        if (!automatic) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(content: Text('Installed v${c.version}  •  Latest $tag')),
          );
        }
        return;
      }
      final open = await showDialog<bool>(
        context: ctx,
        builder: (d) => AlertDialog(
          title: const Text('Update available'),
          content: Text('Rotech $tag is available. You have v${c.version}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: Text(url == null ? 'View release' : 'Download APK'),
            ),
          ],
        ),
      );
      if (open == true) {
        await bridge.invokeMethod(
          'open',
          url ?? 'https://github.com/$repo/releases/tag/$tag',
        );
      }
    } catch (_) {
      if (!automatic && ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not check GitHub. Verify the repository and public releases.',
            ),
          ),
        );
      }
    }
  }

  Future<void> call(String method, [Object? arg]) async {
    try {
      await bridge.invokeMethod(method, arg);
    } on PlatformException {
      if (mounted) {
        stop(send: false);
        setState(() => status = 'Bluetooth error');
      }
    }
  }

  void transmit() => call(
    'send',
    Uint8List.fromList([
      pressed == null ? 83 : c.mapping[pressed!].codeUnitAt(0),
      pressed == null ? 0 : c.speed,
      if (pressed != null &&
          firmware.value != null &&
          !codes.contains(c.mapping[pressed!]))
        codes.codeUnitAt(pressed!),
    ]),
  );
  void start(int i, int id) {
    if (!online || pressed != null || progress.value != null) return;
    setState(() {
      pressed = i;
      pointer = id;
    });
    if (c.haptic) HapticFeedback.selectionClick();
    transmit();
    heartbeat = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => transmit(),
    );
  }

  void stop({bool send = true}) {
    heartbeat?.cancel();
    setState(() {
      pressed = null;
      pointer = null;
    });
    if (send && online) transmit();
  }

  Widget pad(int i, IconData arrow, {bool drive = false}) {
    final active = pressed == i;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Semantics(
          label: '${actions[i]} button, hold for ${c.describe(i)}',
          button: true,
          enabled: online,
          child: LayoutBuilder(
            builder: (_, limits) => Listener(
              onPointerDown: (e) => start(i, e.pointer),
              onPointerUp: (e) {
                if (e.pointer == pointer) stop();
              },
              onPointerCancel: (e) {
                if (e.pointer == pointer) stop();
              },
              onPointerMove: (e) {
                if (e.pointer == pointer &&
                    !Rect.fromLTWH(
                      0,
                      0,
                      limits.maxWidth,
                      drive ? 66 : 54,
                    ).contains(e.localPosition)) {
                  stop();
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 80),
                height: drive ? 66 : 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active
                      ? accent
                      : drive
                      ? const Color(0xff203448)
                      : const Color(0xff213042),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: active ? accent : const Color(0xff344659),
                  ),
                ),
                child: Icon(
                  arrow,
                  size: drive ? 34 : 29,
                  color: active
                      ? bg
                      : online
                      ? accent
                      : muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget label(String name) => Text(
    name,
    style: const TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 11,
      letterSpacing: 1.5,
      color: muted,
    ),
  );
  Widget box(Widget child) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: panel,
      borderRadius: BorderRadius.circular(24),
    ),
    child: child,
  );
  Widget arm(int offset, String name) => Expanded(
    child: Column(
      children: [
        label(name),
        const SizedBox(height: 8),
        Row(
          children: [
            pad(offset, Icons.keyboard_arrow_up_rounded),
            pad(offset + 1, Icons.keyboard_arrow_down_rounded),
          ],
        ),
      ],
    ),
  );
  Widget drivePanel() => box(
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            label('DRIVE'),
            const Spacer(),
            Text(
              pressed == null ? 'Hold to move' : c.describe(pressed!),
              style: TextStyle(color: accent, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 312),
            child: Column(
              children: [
                Row(
                  children: [
                    const Spacer(),
                    pad(0, Icons.arrow_upward_rounded, drive: true),
                    const Spacer(),
                  ],
                ),
                Row(
                  children: [
                    pad(2, Icons.arrow_back_rounded, drive: true),
                    Expanded(
                      child: Listener(
                        onPointerDown: (_) => stop(),
                        child: Container(
                          height: 66,
                          margin: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: const Color(0xffff646e),
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.stop_rounded, color: bg, size: 26),
                              Text(
                                'STOP',
                                style: TextStyle(
                                  color: bg,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    pad(3, Icons.arrow_forward_rounded, drive: true),
                  ],
                ),
                Row(
                  children: [
                    const Spacer(),
                    pad(1, Icons.arrow_downward_rounded, drive: true),
                    const Spacer(),
                  ],
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            label('SPEED'),
            Expanded(
              child: Slider(
                min: 10,
                max: 100,
                divisions: 18,
                value: c.speed.toDouble(),
                onChanged: (v) => setState(() => c.speed = v.round()),
                onChangeEnd: (_) => c.save(),
              ),
            ),
            Text(
              '${c.speed}%',
              style: TextStyle(color: accent, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ],
    ),
  );
  Widget articulation() => box(
    Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            arm(4, 'L ARM'),
            const SizedBox(width: 12),
            arm(6, 'R ARM'),
          ],
        ),
        const Divider(height: 24, color: Color(0xff2d4051)),
        Row(
          children: [
            pad(8, Icons.chevron_left_rounded),
            Expanded(child: Center(child: label('HEAD'))),
            pad(9, Icons.chevron_right_rounded),
          ],
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: nav,
    debugShowCheckedModeBanner: false,
    title: 'Rotech',
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        primary: accent,
        surface: panel,
      ),
    ),
    home: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final wide = bounds.maxWidth >= 680;
            return Listener(
              onPointerDown: (event) {
                if (pointer != null && event.pointer != pointer) {
                  stop();
                }
              },
              child: SingleChildScrollView(
                child: Center(
                  child: Container(
                    constraints: BoxConstraints(maxWidth: wide ? 900 : 480),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            c.photo != null
                                ? CircleAvatar(
                                    radius: 18,
                                    backgroundImage: MemoryImage(c.photo!),
                                  )
                                : Icon(
                                    Icons.smart_toy_rounded,
                                    size: 34,
                                    color: accent,
                                  ),
                            const SizedBox(width: 10),
                            const Text(
                              'ROTECH',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 23,
                                letterSpacing: 2,
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              Icons.battery_5_bar_rounded,
                              color: (battery ?? 100) < 20
                                  ? Colors.orange
                                  : accent,
                              size: 21,
                            ),
                            Text(battery == null ? '— %' : '$battery%'),
                            IconButton(
                              tooltip: 'Settings',
                              onPressed: () async {
                                stop();
                                if (!await unlock(context, exists: c.locked) ||
                                    !context.mounted) {
                                  return;
                                }
                                c.locked = true;
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        ValueListenableBuilder<int?>(
                                          valueListenable: progress,
                                          child: Settings(
                                            c,
                                            () => setState(() {}),
                                            (ctx) => check(ctx),
                                          ),
                                          builder: (_, p, child) => PopScope(
                                            canPop: p == null,
                                            child: child!,
                                          ),
                                        ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.settings_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [accent.withValues(alpha: .15), panel],
                            ),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: accent.withValues(alpha: .22),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                online
                                    ? Icons.bluetooth_connected
                                    : Icons.bluetooth,
                                color: accent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Rotech ESP32',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    Text(
                                      status,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: online ? accent : muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton(
                                onPressed: () {
                                  stop();
                                  call(
                                    online || busy ? 'disconnect' : 'connect',
                                  );
                                },
                                child: Text(
                                  online
                                      ? 'Disconnect'
                                      : busy
                                      ? 'Cancel'
                                      : 'Connect',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: drivePanel()),
                              const SizedBox(width: 14),
                              Expanded(child: articulation()),
                            ],
                          )
                        else ...[
                          drivePanel(),
                          const SizedBox(height: 14),
                          articulation(),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          online
                              ? 'Release to stop  •  One control at a time'
                              : 'Connect to enable motion controls',
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
