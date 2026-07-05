import 'dart:async';
import 'package:flutter/material.dart';
import 'package:voip_call/pigeon/voip_api.g.dart';
import 'package:voip_call/voip_call_handler.dart';

class OngoingCallScreen extends StatefulWidget {
  const OngoingCallScreen({super.key});

  @override
  State<OngoingCallScreen> createState() => _OngoingCallScreenState();
}

class _OngoingCallScreenState extends State<OngoingCallScreen> {
  final _handler = VoipCallHandler.instance;
  Timer? _timer;
  int _seconds = 0;
  bool _timerRunning = false;

  @override
  void initState() {
    super.initState();
    _handler.callState.addListener(_onStateChanged);
    _onStateChanged();
  }

  void _onStateChanged() {
    final state = _handler.callState.value;
    if (state == 'ACTIVE' && !_timerRunning) {
      _timerRunning = true;
      // Seed the label immediately (from the anchor when present, else 0).
      _seconds = _elapsedFromAnchor() ?? 0;
      // Tick every second to refresh the label. When native supplies a connect
      // timestamp (Android) the value is derived from it, so it self-corrects after
      // backgrounding / engine restart and stays in lockstep with the notification
      // chronometer. Without one (iOS, which uses CallKit's own timer) it falls back
      // to simple accumulation.
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds = _elapsedFromAnchor() ?? _seconds + 1);
      });
    }
  }

  /// Elapsed seconds computed from the native connect timestamp, or null when
  /// none was supplied (iOS) so the caller falls back to accumulation.
  int? _elapsedFromAnchor() {
    final connectedAt = _handler.callConnectedAtMillis.value;
    if (connectedAt == null) return null;
    final elapsedMs = DateTime.now().millisecondsSinceEpoch - connectedAt;
    return elapsedMs > 0 ? elapsedMs ~/ 1000 : 0;
  }

  @override
  void dispose() {
    _handler.callState.removeListener(_onStateChanged);
    _timer?.cancel();
    super.dispose();
  }

  String get _duration {
    final m = _seconds ~/ 60;
    final s = _seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get _initials {
    final call = _handler.currentCall;
    if (call == null) return '?';
    final parts = call.callerName.trim().split(' ');
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return call.callerName.isNotEmpty ? call.callerName[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: ValueListenableBuilder<CallInfo?>(
        valueListenable: _handler.incomingCall,
        builder: (context, incoming, _) {
          return ValueListenableBuilder<CallInfo?>(
            valueListenable: _handler.outgoingCall,
            builder: (context, outgoing, _) {
              final call = incoming ?? outgoing;
              if (call == null) return const SizedBox.shrink();
              return _buildBody(call);
            },
          );
        },
      ),
    );
  }

  Widget _buildBody(CallInfo call) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            // State badge
            ValueListenableBuilder<String>(
              valueListenable: _handler.callState,
              builder: (context, state, _) => _StateBadge(state: state),
            ),
            const SizedBox(height: 32),
            // Avatar
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF4F6EF7), Color(0xFF2A3FA8)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF4F6EF7).withAlpha(80),
                    blurRadius: 24,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  _initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              call.callerName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              call.callerNumber,
              style: const TextStyle(color: Colors.white54, fontSize: 15),
            ),
            const SizedBox(height: 12),
            // Duration timer (only shown when ACTIVE)
            ValueListenableBuilder<String>(
              valueListenable: _handler.callState,
              builder: (context, state, _) {
                if (state != 'ACTIVE') return const SizedBox.shrink();
                return Text(
                  _duration,
                  style: const TextStyle(
                    color: Color(0xFF00C896),
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                );
              },
            ),
            const Spacer(flex: 3),
            // Action row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Mute button
                  ValueListenableBuilder<bool>(
                    valueListenable: _handler.isMuted,
                    builder: (context, muted, _) => _ActionButton(
                      icon: muted ? Icons.mic_off : Icons.mic,
                      color: muted
                          ? Colors.white
                          : Colors.white.withAlpha(30),
                      iconColor: muted ? const Color(0xFF0D0D1A) : Colors.white,
                      label: muted ? 'Unmute' : 'Mute',
                      onPressed: () => _handler.toggleMute(call.callId),
                    ),
                  ),
                  // End call button
                  _ActionButton(
                    icon: Icons.call_end,
                    color: const Color(0xFFE53935),
                    iconColor: Colors.white,
                    label: 'End',
                    onPressed: () => _handler.endCall(call.callId),
                    size: 72,
                  ),
                  // Speaker placeholder (no-op, keeps layout symmetric)
                  _ActionButton(
                    icon: Icons.volume_up_outlined,
                    color: Colors.white.withAlpha(30),
                    iconColor: Colors.white,
                    label: 'Speaker',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StateBadge extends StatelessWidget {
  const _StateBadge({required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      'DIALING' => ('Dialing...', Colors.blue),
      'ACTIVE' => ('Connected', const Color(0xFF00C896)),
      'HELD' => ('On Hold', Colors.purple),
      _ => (state, Colors.white54),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.label,
    required this.onPressed,
    this.size = 60,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onPressed,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
            ),
            child: Icon(icon, color: iconColor, size: size * 0.45),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ],
    );
  }
}
