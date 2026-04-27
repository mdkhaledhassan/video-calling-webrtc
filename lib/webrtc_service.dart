import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'signaling_service.dart';

enum CallState { idle, connecting, connected, ended }

class WebRTCService extends ChangeNotifier {
  final SignalingService signalingService;

  final remoteStreamNotifier = ValueNotifier<MediaStream?>(null);

  WebRTCService({required this.signalingService});

  // ─── Renderers ────────────────────────────────────────────────────────────
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();

  // ─── State ────────────────────────────────────────────────────────────────
  CallState callState = CallState.idle;
  bool isMuted = false;
  bool isCameraOff = false;
  bool isAudioOnly = false;
  bool isFrontCamera = true;

  MediaStream? _localStream;
  RTCPeerConnection? _peerConnection;

  // ─── Guards & Buffers ─────────────────────────────────────────────────────
  bool _answerApplied = false;
  bool _offerApplied = false;
  RTCSessionDescription? _pendingOffer;

  // ─── ICE / STUN config ────────────────────────────────────────────────────
  static const Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  // ─── Initialization ───────────────────────────────────────────────────────

  Future<void> initialize({bool audioOnly = false}) async {
    isAudioOnly = audioOnly;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    await _getUserMedia();
    await _createPeerConnection();
    _setupSignaling();
  }

  Future<void> _getUserMedia() async {
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': isAudioOnly
          ? false
          : {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
            },
    };

    _localStream = await navigator.mediaDevices.getUserMedia(constraints);
    localRenderer.srcObject = _localStream;
    notifyListeners();
  }

  Future<void> _createPeerConnection() async {
    // Reset guards on every new peer connection
    _answerApplied = false;
    _offerApplied = false;

    _peerConnection = await createPeerConnection(_iceConfig);

    _localStream?.getTracks().forEach((track) {
      _peerConnection!.addTrack(track, _localStream!);
    });

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams[0];
        remoteStreamNotifier.value =
            event.streams[0]; // triggers ValueListenableBuilder
        callState = CallState.connected;
        notifyListeners();
      }
    };

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate != null) {
        signalingService.sendIceCandidate(candidate);
      }
    };

    _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
      debugPrint('ICE state: $state');
      if (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        callState = CallState.ended;
        notifyListeners();
      }
    };

    // Drain buffered offer if it arrived before peer connection was ready
    if (_pendingOffer != null) {
      debugPrint('Applying buffered offer...');
      final offer = _pendingOffer!;
      _pendingOffer = null;
      await _applyOffer(offer);
    }
  }

  void _setupSignaling() {
    signalingService.onRemoteIceCandidate = (candidate) {
      _peerConnection?.addCandidate(candidate);
    };

    // Caller side: receive answer
    signalingService.onRemoteAnswer = (answer) async {
      if (_answerApplied) {
        debugPrint('Ignoring duplicate answer');
        return;
      }

      final signalingState = await _peerConnection?.signalingState;
      if (signalingState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
        debugPrint('Ignoring answer — wrong signaling state: $signalingState');
        return;
      }

      _answerApplied = true;
      await _peerConnection?.setRemoteDescription(answer);
      callState = CallState.connected;
      notifyListeners();
    };

    // Callee side: receive offer
    signalingService.onRemoteOffer = (offer) async {
      if (_offerApplied) {
        debugPrint('Ignoring duplicate offer');
        return;
      }

      // Buffer the offer if peer connection isn't ready yet
      if (_peerConnection == null) {
        debugPrint('Peer connection not ready — buffering offer');
        _pendingOffer = offer;
        return;
      }

      await _applyOffer(offer);
    };

    signalingService.listenForIceCandidates();
  }

  // Extracted so it can be called from both _setupSignaling and _createPeerConnection
  Future<void> _applyOffer(RTCSessionDescription offer) async {
    if (_offerApplied) return;

    final signalingState = await _peerConnection?.signalingState;
    if (signalingState != RTCSignalingState.RTCSignalingStateStable) {
      debugPrint('Cannot apply offer — wrong signaling state: $signalingState');
      return;
    }

    _offerApplied = true;
    await _peerConnection?.setRemoteDescription(offer);
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    await signalingService.sendAnswer(answer);
    callState = CallState.connecting;
    notifyListeners();
  }

  // ─── Call Flow ────────────────────────────────────────────────────────────

  /// Call this on the CALLER side
  Future<void> createOffer() async {
    callState = CallState.connecting;
    notifyListeners();

    // Register listener BEFORE sending offer to avoid race condition
    signalingService.listenForAnswer();

    final offer = await _peerConnection!.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': !isAudioOnly,
    });
    await _peerConnection!.setLocalDescription(offer);
    await signalingService.sendOffer(offer);
  }

  /// Call this on the CALLEE side
  /// Always call AFTER initialize() so peer connection exists
  void waitForOffer() {
    signalingService.listenForOffer();
  }

  // ─── Controls ─────────────────────────────────────────────────────────────

  void toggleMute() {
    isMuted = !isMuted;
    _localStream?.getAudioTracks().forEach((track) {
      track.enabled = !isMuted;
    });
    notifyListeners();
  }

  void toggleCamera() {
    isCameraOff = !isCameraOff;
    _localStream?.getVideoTracks().forEach((track) {
      track.enabled = !isCameraOff;
    });
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final videoTrack = _localStream?.getVideoTracks().firstOrNull;
    if (videoTrack != null) {
      await Helper.switchCamera(videoTrack);
      isFrontCamera = !isFrontCamera;
      notifyListeners();
    }
  }

  // ─── Teardown ─────────────────────────────────────────────────────────────

  Future<void> endCall() async {
    _pendingOffer = null;
    _answerApplied = false;
    _offerApplied = false;
    await _localStream?.dispose();
    await _peerConnection?.close();
    _peerConnection = null;
    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
    callState = CallState.ended;
    await signalingService.leaveRoom();
    signalingService.dispose();
    remoteStreamNotifier.value = null;
    remoteStreamNotifier.dispose();
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    await endCall();
    localRenderer.dispose();
    remoteRenderer.dispose();
    super.dispose();
  }
}
