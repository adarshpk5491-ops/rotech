import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rotech/main.dart';
import 'package:rotech/config.dart';

void main() {
  test('compares numeric release tags', () {
    expect(newer('v1.10.0', '1.9.9'), isTrue);
    expect(newer('v1.0.0', '1.0.0'), isFalse);
    expect(newer('2.0.0-rc1', '1.0.0'), isFalse);
    expect(newer('0.9.7', '1.0.0'), isFalse);
    expect(validRepo('robot/remote'), isTrue);
    expect(validRepo('bad/url/foo'), isFalse);
  });
  testWidgets('drive interlock, battery, mapping, heartbeat and stop', (
    tester,
  ) async {
    final sent = <List<int>>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'send') sent.add(call.arguments);
      return null;
    });
    Future<void> event(String name, dynamic arg) async {
      await messenger.handlePlatformMessage(
        'rotech',
        const StandardMethodCodec().encodeMethodCall(MethodCall(name, arg)),
        (_) {},
      );
      await tester.pump();
    }

    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = Config()
      ..auto = false
      ..haptic = false;
    c.mapping[0] = 1;
    await tester.pumpWidget(Rotech(c));
    final up = find.byIcon(Icons.arrow_upward_rounded);
    await tester.tap(up);
    expect(sent, isEmpty);
    await event('status', 'Connected');
    await event('battery', 72);
    expect(find.text('72%'), findsOneWidget);
    final hold = await tester.startGesture(tester.getCenter(up));
    await tester.pump(const Duration(milliseconds: 210));
    expect(sent.length, 3);
    expect(sent.last, [66, 50]);
    await hold.up();
    await tester.pump();
    expect(sent.last, [83, 0]);
    final left = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.arrow_back_rounded)),
    );
    expect(sent.last, [76, 50]);
    await tester.tapAt(tester.getCenter(find.text('STOP')));
    final stoppedCount = sent.length;
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.last, [83, 0]);
    expect(sent.length, stoppedCount);
    await left.up();
    final again = await tester.startGesture(tester.getCenter(up));
    await event('status', 'Disconnected');
    final disconnectedCount = sent.length;
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent.length, disconnectedCount);
    expect(find.text('72%'), findsNothing);
    await again.up();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Button assignments'), findsOneWidget);
  });
}
