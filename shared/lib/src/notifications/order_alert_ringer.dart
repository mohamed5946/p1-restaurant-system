import 'dart:async';
import 'dart:ffi';
import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import '../models/domain_models.dart';

/// Branch approval window: a new customer order rings in the restaurant
/// app until accepted/rejected, and expires after this many minutes
/// (server `acceptDeadlineAt` is authoritative; this is the UI copy).
const int kBranchApprovalWindowMinutes = 10;

/// Platform player seam so start/stop logic is unit-testable.
abstract class OrderAlertPlayer {
  Future<void> start({required String titleAr, required String bodyAr});
  Future<void> stop();
}

/// Native player: Android foreground service (MediaPlayer alarm stream,
/// looping raw WAV + vibration + persistent/full-screen notification) via
/// MethodChannel; Windows `PlaySoundW` loop of the bundled WAV via FFI
/// (no plugin, so the Windows restaurant build stays intact). Other
/// platforms degrade to a repeated system alert cue.
class NativeOrderAlertPlayer implements OrderAlertPlayer {
  static const MethodChannel _channel =
      MethodChannel('com.mohamed.p1/notifications');

  /// Flutter asset path of the WAV, used on Windows only
  /// (e.g. `assets/audio/qadora_order_alert.wav` in the restaurant app).
  final String? windowsWavAssetPath;
  Timer? _fallbackTimer;
  bool _windowsPlaying = false;

  NativeOrderAlertPlayer({this.windowsWavAssetPath});

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  Future<void> start({required String titleAr, required String bodyAr}) async {
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      return;
    }
    if (_isAndroid) {
      try {
        await _channel.invokeMethod<void>('startOrderAlert', <String, dynamic>{
          'title': titleAr,
          'body': bodyAr,
        });
        return;
      } catch (_) {
        // Service/permission failure: fall through to the audible cue so
        // the order is never silent while the app is in the foreground.
      }
    }
    if (_isWindows && windowsWavAssetPath != null && _playWindowsLoop()) {
      return;
    }
    _fallbackTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(SystemSound.play(SystemSoundType.alert));
      unawaited(HapticFeedback.heavyImpact());
    });
    unawaited(SystemSound.play(SystemSoundType.alert));
  }

  @override
  Future<void> stop() async {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    if (_windowsPlaying) {
      _stopWindowsLoop();
    }
    if (_isAndroid) {
      try {
        await _channel.invokeMethod<void>('stopOrderAlert');
      } catch (_) {}
    }
  }

  bool _playWindowsLoop() {
    if (_windowsPlaying) return true;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final wavPath =
          '$exeDir\\data\\flutter_assets\\${windowsWavAssetPath!.replaceAll('/', '\\')}';
      if (!File(wavPath).existsSync()) return false;
      _windowsPlaying = _Winmm.playLoop(wavPath);
      return _windowsPlaying;
    } catch (_) {
      return false;
    }
  }

  void _stopWindowsLoop() {
    try {
      _Winmm.stop();
    } catch (_) {}
    _windowsPlaying = false;
  }
}

/// Minimal winmm PlaySoundW binding (SND_FILENAME | SND_ASYNC | SND_LOOP).
class _Winmm {
  static DynamicLibrary? _lib;

  static bool playLoop(String wavPath) {
    _lib ??= DynamicLibrary.open('winmm.dll');
    final playSound = _lib!.lookupFunction<
        Int32 Function(Pointer<Uint16>, Pointer<Void>, Uint32),
        int Function(Pointer<Uint16>, Pointer<Void>, int)>('PlaySoundW');
    final malloc = DynamicLibrary.open('msvcrt.dll').lookupFunction<
        Pointer<Void> Function(IntPtr),
        Pointer<Void> Function(int)>('malloc');
    final units = wavPath.codeUnits;
    final buffer = malloc((units.length + 1) * 2).cast<Uint16>();
    for (var i = 0; i < units.length; i++) {
      buffer[i] = units[i];
    }
    buffer[units.length] = 0;
    const sndAsync = 0x0001;
    const sndLoop = 0x0008;
    const sndFilename = 0x00020000;
    // Buffer intentionally leaked for the process lifetime: PlaySound with
    // SND_ASYNC reads the filename asynchronously.
    return playSound(buffer, nullptr, sndFilename | sndAsync | sndLoop) != 0;
  }

  static void stop() {
    _lib ??= DynamicLibrary.open('winmm.dll');
    final playSound = _lib!.lookupFunction<
        Int32 Function(Pointer<Uint16>, Pointer<Void>, Uint32),
        int Function(Pointer<Uint16>, Pointer<Void>, int)>('PlaySoundW');
    playSound(nullptr.cast<Uint16>(), nullptr, 0);
  }
}

/// Single-stream ringer state machine.
///
/// Rings while at least one unhandled order id is present; updating the
/// set (more/fewer orders) only refreshes the notification text — the
/// native player is never restarted, so streams never overlap. Stops
/// immediately when the set empties (handled / claimed / cancelled /
/// expired / offline / logout).
class OrderAlertRinger {
  final OrderAlertPlayer player;
  Set<String> _activeIds = const <String>{};
  bool _ringing = false;
  String _lastTitleAr = '';
  String _lastBodyAr = '';

  OrderAlertRinger(this.player);

  bool get isRinging => _ringing;
  Set<String> get activeIds => Set<String>.unmodifiable(_activeIds);

  Future<void> sync({
    required Set<String> activeIds,
    required String titleAr,
    required String bodyAr,
  }) async {
    final sameIds = activeIds.length == _activeIds.length &&
        activeIds.containsAll(_activeIds);
    _activeIds = Set<String>.from(activeIds);
    if (activeIds.isEmpty) {
      if (_ringing) {
        _ringing = false;
        _lastTitleAr = '';
        _lastBodyAr = '';
        await player.stop();
      }
      return;
    }
    if (_ringing && sameIds && titleAr == _lastTitleAr && bodyAr == _lastBodyAr) {
      return;
    }
    _ringing = true;
    _lastTitleAr = titleAr;
    _lastBodyAr = bodyAr;
    await player.start(titleAr: titleAr, bodyAr: bodyAr);
  }

  Future<void> stop() => sync(
        activeIds: const <String>{},
        titleAr: '',
        bodyAr: '',
      );
}

/// Ready orders a courier should ring for: online, not busy with an
/// active delivery, order still ready, unclaimed or claimed by this
/// courier, and in the courier's branch (when the account has one).
/// Once any courier claims it, it leaves everyone else's ready list /
/// gains another courierId, so their ring stops on the next sync.
Set<String> eligibleReadyOrderIds({
  required List<OrderModel> readyOrders,
  required bool isOnline,
  required bool hasActiveOrder,
  required String? courierId,
  required String? courierBranchId,
}) {
  if (!isOnline || hasActiveOrder) return const <String>{};
  return readyOrders
      .where((o) => o.status == OrderStatus.ready)
      .where((o) =>
          o.courierId == null || o.courierId!.isEmpty || o.courierId == courierId)
      .where((o) =>
          courierBranchId == null ||
          courierBranchId.isEmpty ||
          o.branchId == courierBranchId)
      .map((o) => o.id)
      .toSet();
}
