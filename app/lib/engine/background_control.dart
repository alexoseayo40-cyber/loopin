// Loopin — seguir sonando con la app en segundo plano
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Parte de engine_controller.dart (comparte sus campos privados). Mientras
// suena algo (loops, metrónomo, batería o canción), Android sabe que, si se
// sale de la app, tiene que seguir: la actividad arranca entonces un servicio
// con una notificación («Sonando · Sesión…» y «Parar»; ver PlaybackService.kt).
// Con todo parado, al salir se apaga el audio como siempre.
part of 'engine_controller.dart';

/// Lo que se sabe de la app fuera de la pantalla.
class _BackgroundState {
  /// La app no se ve (minimizada, otra app delante, pantalla apagada).
  bool hidden = false;

  /// Lo último que se le dijo a Android (null = nada todavía).
  bool? sentOn;
  String sentText = '';

  /// Ya se ha pedido el permiso de las notificaciones.
  bool notificationsAsked = false;
}

extension BackgroundControl on EngineController {
  static const _bgChannel = MethodChannel('loopin/background');

  /// Escucha «Parar» de la notificación.
  void _initBackground() {
    _bgChannel.setMethodCallHandler((call) async {
      if (call.method == 'stop') stopFromNotification();
      return null;
    });
  }

  /// Algo suena y debe seguir sonando fuera de la app.
  bool get _soundsInBackground => _wantRunning && status.running && status.playing;

  /// En cada consulta al motor: le dice a Android si hay que seguir sonando al
  /// salir y, si la app está fuera y ya no suena nada, apaga el audio.
  void _backgroundTick() {
    final on = _soundsInBackground;
    final text = on ? tr.backgroundPlaying(sessionName) : '';
    if (on != _bg.sentOn || text != _bg.sentText) {
      _bg.sentOn = on;
      _bg.sentText = text;
      unawaited(_sendBackground(on, text));
    }
    if (_bg.hidden && _wantRunning && !status.playing) {
      // Parado desde la notificación (o terminó de parar en el 1 o con fundido)
      stopAudio();
      _resumeOnShow = true;
    }
  }

  Future<void> _sendBackground(bool on, String text) async {
    try {
      await _bgChannel.invokeMethod<void>('set', {
        'on': on,
        'text': text,
        'stop': tr.backgroundStop,
        'channel': tr.backgroundChannel,
      });
    } on PlatformException {
      // sin Android (tests)
    } on MissingPluginException {
      // sin Android (tests)
    }
  }

  /// «Parar» de la notificación: para ya (sin esperar al 1 ni fundido).
  void stopFromNotification() {
    if (!status.running) return;
    _wantPlaying = false;
    _engine.stopPlaying(now: true);
    notifyListeners();
  }

  /// La primera vez que se enciende el audio (Android 13 o superior): el
  /// permiso de las notificaciones, para que se vea la de lo que suena.
  Future<void> _askNotificationsOnce() async {
    if (_bg.notificationsAsked) return;
    _bg.notificationsAsked = true;
    if (await _prefs.get(Prefs.notificationsAsked) == '1') return;
    unawaited(_prefs.set(Prefs.notificationsAsked, '1'));
    try {
      await EngineController._channel.invokeMethod<void>('requestNotifications');
    } on PlatformException {
      // sin Android (tests)
    }
  }
}
