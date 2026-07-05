import 'dart:async';

import 'package:flutter/foundation.dart';

/// Simulates the VoIP media (audio/RTP) session for a single call.
///
/// The real OS audio session stays owned by the CallKit (iOS) / Telecom
/// (Android) layer — this stub only fakes the negotiation/media-flow steps with
/// delays and logs so the lifecycle can be observed.
class StubVoipSession {
  StubVoipSession({required this.callId});

  final String callId;

  bool _muted = false;
  bool _flowing = false;

  bool get isFlowing => _flowing;

  /// Mimics SDP negotiation + media start. Returns once media is "flowing".
  Future<void> start() async {
    _log('negotiating');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _flowing = true;
    _log('media-flowing');
  }

  void setMuted(bool muted) {
    _muted = muted;
    _log('muted=$_muted');
  }

  Future<void> stop() async {
    if (!_flowing) return;
    _flowing = false;
    _log('media stopped');
  }

  void _log(String msg) => debugPrint('[StubVoipSession $callId] $msg');
}
