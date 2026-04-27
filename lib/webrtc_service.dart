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
  bool _isDisposed = false;

  // FIX: ICE candidate buffer — remote description set হওয়ার আগে আসা candidates এখানে রাখা হয়
  final List<RTCIceCandidate> _iceCandidateBuffer = [];

  // ─── ICE / STUN / TURN config ─────────────────────────────────────────────
  static const Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {
        'urls': [
          'turn:openrelay.metered.ca:80',
          'turn:openrelay.metered.ca:443',
          'turn:openrelay.metered.ca:443?transport=tcp',
        ],
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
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
    _answerApplied = false;
    _offerApplied = false;

    _peerConnection = await createPeerConnection(_iceConfig);

    _localStream?.getTracks().forEach((track) {
      _peerConnection!.addTrack(track, _localStream!);
    });

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      debugPrint(
        '✅ onTrack fired — kind: ${event.track.kind}, streams: ${event.streams.length}',
      );
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams[0];
        remoteStreamNotifier.value = event.streams[0];
        callState = CallState.connected;
        notifyListeners();
      }
    };

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate != null) {
        debugPrint('📤 Sending ICE: ${candidate.candidate}');
        signalingService.sendIceCandidate(candidate);
      }
    };

    _peerConnection!.onIceGatheringState = (RTCIceGatheringState state) {
      debugPrint('🔍 ICE gathering: $state');
    };

    _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
      debugPrint('🧊 ICE connection: $state');
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        if (callState != CallState.connected) {
          callState = CallState.connected;
          notifyListeners();
        }
      }
      if (state == RTCIceConnectionState.RTCIceConnectionStateDisconnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        callState = CallState.ended;
        notifyListeners();
      }
    };

    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      debugPrint('🔗 Peer connection: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        callState = CallState.connected;
        notifyListeners();
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        callState = CallState.ended;
        notifyListeners();
      }
    };

    if (_pendingOffer != null) {
      debugPrint('Applying buffered offer...');
      final offer = _pendingOffer!;
      _pendingOffer = null;
      await _applyOffer(offer);
    }
  }

  void _setupSignaling() {
    // FIX: ICE candidate buffer — remote description set না হলে buffer করো
    signalingService.onRemoteIceCandidate = (candidate) async {
      debugPrint('📥 Received ICE: ${candidate.candidate}');

      final sigState = await _peerConnection?.signalingState;
      final hasRemoteDesc =
          sigState == RTCSignalingState.RTCSignalingStateHaveRemoteOffer ||
          sigState == RTCSignalingState.RTCSignalingStateStable;

      if (_peerConnection == null || !hasRemoteDesc) {
        debugPrint('⏳ Buffering ICE candidate (no remote desc yet)');
        _iceCandidateBuffer.add(candidate);
      } else {
        await _peerConnection!.addCandidate(candidate);
      }
    };

    signalingService.onRemoteAnswer = (answer) async {
      if (_answerApplied) {
        debugPrint('Ignoring duplicate answer');
        return;
      }
      final signalingState = await _peerConnection?.signalingState;
      debugPrint('Signaling state on answer: $signalingState');
      if (signalingState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
        debugPrint('Ignoring answer — wrong state: $signalingState');
        return;
      }
      _answerApplied = true;
      await _peerConnection?.setRemoteDescription(answer);
      debugPrint('✅ Remote description (answer) set');
      // FIX: buffer থেকে pending ICE candidates apply করো
      await _flushIceCandidates();
      callState = CallState.connecting;
      notifyListeners();
    };

    signalingService.onRemoteOffer = (offer) async {
      if (_offerApplied) {
        debugPrint('Ignoring duplicate offer');
        return;
      }
      if (_peerConnection == null) {
        debugPrint('Peer connection not ready — buffering offer');
        _pendingOffer = offer;
        return;
      }
      await _applyOffer(offer);
    };

    signalingService.listenForIceCandidates();
  }

  // FIX: buffer থেকে সব ICE candidates apply করার method
  Future<void> _flushIceCandidates() async {
    if (_iceCandidateBuffer.isEmpty) return;
    debugPrint(
      '🔄 Flushing ${_iceCandidateBuffer.length} buffered ICE candidates',
    );
    for (final candidate in _iceCandidateBuffer) {
      await _peerConnection?.addCandidate(candidate);
    }
    _iceCandidateBuffer.clear();
  }

  Future<void> _applyOffer(RTCSessionDescription offer) async {
    if (_offerApplied) return;
    final signalingState = await _peerConnection?.signalingState;
    debugPrint('Signaling state before offer: $signalingState');
    if (signalingState != RTCSignalingState.RTCSignalingStateStable) {
      debugPrint('Cannot apply offer — wrong state: $signalingState');
      return;
    }
    _offerApplied = true;
    await _peerConnection?.setRemoteDescription(offer);
    debugPrint('✅ Remote description (offer) set');
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    await signalingService.sendAnswer(answer);
    debugPrint('✅ Answer sent');
    // FIX: offer apply হওয়ার পরে buffered ICE candidates flush করো
    await _flushIceCandidates();
    callState = CallState.connecting;
    notifyListeners();
  }

  // ─── Call Flow ────────────────────────────────────────────────────────────

  Future<void> createOffer() async {
    callState = CallState.connecting;
    notifyListeners();

    signalingService.listenForAnswer();

    final offer = await _peerConnection!.createOffer();
    await _peerConnection!.setLocalDescription(offer);
    await signalingService.sendOffer(offer);
    debugPrint('✅ Offer created and sent');
  }

  void waitForOffer() {
    signalingService.listenForOffer();
  }

  // ─── Controls ─────────────────────────────────────────────────────────────

  void toggleMute() {
    isMuted = !isMuted;
    _localStream?.getAudioTracks().forEach((t) => t.enabled = !isMuted);
    notifyListeners();
  }

  void toggleCamera() {
    isCameraOff = !isCameraOff;
    _localStream?.getVideoTracks().forEach((t) => t.enabled = !isCameraOff);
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
    if (_isDisposed) return;

    _pendingOffer = null;
    _answerApplied = false;
    _offerApplied = false;
    _iceCandidateBuffer.clear();

    await _localStream?.dispose();
    _localStream = null;

    await _peerConnection?.close();
    _peerConnection = null;

    localRenderer.srcObject = null;
    remoteRenderer.srcObject = null;
    remoteStreamNotifier.value = null;

    callState = CallState.ended;

    await signalingService.leaveRoom();
    signalingService.dispose();

    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;

    await endCall();

    remoteStreamNotifier.dispose();

    localRenderer.dispose();
    remoteRenderer.dispose();
    super.dispose();
  }
}
