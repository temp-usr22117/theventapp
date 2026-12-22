import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/mood.dart';
import '../models/post_model.dart';
import '../models/reply_model.dart';

/// A single paginated page of vents from Firestore.
class PostPage {
  final List<PostModel> posts;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;

  const PostPage({
    required this.posts,
    required this.lastDocument,
    required this.hasMore,
  });

  static const PostPage empty = PostPage(
    posts: [],
    lastDocument: null,
    hasMore: false,
  );
}

class PostService {
  static const int defaultPageSize = 20;

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  Future<String?> _getCurrentUserId() async => _auth.currentUser?.uid;

  Future<Map<String, dynamic>?> _getCurrentUserProfile() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;

    final doc = await _db.collection('users').doc(uid).get();
    return doc.data();
  }

  String? _isoOrNull(dynamic value) =>
      value is Timestamp ? value.toDate().toIso8601String() : null;

  CollectionReference<Map<String, dynamic>> _savedRef(String uid) =>
      _db.collection('users').doc(uid).collection('saved');

  /// Builds a [PostModel] from a post document, resolving liked/saved state
  /// in parallel so each card costs at most one round-trip.
  Future<PostModel> _toPostModel(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    required String? currentUserId,
    bool? isSavedOverride,
  }) async {
    final data = doc.data() ?? const <String, dynamic>{};

    bool isLiked = false;
    bool isSaved = isSavedOverride ?? false;

    if (currentUserId != null) {
      final futures = <Future<DocumentSnapshot<Map<String, dynamic>>>>[
        doc.reference.collection('likes').doc(currentUserId).get(),
        if (isSavedOverride == null) _savedRef(currentUserId).doc(doc.id).get(),
      ];
      final results = await Future.wait(futures);
      isLiked = results[0].exists;
      if (isSavedOverride == null && results.length > 1) {
        isSaved = results[1].exists;
      }
    }

    final createdAt = data['created_at'] is Timestamp
        ? (data['created_at'] as Timestamp).toDate().toIso8601String()
        : DateTime.now().toIso8601String();

    return PostModel.fromMap({
      'id': doc.id,
      'content': data['content'] ?? '',
      'user_id': data['user_id'] ?? '',
      'likes_count': data['likes_count'] ?? 0,
      'reply_count': data['reply_count'] ?? 0,
      'is_hidden': data['is_hidden'] == true,
      'created_at': createdAt,
      'mood': data['mood'],
      'edited_at': _isoOrNull(data['edited_at']),
      'users': {
        'username': data['username'] ?? 'Unknown',
        'profile_picture_url': data['profile_picture_url'],
      },
      'is_liked': isLiked,
      'is_saved': isSaved,
    });
  }

  /// Resolves a list of post documents in parallel (bounded by page size).
  Future<List<PostModel>> _resolvePosts(
    List<DocumentSnapshot<Map<String, dynamic>>> docs, {
    required String? currentUserId,
    bool? isSavedOverride,
  }) {
    return Future.wait(
      docs.map(
        (doc) => _toPostModel(
          doc,
          currentUserId: currentUserId,
          isSavedOverride: isSavedOverride,
        ),
      ),
    );
  }

  /// Loads one paginated slice of vents ordered newest-first.
  ///
  /// Uses bounded per-page parallel lookups for like/save state so read cost
  /// scales with [limit] instead of the total number of posts or saves.
  Future<PostPage> getPostsPage({
    int limit = defaultPageSize,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    Set<String> blockedUserIds = const {},
    Set<String> reportedKeys = const {},
  }) async {
    try {
      final currentUserId = await _getCurrentUserId();

      Query<Map<String, dynamic>> query = _db
          .collection('posts')
          .orderBy('created_at', descending: true)
          .limit(limit);

      if (startAfter != null) {
        query = query.startAfterDocument(startAfter);
      }

      final snapshot = await query.get();
      if (snapshot.docs.isEmpty) {
        return PostPage.empty;
      }

      final visibleDocs = snapshot.docs.where((doc) {
        final data = doc.data();
        if (data['is_hidden'] == true) return false;
        final authorId = data['user_id'] as String?;
        if (authorId != null && blockedUserIds.contains(authorId)) {
          return false;
        }
        if (reportedKeys.contains(doc.id)) return false;
        return true;
      }).toList();

      final posts = await _resolvePosts(
        visibleDocs,
        currentUserId: currentUserId,
      );

      return PostPage(
        posts: posts,
        lastDocument: snapshot.docs.last,
        hasMore: snapshot.docs.length == limit,
      );
    } catch (_) {
      return PostPage.empty;
    }
  }

  Future<List<PostModel>> getPosts() async {
    final page = await getPostsPage();
    return page.posts;
  }

  // Get all vents posted by a specific user
  Future<List<PostModel>> getUserPosts(String userId) async {
    try {
      final currentUserId = await _getCurrentUserId();

      final snapshot = await _db
          .collection('posts')
          .where('user_id', isEqualTo: userId)
          .get();

      final posts = await _resolvePosts(
        snapshot.docs,
        currentUserId: currentUserId,
      );

      // Sort by newest first
      posts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return posts;
    } catch (_) {
      return [];
    }
  }

  /// IDs of the vents the current user has bookmarked (empty if signed out).
  Future<Set<String>> getSavedPostIds() async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) return {};
      final snapshot = await _savedRef(uid).get();
      return snapshot.docs.map((d) => d.id).toSet();
    } catch (_) {
      return {};
    }
  }

  /// The current user's bookmarked vents, most recently saved first.
  /// Vents that were deleted since saving are skipped and their bookmark
  /// is cleaned up.
  Future<List<PostModel>> getSavedPosts({
    Set<String> blockedUserIds = const {},
    Set<String> reportedKeys = const {},
  }) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) return [];

      final savedSnap =
          await _savedRef(uid).orderBy('saved_at', descending: true).get();

      final postDocs = await Future.wait(
        savedSnap.docs.map((s) => _db.collection('posts').doc(s.id).get()),
      );

      final visibleDocs = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (var i = 0; i < postDocs.length; i++) {
        final doc = postDocs[i];
        if (!doc.exists) {
          // The vent was deleted by its author; drop the stale bookmark.
          savedSnap.docs[i].reference.delete().catchError((_) {});
          continue;
        }
        final data = doc.data();
        if (data?['is_hidden'] == true) continue;
        final authorId = data?['user_id'] as String?;
        if (authorId != null && blockedUserIds.contains(authorId)) continue;
        if (reportedKeys.contains(doc.id)) continue;
        visibleDocs.add(doc);
      }

      return _resolvePosts(
        visibleDocs,
        currentUserId: uid,
        isSavedOverride: true,
      );
    } catch (_) {
      return [];
    }
  }

  /// Bookmarks or un-bookmarks [post] for the current user.
  /// Returns the resulting saved state (unchanged if the write failed).
  Future<bool> toggleSave(PostModel post) => setSaved(post, !post.isSaved);

  /// Sets the bookmark state of [post] to [saved]. Returns the resulting
  /// state: [saved] on success, `!saved` if the write failed. Safe to call
  /// after optimistically updating `post.isSaved`.
  Future<bool> setSaved(PostModel post, bool saved) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) return !saved;

      final ref = _savedRef(uid).doc(post.id);
      if (saved) {
        await ref.set({
          'post_id': post.id,
          'saved_at': FieldValue.serverTimestamp(),
        });
      } else {
        await ref.delete();
      }
      return saved;
    } catch (_) {
      return !saved;
    }
  }

  // Delete a post and its subcollections (author only)
  Future<Map<String, dynamic>> deletePost(String postId) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) {
        return {'success': false, 'message': 'You must be logged in to delete.'};
      }

      final postRef = _db.collection('posts').doc(postId);
      final doc = await postRef.get();
      if (!doc.exists) {
        return {'success': false, 'message': 'Vent not found.'};
      }

      final data = doc.data();
      if (data?['user_id'] != uid) {
        return {
          'success': false,
          'message': 'You can only delete your own vents.'
        };
      }

      // Delete subcollections (replies & likes)
      try {
        final repliesSnap = await postRef.collection('replies').get();
        for (final r in repliesSnap.docs) {
          await r.reference.delete();
        }
      } catch (_) {}

      try {
        final likesSnap = await postRef.collection('likes').get();
        for (final l in likesSnap.docs) {
          await l.reference.delete();
        }
      } catch (_) {}

      await postRef.delete();

      return {'success': true, 'message': 'Vent deleted successfully.'};
    } catch (e) {
      return {'success': false, 'message': 'Failed to delete vent: $e'};
    }
  }

  // Edit a post's content / mood and stamp it as edited (author only)
  Future<Map<String, dynamic>> updatePost({
    required String postId,
    required String content,
    Mood? mood,
  }) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) {
        return {'success': false, 'message': 'You must be logged in to edit.'};
      }

      final postRef = _db.collection('posts').doc(postId);
      final doc = await postRef.get();
      if (!doc.exists) {
        return {'success': false, 'message': 'Vent not found.'};
      }

      if (doc.data()?['user_id'] != uid) {
        return {'success': false, 'message': 'You can only edit your own vents.'};
      }

      await postRef.update({
        'content': content,
        'mood': mood?.key ?? FieldValue.delete(),
        'edited_at': FieldValue.serverTimestamp(),
      });

      return {'success': true, 'message': 'Vent updated.'};
    } catch (_) {
      return {
        'success': false,
        'message': 'Could not update vent. Please try again.'
      };
    }
  }

  Future<Map<String, dynamic>> createPost({
    required String content,
    Mood? mood,
  }) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) {
        return {'success': false, 'message': 'You must be logged in to post.'};
      }

      final profile = await _getCurrentUserProfile();
      if (profile == null) {
        return {'success': false, 'message': 'User profile not found.'};
      }

      await _db.collection('posts').add({
        'user_id': uid,
        'username': profile['username'] ?? 'Unknown',
        'profile_picture_url': profile['profile_picture_url'],
        'content': content,
        'likes_count': 0,
        'reply_count': 0,
        'is_hidden': false,
        'created_at': FieldValue.serverTimestamp(),
        if (mood != null) 'mood': mood.key,
      });

      return {'success': true, 'message': 'Vent posted successfully!'};
    } catch (_) {
      return {
        'success': false,
        'message': 'Something went wrong. Please try again.'
      };
    }
  }

  /// Sets the like state for [post] idempotently to [targetLiked].
  /// Returns [targetLiked] on success, or `!targetLiked` if the write failed
  /// so callers can reliably roll back optimistic UI updates.
  Future<bool> toggleLike(PostModel post, {bool? targetLiked}) async {
    final desired = targetLiked ?? !post.isLiked;
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) return !desired;

      final postRef = _db.collection('posts').doc(post.id);
      final likeRef = postRef.collection('likes').doc(uid);

      await _db.runTransaction((tx) async {
        final likeSnap = await tx.get(likeRef);
        final postSnap = await tx.get(postRef);

        final currentLikes =
            (postSnap.data()?['likes_count'] as num?)?.toInt() ?? 0;

        if (desired) {
          if (!likeSnap.exists) {
            tx.set(likeRef, {
              'user_id': uid,
              'created_at': FieldValue.serverTimestamp(),
            });
            if (postSnap.exists) {
              tx.update(postRef, {'likes_count': currentLikes + 1});
            }
          }
        } else {
          if (likeSnap.exists) {
            tx.delete(likeRef);
            // Avoid writing 0 -> 0 (rejected by strict ±1 counter rules).
            if (postSnap.exists && currentLikes > 0) {
              tx.update(postRef, {'likes_count': currentLikes - 1});
            }
          }
        }
      });

      return desired;
    } catch (_) {
      return !desired;
    }
  }

  Future<List<ReplyModel>> getReplies(String postId) async {
    try {
      final snapshot = await _db
          .collection('posts')
          .doc(postId)
          .collection('replies')
          .orderBy('created_at', descending: false)
          .get();

      return snapshot.docs.map((doc) {
        final data = doc.data();

        final createdAt = data['created_at'] is Timestamp
            ? (data['created_at'] as Timestamp).toDate().toIso8601String()
            : DateTime.now().toIso8601String();

        return ReplyModel.fromMap({
          'id': doc.id,
          'post_id': postId,
          'user_id': data['user_id'] ?? '',
          'content': data['content'] ?? '',
          'created_at': createdAt,
          'users': {
            'username': data['username'] ?? 'Unknown',
            'profile_picture_url': data['profile_picture_url'],
          },
        });
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<Map<String, dynamic>> addReply({
    required String postId,
    required String content,
  }) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) {
        return {'success': false, 'message': 'You must be logged in to reply.'};
      }

      final profile = await _getCurrentUserProfile();
      if (profile == null) {
        return {'success': false, 'message': 'User profile not found.'};
      }

      final postRef = _db.collection('posts').doc(postId);
      final replyRef = postRef.collection('replies').doc();

      await _db.runTransaction((tx) async {
        final postSnap = await tx.get(postRef);
        final currentReplies =
            (postSnap.data()?['reply_count'] as num?)?.toInt() ?? 0;

        tx.set(replyRef, {
          'user_id': uid,
          'username': profile['username'] ?? 'Unknown',
          'profile_picture_url': profile['profile_picture_url'],
          'content': content,
          'created_at': FieldValue.serverTimestamp(),
        });
        tx.update(postRef, {'reply_count': currentReplies + 1});
      });

      return {'success': true, 'message': 'Reply added!'};
    } catch (_) {
      return {
        'success': false,
        'message': 'Something went wrong. Please try again.'
      };
    }
  }

  // Delete a reply (author only)
  Future<Map<String, dynamic>> deleteReply({
    required String postId,
    required String replyId,
  }) async {
    try {
      final uid = await _getCurrentUserId();
      if (uid == null) {
        return {'success': false, 'message': 'You must be logged in to delete.'};
      }

      final postRef = _db.collection('posts').doc(postId);
      final replyRef = postRef.collection('replies').doc(replyId);

      final doc = await replyRef.get();
      if (!doc.exists) {
        return {'success': false, 'message': 'Reply not found.'};
      }

      if (doc.data()?['user_id'] != uid) {
        return {
          'success': false,
          'message': 'You can only delete your own replies.'
        };
      }

      await _db.runTransaction((tx) async {
        final postSnap = await tx.get(postRef);
        final currentReplies =
            (postSnap.data()?['reply_count'] as num?)?.toInt() ?? 0;

        tx.delete(replyRef);
        if (postSnap.exists && currentReplies > 0) {
          tx.update(postRef, {'reply_count': currentReplies - 1});
        }
      });

      return {'success': true, 'message': 'Reply deleted successfully.'};
    } catch (e) {
      return {'success': false, 'message': 'Failed to delete reply: $e'};
    }
  }
}