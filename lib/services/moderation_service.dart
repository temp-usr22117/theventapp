import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/report_reason.dart';

class BlockedUser {
  final String uid;
  final String username;

  const BlockedUser({
    required this.uid,
    required this.username,
  });
}

/// Handles content reporting and per-user blocking backed by Firestore.
class ModerationService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String? get _currentUid => _auth.currentUser?.uid;

  CollectionReference<Map<String, dynamic>> _blockedRef(String uid) =>
      _db.collection('users').doc(uid).collection('blocked');

  CollectionReference<Map<String, dynamic>> _reportedRef(String uid) =>
      _db.collection('users').doc(uid).collection('reported');

  static String reportKey({required String postId, String? replyId}) =>
      replyId == null ? postId : '${postId}_$replyId';

  /// Returns the set of user IDs the current user has blocked.
  Future<Set<String>> getBlockedUserIds() async {
    try {
      final uid = _currentUid;
      if (uid == null) return {};
      final snapshot = await _blockedRef(uid).get();
      return snapshot.docs.map((doc) => doc.id).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Returns blocked users with stored display usernames for management UI.
  Future<List<BlockedUser>> getBlockedUsers() async {
    try {
      final uid = _currentUid;
      if (uid == null) return [];
      final snapshot = await _blockedRef(uid)
          .orderBy('blocked_at', descending: true)
          .get();
      return snapshot.docs.map((doc) {
        final data = doc.data();
        return BlockedUser(
          uid: doc.id,
          username: (data['username'] as String?) ?? 'Anonymous user',
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Blocks [targetUserId] for the current user so their vents and replies
  /// are hidden.
  Future<bool> blockUser({
    required String targetUserId,
    String? username,
  }) async {
    try {
      final uid = _currentUid;
      if (uid == null || uid == targetUserId) return false;
      await _blockedRef(uid).doc(targetUserId).set({
        'username': username ?? 'Anonymous user',
        'blocked_at': FieldValue.serverTimestamp(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Unblocks [targetUserId] for the current user.
  Future<bool> unblockUser(String targetUserId) async {
    try {
      final uid = _currentUid;
      if (uid == null) return false;
      await _blockedRef(uid).doc(targetUserId).delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Returns keys of vents/replies the current user has already reported.
  Future<Set<String>> getReportedKeys() async {
    try {
      final uid = _currentUid;
      if (uid == null) return {};
      final snapshot = await _reportedRef(uid).get();
      return snapshot.docs.map((doc) => doc.id).toSet();
    } catch (_) {
      return {};
    }
  }

  /// Submits a moderation report and records it under the reporter's private
  /// `reported` subcollection so the item stays hidden for them immediately.
  Future<Map<String, dynamic>> reportContent({
    required String targetType,
    required String postId,
    String? replyId,
    required String targetUserId,
    required ReportReason reason,
    String details = '',
  }) async {
    try {
      final uid = _currentUid;
      if (uid == null) {
        return {
          'success': false,
          'message': 'You must be logged in to submit a report.',
        };
      }

      final trimmedDetails = details.trim();
      final key = reportKey(postId: postId, replyId: replyId);

      final batch = _db.batch();
      final reportDoc = _db.collection('reports').doc();
      batch.set(reportDoc, {
        'reporter_id': uid,
        'target_type': targetType,
        'post_id': postId,
        if (replyId != null) 'reply_id': replyId,
        'target_user_id': targetUserId,
        'reason': reason.key,
        if (trimmedDetails.isNotEmpty) 'details': trimmedDetails,
        'status': 'open',
        'created_at': FieldValue.serverTimestamp(),
      });
      batch.set(_reportedRef(uid).doc(key), {
        'post_id': postId,
        if (replyId != null) 'reply_id': replyId,
        'reason': reason.key,
        'reported_at': FieldValue.serverTimestamp(),
      });
      await batch.commit();

      return {
        'success': true,
        'message': 'Report submitted. Thanks for helping keep TheVent safe.',
      };
    } catch (_) {
      return {
        'success': false,
        'message': 'Could not submit report. Please try again.',
      };
    }
  }
}
