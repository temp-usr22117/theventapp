import 'package:flutter/material.dart';
import '../models/post_model.dart';
import '../services/moderation_service.dart';
import '../services/post_service.dart';
import '../theme/app_colors.dart';
import '../utils/responsive.dart';
import '../utils/time_ago.dart';
import '../widgets/safety_widgets.dart';
import '../widgets/vent_card.dart';
import '../widgets/vent_widgets.dart';

/// "Saved" tab: the vents the current user has bookmarked, newest save first.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => SavedScreenState();
}

class SavedScreenState extends State<SavedScreen> {
  final PostService _postService = PostService();
  final ModerationService _moderationService = ModerationService();
  List<PostModel> _posts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  /// Reloads the list; called when the tab is (re)selected.
  void loadSaved() => _loadSaved();

  Future<void> _loadSaved({bool showSpinner = true}) async {
    if (showSpinner) setState(() => _isLoading = true);
    final filters = await Future.wait([
      _moderationService.getBlockedUserIds(),
      _moderationService.getReportedKeys(),
    ]);
    final posts = await _postService.getSavedPosts(
      blockedUserIds: filters[0],
      reportedKeys: filters[1],
    );
    if (!mounted) return;
    setState(() {
      _posts = posts;
      _isLoading = false;
    });
  }

  Future<void> _reportPost(PostModel post) async {
    final submission = await showReportSheet(context, targetLabel: 'vent');
    if (submission == null || !mounted) return;

    final result = await _moderationService.reportContent(
      targetType: 'post',
      postId: post.id,
      targetUserId: post.userId,
      reason: submission.reason,
      details: submission.details,
    );
    if (!mounted) return;

    if (result['success'] == true) {
      setState(() => _posts.removeWhere((p) => p.id == post.id));
      showSafetySnackBar(
        context,
        result['message'] as String,
        actionLabel: 'Block',
        onAction: () => _blockAuthor(post, confirm: false),
      );
    } else {
      showSafetySnackBar(
        context,
        result['message'] as String,
        isError: true,
      );
    }
  }

  Future<void> _blockAuthor(PostModel post, {bool confirm = true}) async {
    if (confirm) {
      final confirmed = await showConfirmBlockDialog(
        context,
        username: post.username,
      );
      if (!confirmed || !mounted) return;
    }

    final ok = await _moderationService.blockUser(
      targetUserId: post.userId,
      username: post.username,
    );
    if (!mounted) return;

    if (ok) {
      setState(() => _posts.removeWhere((p) => p.userId == post.userId));
      showSafetySnackBar(context, 'Blocked ${post.username}.');
    } else {
      showSafetySnackBar(
        context,
        'Could not block user. Please try again.',
        isError: true,
      );
    }
  }

  final Set<String> _likingPostIds = {};

  Future<void> _toggleLike(PostModel post) async {
    if (_likingPostIds.contains(post.id)) return;
    _likingPostIds.add(post.id);

    final previousIsLiked = post.isLiked;
    final previousLikesCount = post.likesCount;
    final targetLiked = !previousIsLiked;

    setState(() {
      post.isLiked = targetLiked;
      post.likesCount =
          (previousLikesCount + (targetLiked ? 1 : -1)).clamp(0, 1 << 30);
    });

    final isNowLiked = await _postService.toggleLike(
      post,
      targetLiked: targetLiked,
    );
    _likingPostIds.remove(post.id);
    if (!mounted) return;

    if (isNowLiked != targetLiked) {
      setState(() {
        post.isLiked = previousIsLiked;
        post.likesCount = previousLikesCount;
      });
      showSafetySnackBar(
        context,
        'Could not update like. Please try again.',
        isError: true,
      );
    }
  }

  /// Un-saving removes the vent from this list right away, with Undo.
  Future<void> _unsave(PostModel post) async {
    final index = _posts.indexOf(post);
    if (index == -1) return;

    setState(() {
      post.isSaved = false;
      _posts.removeAt(index);
    });

    final result = await _postService.setSaved(post, false);
    if (!mounted) return;

    if (result) {
      // Write failed: put it back.
      setState(() {
        post.isSaved = true;
        _posts.insert(index.clamp(0, _posts.length), post);
      });
      showSaveSnackBar(context, saved: true, failed: true);
      return;
    }

    showSaveSnackBar(
      context,
      saved: false,
      onUndo: () => _restore(post, index),
    );
  }

  Future<void> _restore(PostModel post, int index) async {
    if (!mounted || _posts.contains(post)) return;
    setState(() {
      post.isSaved = true;
      _posts.insert(index.clamp(0, _posts.length), post);
    });
    final result = await _postService.setSaved(post, true);
    if (!mounted || result) return;
    setState(() {
      post.isSaved = false;
      _posts.remove(post);
    });
    showSaveSnackBar(context, saved: false, failed: true);
  }

  void _openDetails(PostModel post) {
    Navigator.pushNamed(context, '/post-details', arguments: post)
        // The vent may have been un-saved, edited or deleted there.
        .then((_) => _loadSaved(showSpinner: false));
  }

  @override
  Widget build(BuildContext context) {
    final isWide = Responsive.isWide(context);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: isWide
            ? null
            : IconButton(
                icon: const Icon(
                  Icons.menu_rounded,
                  color: AppColors.textPrimary,
                ),
                tooltip: 'Open menu',
                onPressed: () {
                  Scaffold.of(context).openDrawer();
                },
              ),
        title: const Text(
          'Saved',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.refresh_rounded,
              color: AppColors.textSecondary,
            ),
            tooltip: 'Refresh',
            onPressed: _loadSaved,
          ),
          SizedBox(width: isWide ? 16 : 4),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Responsive.feedMaxWidth),
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.accent),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadSaved(showSpinner: false),
                  color: AppColors.accent,
                  child: _posts.isEmpty
                      ? _buildEmptyState()
                      : ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            16,
                            12,
                            16,
                            isWide ? 32 : 100, // clear the mobile nav bar
                          ),
                          itemCount: _posts.length,
                          itemBuilder: (context, index) {
                            final post = _posts[index];
                            return VentCard(
                              key: ValueKey(post.id),
                              post: post,
                              timeAgo: timeAgo(post.createdAt),
                              onTap: () => _openDetails(post),
                              onLikeTap: () => _toggleLike(post),
                              onSaveTap: () => _unsave(post),
                              onReportTap: () => _reportPost(post),
                              onBlockTap: () => _blockAuthor(post),
                            );
                          },
                        ),
                ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    // ListView so pull-to-refresh still works on the empty state.
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 96, 32, 32),
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.bookmark_border_rounded,
              color: AppColors.accent,
              size: 36,
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'No saved vents yet',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Tap the bookmark on any vent to keep it here and come back to it anytime.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}
