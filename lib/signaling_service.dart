import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Handles WebRTC signaling via Firebase Realtime Database.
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
  StreamSubscription? _peerSub;
  StreamSubscription? _candidatesSub;

  // seen keys — duplicate candidates ignore করতে
  final Set<String> _seenCandidateKeys = {};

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
    debugPrint('📤 ICE candidate: ${candidate.candidate}');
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
    await _roomRef.child('peers/$userId').onDisconnect().remove();
  }

  Future<void> leaveRoom() async {
    await _roomRef.child('peers/$userId').remove();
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

  // FIX: onChildAdded এর বদলে onValue ব্যবহার করা হয়েছে।
  // onChildAdded শুধু নতুন data আসলে trigger হয়, কিন্তু
  // যদি candidates আগে থেকেই Firebase এ থাকে তাহলে miss হয়।
  // onValue সবসময় current snapshot দেয়, তাই কোনো candidate miss হয় না।
  void listenForIceCandidates() {
    _candidatesSub = _roomRef.child('candidates').onValue.listen((event) {
      final allPeers = event.snapshot.value as Map?;
      if (allPeers == null) return;

      for (final peerId in allPeers.keys) {
        if (peerId == userId) continue;

        final candidatesMap = allPeers[peerId] as Map?;
        if (candidatesMap == null) continue;

        for (final entry in candidatesMap.entries) {
          final key = entry.key as String;
          final uid = '$peerId/$key';

          // duplicate check
          if (_seenCandidateKeys.contains(uid)) continue;
          _seenCandidateKeys.add(uid);

          final value = entry.value as Map?;
          if (value == null) continue;

          final candidate = RTCIceCandidate(
            value['candidate'],
            value['sdpMid'],
            value['sdpMLineIndex'],
          );
          debugPrint('📥 Received ICE from $peerId: ${value['candidate']}');
          onRemoteIceCandidate?.call(candidate);
        }
      }
    });
  }

  void listenForPeers() {
    _peerSub = _roomRef.child('peers').onValue.listen((event) {
      final data = event.snapshot.value as Map?;
      if (data == null) return;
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
    _peerSub?.cancel();
    _candidatesSub?.cancel();
    _seenCandidateKeys.clear();
  }
}
