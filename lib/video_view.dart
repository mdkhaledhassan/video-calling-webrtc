import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Picture-in-picture local camera view (top-left corner)
class LocalVideoPip extends StatelessWidget {
  final RTCVideoRenderer renderer;
  final bool isCameraOff;
  final VoidCallback onSwitchCamera;

  const LocalVideoPip({
    super.key,
    required this.renderer,
    required this.isCameraOff,
    required this.onSwitchCamera,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onSwitchCamera,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 100,
          height: 140,
          color: const Color(0xFF1E1E2E),
          child: isCameraOff
              ? const Center(
                  child: Icon(
                    Icons.videocam_off_rounded,
                    color: Colors.white54,
                    size: 28,
                  ),
                )
              : RTCVideoView(
                  renderer,
                  mirror: true,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
        ),
      ),
    );
  }
}

/// Full-screen remote video view
class RemoteVideoView extends StatelessWidget {
  final RTCVideoRenderer renderer;

  const RemoteVideoView({super.key, required this.renderer});

  @override
  Widget build(BuildContext context) {
    return RTCVideoView(
      renderer,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      mirror: false,
    );
  }
}
