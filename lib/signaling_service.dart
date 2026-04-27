import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Handles WebRTC signaling via Firebase Realtime Database.
/// Both peers write/read SDP offers, answers, and ICE candidates
/// under a shared room key.
class SignalingService {
  final String roomId;
  final String userId;

  SignalingService({required this.roomId, required this.userId});

  late final DatabaseReference _roomRef = FirebaseDatabase.instance.ref(
    'rooms/$roomId',
  );

  // ─── Callbacks ────────────────────────────────────────────────────────────
  Function(RTCSessionDescription)? onRemoteOffer;
  Function(RTCSessionDescription)? onRemoteAnswer;
  Function(RTCIceCandidate)? onRemoteIceCandidate;
  Function()? onPeerJoined;
  Function()? onPeerLeft;

  StreamSubscription? _offerSub;
  StreamSubscription? _answerSub;
  StreamSubscription? _candidateSub;
  StreamSubscription? _peerSub;

  // ─── Send ─────────────────────────────────────────────────────────────────

  Future<void> sendOffer(RTCSessionDescription offer) async {
    await _roomRef.child('offer').set({
      'sdp': offer.sdp,
      'type': offer.type,
      'from': userId,
    });
  }

  Future<void> sendAnswer(RTCSessionDescription answer) async {
    await _roomRef.child('answer').set({
      'sdp': answer.sdp,
      'type': answer.type,
      'from': userId,
    });
  }

  Future<void> sendIceCandidate(RTCIceCandidate candidate) async {
    await _roomRef.child('candidates/$userId').push().set({
      'candidate': candidate.candidate,
      'sdpMid': candidate.sdpMid,
      'sdpMLineIndex': candidate.sdpMLineIndex,
    });
  }

  Future<void> joinRoom() async {
    await _roomRef.child('peers/$userId').set({
      'joined': DateTime.now().millisecondsSinceEpoch,
    });

    // Clean up when this user disconnects
    await _roomRef.child('peers/$userId').onDisconnect().remove();
  }

  Future<void> leaveRoom() async {
    await _roomRef.child('peers/$userId').remove();
    // Clean up candidates
    await _roomRef.child('candidates/$userId').remove();
  }

  // ─── Listen ───────────────────────────────────────────────────────────────

  void listenForOffer() {
    _offerSub = _roomRef.child('offer').onValue.listen((event) {
      final data = event.snapshot.value as Map?;
      if (data != null && data['from'] != userId) {
        final offer = RTCSessionDescription(data['sdp'], data['type']);
        onRemoteOffer?.call(offer);
      }
    });
  }

  void listenForAnswer() {
    _answerSub = _roomRef.child('answer').onValue.listen((event) {
      final data = event.snapshot.value as Map?;
      if (data != null && data['from'] != userId) {
        final answer = RTCSessionDescription(data['sdp'], data['type']);
        onRemoteAnswer?.call(answer);
      }
    });
  }

  void listenForIceCandidates() {
    final Set<String> _seenKeys = {};

    _candidateSub = _roomRef.child('candidates').onChildAdded.listen((event) {
      final peerId = event.snapshot.key;
      if (peerId == userId) return;

      final Map candidates = event.snapshot.value as Map? ?? {};
      candidates.forEach((key, value) {
        final uid = '$peerId/$key';
        if (_seenKeys.contains(uid)) return; // skip replayed candidates
        _seenKeys.add(uid);

        final c = RTCIceCandidate(
          value['candidate'],
          value['sdpMid'],
          value['sdpMLineIndex'],
        );
        onRemoteIceCandidate?.call(c);
      });
    });
  }

  void listenForPeers() {
    _peerSub = _roomRef.child('peers').onValue.listen((event) {
      final data = event.snapshot.value as Map?;
      if (data == null) return;
      // If there are 2 peers and one is us, someone else joined
      final others = data.keys.where((k) => k != userId).toList();
      if (others.isNotEmpty) {
        onPeerJoined?.call();
      } else {
        onPeerLeft?.call();
      }
    });
  }

  void dispose() {
    _offerSub?.cancel();
    _answerSub?.cancel();
    _candidateSub?.cancel();
    _peerSub?.cancel();
  }
}
