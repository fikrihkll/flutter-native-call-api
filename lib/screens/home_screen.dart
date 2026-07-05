import 'package:flutter/material.dart';
import 'package:voip_call/voip_call_handler.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _nameController = TextEditingController();
  final _numberController = TextEditingController();
  final _handler = VoipCallHandler.instance;

  /// null = not yet checked. Drives the full-screen-intent permission banner.
  bool? _fsiGranted;
  bool _fsiBannerDismissed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshFsiPermission();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check after the user returns from the system settings screen.
    if (state == AppLifecycleState.resumed) {
      _refreshFsiPermission();
    }
  }

  Future<void> _refreshFsiPermission() async {
    final granted = await _handler.canUseFullScreenIntent();
    if (mounted) setState(() => _fsiGranted = granted);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nameController.dispose();
    _numberController.dispose();
    super.dispose();
  }

  Future<void> _startCall() async {
    final name = _nameController.text.trim();
    final number = _numberController.text.trim();
    if (name.isEmpty || number.isEmpty) return;

    final callId = DateTime.now().millisecondsSinceEpoch.toString();
    await _handler.makeCall(callId, name, number);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A2E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              Text(
                'VoIP Call',
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder<String>(
                valueListenable: _handler.callState,
                builder: (context, state, _) => _StatusChip(state: state),
              ),
              const SizedBox(height: 32),
              if (_fsiGranted == false && !_fsiBannerDismissed)
                _FullScreenIntentBanner(
                  onEnable: _handler.requestFullScreenIntentPermission,
                  onDismiss: () => setState(() => _fsiBannerDismissed = true),
                ),
              const SizedBox(height: 16),
              const Text(
                'New Call',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              _InputField(
                controller: _nameController,
                label: 'Name',
                icon: Icons.person_outline,
                keyboardType: TextInputType.name,
              ),
              const SizedBox(height: 12),
              _InputField(
                controller: _numberController,
                label: 'Phone number',
                icon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _startCall,
                  icon: const Icon(Icons.call, size: 22),
                  label: const Text(
                    'Call',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00C896),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullScreenIntentBanner extends StatelessWidget {
  const _FullScreenIntentBanner({
    required this.onEnable,
    required this.onDismiss,
  });

  final Future<void> Function() onEnable;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF00C896).withAlpha(20),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF00C896).withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_clock_outlined,
                  color: Color(0xFF00C896), size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Show incoming calls on the lock screen',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: onDismiss,
                icon: const Icon(Icons.close, color: Colors.white38, size: 18),
                visualDensity: VisualDensity.compact,
                tooltip: 'Dismiss',
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(left: 30, right: 8),
            child: Text(
              'Allow full-screen notifications so incoming calls can ring and '
              'appear even when your phone is locked. Without it, calls still '
              'arrive as a notification.',
              style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.4),
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 22),
              child: TextButton(
                onPressed: onEnable,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF00C896),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                child: const Text(
                  'Enable',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      'RINGING' => Colors.orange,
      'ACTIVE' => const Color(0xFF00C896),
      'DIALING' => Colors.blue,
      'HELD' => Colors.purple,
      'REJECTED' || 'ENDED' => Colors.red,
      _ => Colors.white24,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(40),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            state,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.controller,
    required this.label,
    required this.icon,
    required this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final TextInputType keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        prefixIcon: Icon(icon, color: Colors.white38),
        filled: true,
        fillColor: Colors.white.withAlpha(15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF00C896), width: 1.5),
        ),
      ),
    );
  }
}
