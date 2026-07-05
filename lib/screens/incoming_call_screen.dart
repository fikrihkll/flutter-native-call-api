import 'package:flutter/material.dart';
import 'package:voip_call/pigeon/voip_api.g.dart';
import 'package:voip_call/voip_call_handler.dart';

class IncomingCallScreen extends StatelessWidget {
  const IncomingCallScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: ValueListenableBuilder<CallInfo?>(
        valueListenable: VoipCallHandler.instance.incomingCall,
        builder: (context, callInfo, _) {
          if (callInfo == null) return const SizedBox.shrink();
          return _IncomingCallView(callInfo: callInfo);
        },
      ),
    );
  }
}

class _IncomingCallView extends StatelessWidget {
  const _IncomingCallView({required this.callInfo});
  final CallInfo callInfo;

  String get _initials {
    final parts = callInfo.callerName.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return callInfo.callerName.isNotEmpty
        ? callInfo.callerName[0].toUpperCase()
        : '?';
  }

  @override
  Widget build(BuildContext context) {
    final handler = VoipCallHandler.instance;

    return Scaffold(
      backgroundColor: const Color(0xFF0D0D1A),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            // Caller avatar
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF00C896), Color(0xFF007A5E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00C896).withAlpha(80),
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
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              callInfo.callerName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              callInfo.callerNumber,
              style: const TextStyle(color: Colors.white54, fontSize: 16),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text(
                'Incoming call',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
            const Spacer(flex: 3),
            // Action buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _ActionButton(
                    icon: Icons.call_end,
                    color: const Color(0xFFE53935),
                    label: 'Reject',
                    onPressed: () => handler.rejectCall(callInfo.callId),
                  ),
                  _ActionButton(
                    icon: Icons.call,
                    color: const Color(0xFF00C896),
                    label: 'Answer',
                    onPressed: () => handler.answerCall(callInfo.callId),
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

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onPressed,
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(
                  color: color.withAlpha(100),
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 32),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
      ],
    );
  }
}
