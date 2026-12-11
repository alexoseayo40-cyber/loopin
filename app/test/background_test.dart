// Loopin — seguir sonando con la app en segundo plano
// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/engine/engine_controller.dart';
import 'package:loopin/l10n/language.dart';
import 'package:loopin/l10n/strings.dart';
import 'package:loopin_engine/loopin_engine.dart';

import 'support.dart';

const _bg = MethodChannel('loopin/background');

/// Lo que la app le dice a Android sobre seguir sonando («set»).
final List<Map<Object?, Object?>> _sent = [];

void _mockBackground() {
  _sent.clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_bg, (
    call,
  ) async {
    if (call.method == 'set') _sent.add(call.arguments as Map<Object?, Object?>);
    return null;
  });
}

Future<EngineController> _open(
  WidgetTester tester,
  FakeEngine engine,
  Map<String, String> prefs,
) async {
  prefs.putIfAbsent('playMode', () => 'advanced');
  mockPlatform(prefs);
  _mockBackground();
  final c = EngineController(engine: engine);
  await c.startAudio();
  await tester.pump(const Duration(milliseconds: 100));
  return c;
}

Future<void> _lifecycle(WidgetTester tester, List<AppLifecycleState> states) async {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pump(const Duration(milliseconds: 100));
}

const _leave = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
const _back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

void main() {
  tearDown(() => AppLanguage.useForTests('es'));

  testWidgets('sonando, al salir de la app sigue sonando y Android lo sabe', (tester) async {
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing);
    final c = await _open(tester, engine, {});
    // Antes de salir, Android ya sabe que suena (lo necesita al salir)
    expect(_sent.last['on'], isTrue);
    expect(_sent.last['text'], startsWith('Sonando'));
    expect(_sent.last['stop'], 'Parar');
    await _lifecycle(tester, _leave);
    expect(c.wantRunning, isTrue, reason: 'el audio no se apaga');
    expect(engine.calls, isNot(contains('pause')));
    await _lifecycle(tester, _back);
    expect(c.wantRunning, isTrue);
    c.stopAudio();
    expect(_sent.last['on'], isFalse);
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('parado, al salir se apaga el audio y vuelve al volver', (tester) async {
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing, playing: false);
    final c = await _open(tester, engine, {});
    expect(_sent.last['on'], isFalse);
    await _lifecycle(tester, _leave);
    expect(c.wantRunning, isFalse);
    await _lifecycle(tester, _back);
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.wantRunning, isTrue);
    c.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('«Parar» de la notificación para ya y apaga el audio', (tester) async {
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing);
    final c = await _open(tester, engine, {});
    await _lifecycle(tester, _leave);
    expect(c.wantRunning, isTrue);
    // Android manda «stop» por el canal
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      'loopin/background',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('stop')),
      (_) {},
    );
    expect(engine.calls, contains('stopNow'));
    // El motor ya no suena: la app apaga el audio y Android cierra el servicio
    engine.next = fakeStatus(LoopState.playing, playing: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.wantRunning, isFalse);
    expect(_sent.last['on'], isFalse);
    // Al volver, el audio se enciende otra vez (parado)
    await _lifecycle(tester, _back);
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.wantRunning, isTrue);
    c.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('fuera de la app, si termina de parar (en el 1, fundido), se apaga', (tester) async {
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing);
    final c = await _open(tester, engine, {});
    await _lifecycle(tester, _leave);
    engine.next = fakeStatus(LoopState.playing, playing: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.wantRunning, isFalse);
    expect(_sent.last['on'], isFalse);
    await _lifecycle(tester, _back);
    c.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('la notificación va en el idioma de la app', (tester) async {
    AppLanguage.useForTests('de');
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing);
    final c = await _open(tester, engine, {});
    expect(_sent.last['stop'], 'Stoppen');
    expect(_sent.last['text'], startsWith('Wiedergabe'));
    expect(tr.backgroundPlaying(''), 'Wiedergabe');
    c.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('el permiso de las notificaciones se pide una sola vez', (tester) async {
    final prefs = <String, String>{};
    final engine = FakeEngine()..next = fakeStatus(LoopState.playing, playing: false);
    final c = await _open(tester, engine, prefs);
    expect(platformCalls.where((m) => m.method == 'requestNotifications'), hasLength(1));
    expect(prefs['notificationsAsked'], '1');
    c.stopAudio();
    await c.startAudio();
    expect(platformCalls.where((m) => m.method == 'requestNotifications'), hasLength(1));
    c.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
    // Otra vez la app (ya se pidió en una vez anterior): no se pide
    final c2 = await _open(tester, FakeEngine(), prefs);
    expect(platformCalls.where((m) => m.method == 'requestNotifications'), isEmpty);
    c2.stopAudio();
    await tester.pump(const Duration(milliseconds: 400));
    c2.dispose();
  });
}
