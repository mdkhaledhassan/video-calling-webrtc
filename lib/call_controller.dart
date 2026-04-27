import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

class CallControls extends StatelessWidget {
  final bool isMuted;
  final bool isCameraOff;
  final bool isAudioOnly;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleCamera;
  final VoidCallback onSwitchCamera;
  final VoidCallback onEndCall;

  const CallControls({
    super.key,
    required this.isMuted,
    required this.isCameraOff,
    required this.isAudioOnly,
    required this.onToggleMute,
    required this.onToggleCamera,
    required this.onSwitchCamera,
    required this.onEndCall,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 40, left: 24, right: 24),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        // FIX: withOpacity → withValues
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white12),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 20),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // Mute
          _ControlButton(
            icon: isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: isMuted ? 'Unmute' : 'Mute',
            active: !isMuted,
            onTap: onToggleMute,
          ),

          // Camera toggle (video call only)
          if (!isAudioOnly)
            _ControlButton(
              icon: isCameraOff
                  ? Icons.videocam_off_rounded
                  : Icons.videocam_rounded,
              label: isCameraOff ? 'Show' : 'Hide',
              active: !isCameraOff,
              onTap: onToggleCamera,
            ),

          // End call
          _EndCallButton(onTap: onEndCall),

          // Switch camera (video call only)
          if (!isAudioOnly)
            _ControlButton(
              icon: Icons.flip_camera_ios_rounded,
              label: 'Flip',
              active: true,
              onTap: onSwitchCamera,
            ),

          // FIX: Speaker button এখন সত্যিকার কাজ করে
          const _SpeakerButton(),
        ],
      ),
    );
  }
}

// FIX: Speaker button আলাদা StatefulWidget — নিজের state রাখতে পারে
class _SpeakerButton extends StatefulWidget {
  const _SpeakerButton();

  @override
  State<_SpeakerButton> createState() => _SpeakerButtonState();
}

class _SpeakerButtonState extends State<_SpeakerButton> {
  bool _isSpeakerOn = true;

  Future<void> _toggle() async {
    try {
      await Helper.setSpeakerphoneOn(!_isSpeakerOn);
      setState(() => _isSpeakerOn = !_isSpeakerOn);
    } catch (e) {
      debugPrint('Speaker toggle error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ControlButton(
      icon: _isSpeakerOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
      label: _isSpeakerOn ? 'Speaker' : 'Earpiece',
      active: _isSpeakerOn,
      onTap: _toggle,
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _ControlButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // FIX: withOpacity → withValues
              color: active
                  ? Colors.white.withValues(alpha: 0.15)
                  : Colors.red.withValues(alpha: 0.3),
              border: Border.all(
                color: active
                    ? Colors.white30
                    : Colors.red.withValues(alpha: 0.5),
              ),
            ),
            child: Icon(
              icon,
              color: active ? Colors.white : Colors.redAccent,
              size: 24,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _EndCallButton extends StatelessWidget {
  final VoidCallback onTap;
  const _EndCallButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFFFF3B30), Color(0xFFFF6B6B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  // FIX: withOpacity → withValues
                  color: Colors.red.withValues(alpha: 0.5),
                  blurRadius: 16,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Icon(
              Icons.call_end_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'End',
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
