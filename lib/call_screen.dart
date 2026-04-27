import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:uuid/uuid.dart';
import 'package:webrtc_app/call_controller.dart';
import 'package:webrtc_app/signaling_service.dart';
import 'package:webrtc_app/video_view.dart';
import 'package:webrtc_app/webrtc_service.dart';

class CallScreen extends StatefulWidget {
  final String roomId;
  final bool isCaller;
  final bool isAudioOnly;

  const CallScreen({
    super.key,
    required this.roomId,
    required this.isCaller,
    required this.isAudioOnly,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with TickerProviderStateMixin {
  late final WebRTCService _webrtcService;
  late final AnimationController _pulseController;
  String _statusText = 'Initializing...';
  bool _isInitialized = false;

  bool _callInitStarted = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);
    _initCall();
  }

  Future<void> _initCall() async {
    _callInitStarted = true;

    final userId = const Uuid().v4().substring(0, 8);
    final signaling = SignalingService(roomId: widget.roomId, userId: userId);
    _webrtcService = WebRTCService(signalingService: signaling);
    _webrtcService.addListener(_onServiceUpdate);

    await signaling.joinRoom();

    if (!mounted) return;

    signaling.onPeerJoined = () {
      if (!mounted) return;
      setState(() => _statusText = 'Peer joined! Connecting...');
    };
    signaling.onPeerLeft = () {
      if (!mounted) return;
      setState(() => _statusText = 'Peer disconnected');
    };
    signaling.listenForPeers();

    // FIX: Receiver হলে initialize এর আগেই listenForOffer শুরু করো
    // এতে offer miss হওয়ার race condition দূর হয়
    if (!widget.isCaller) {
      _webrtcService.waitForOffer();
    }

    await _webrtcService.initialize(audioOnly: widget.isAudioOnly);

    if (!mounted) return;

    setState(() {
      _isInitialized = true;
      _statusText = widget.isCaller
          ? 'Waiting for peer to join...'
          : 'Waiting for offer...';
    });

    if (widget.isCaller) {
      await _webrtcService.createOffer();

      if (!mounted) return;

      setState(() => _statusText = 'Offer sent, waiting for answer...');
    }
    // Receiver এর জন্য waitForOffer() উপরে আগেই call হয়ে গেছে
  }

  void _onServiceUpdate() {
    if (!mounted) return;
    setState(() {
      switch (_webrtcService.callState) {
        case CallState.connecting:
          _statusText = 'Connecting...';
          break;
        case CallState.connected:
          _statusText = 'Connected ✅';
          _pulseController.stop();
          break;
        case CallState.ended:
          _statusText = 'Call ended';
          break;
        case CallState.idle:
          break;
      }
    });
  }

  Future<void> _endCall() async {
    await _webrtcService.endCall();
    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    if (_callInitStarted) {
      _webrtcService.removeListener(_onServiceUpdate);
      _webrtcService.dispose();
    }
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ── Remote Video (full screen) ──────────────────────
          if (!widget.isAudioOnly && _isInitialized)
            ValueListenableBuilder<MediaStream?>(
              valueListenable: _webrtcService.remoteStreamNotifier,
              builder: (context, stream, _) {
                if (stream != null) {
                  return _RemoteVideoBackground(
                    renderer: _webrtcService.remoteRenderer,
                  );
                }
                return const SizedBox.shrink();
              },
            )
          else if (widget.isAudioOnly)
            _AudioOnlyBackground(
              isConnected: _webrtcService.callState == CallState.connected,
              pulseController: _pulseController,
            ),

          // ── Top Bar ─────────────────────────────────────────
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new,
                          color: Colors.white,
                        ),
                        onPressed: _endCall,
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Room: ${widget.roomId}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            AnimatedBuilder(
                              animation: _pulseController,
                              builder: (context, _) => Text(
                                _statusText,
                                style: TextStyle(
                                  color:
                                      _webrtcService.callState ==
                                          CallState.connected
                                      ? Colors.greenAccent
                                      : Colors.white70.withValues(
                                          alpha:
                                              0.5 +
                                              _pulseController.value * 0.5,
                                        ),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: widget.isAudioOnly
                              ? Colors.purple.withValues(alpha: 0.7)
                              : Colors.blue.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          widget.isAudioOnly ? '🎙️ Audio' : '🎥 Video',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Local Video PiP ───────────────────────────
                if (!widget.isAudioOnly && _isInitialized)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: LocalVideoPip(
                      renderer: _webrtcService.localRenderer,
                      isCameraOff: _webrtcService.isCameraOff,
                      onSwitchCamera: _webrtcService.switchCamera,
                    ),
                  ),
              ],
            ),
          ),

          // ── Controls ─────────────────────────────────────────
          if (_isInitialized)
            Align(
              alignment: Alignment.bottomCenter,
              child: CallControls(
                isMuted: _webrtcService.isMuted,
                isCameraOff: _webrtcService.isCameraOff,
                isAudioOnly: widget.isAudioOnly,
                onToggleMute: _webrtcService.toggleMute,
                onToggleCamera: _webrtcService.toggleCamera,
                onSwitchCamera: _webrtcService.switchCamera,
                onEndCall: _endCall,
              ),
            ),
        ],
      ),
    );
  }
}

// ── Remote video full-screen background ───────────────────────────────────

class _RemoteVideoBackground extends StatelessWidget {
  final RTCVideoRenderer renderer;
  const _RemoteVideoBackground({required this.renderer});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: RTCVideoView(
        renderer,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        mirror: false,
      ),
    );
  }
}

// ── Audio-only background ──────────────────────────────────────────────────

class _AudioOnlyBackground extends StatelessWidget {
  final bool isConnected;
  final AnimationController pulseController;
  const _AudioOnlyBackground({
    required this.isConnected,
    required this.pulseController,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1A0040), Color(0xFF0D0D2B)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Center(
        child: AnimatedBuilder(
          animation: pulseController,
          builder: (context, _) => Container(
            width: 140 + (isConnected ? 0 : pulseController.value * 20),
            height: 140 + (isConnected ? 0 : pulseController.value * 20),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF6C63FF), Color(0xFF48CAE4)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6C63FF).withValues(alpha: 0.5),
                  blurRadius: 30 + pulseController.value * 20,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: const Icon(
              Icons.person_rounded,
              color: Colors.white,
              size: 60,
            ),
          ),
        ),
      ),
    );
  }
}
