import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/post_model.dart';
import '../models/reply_model.dart';
import '../services/moderation_service.dart';
import '../services/post_service.dart';
import '../utils/avatar_helper.dart';
import '../utils/safety_helper.dart';
import '../widgets/mood_widgets.dart';
import '../widgets/safety_widgets.dart';
import '../widgets/vent_widgets.dart';
import 'post_screen.dart';
import '../theme/app_colors.dart';

class PostDetailsScreen extends StatefulWidget {
  final PostModel post;

  const PostDetailsScreen({super.key, required this.post});

  @override
  State<PostDetailsScreen> createState() => _PostDetailsScreenState();
}

class _PostDetailsScreenState extends State<PostDetailsScreen> {
  final PostService _postService = PostService();
  final ModerationService _moderationService = ModerationService();
  final _replyController = TextEditingController();
  final _scrollController = ScrollController();
  List<ReplyModel> _replies = [];
  bool _isLoadingReplies = true;
  bool _isSubmittingReply = false;
  bool _isLiking = false;
  bool _showSelfHarmBanner = false;
  double _swipeDragDx = 0;
  late int _likesCount;

  @override
  void initState() {
    super.initState();
    _likesCount = widget.post.likesCount;
    _loadReplies();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadReplies() async {
    setState(() => _isLoadingReplies = true);
    final results = await Future.wait([
      _postService.getReplies(widget.post.id),
      _moderationService.getBlockedUserIds(),
      _moderationService.getReportedKeys(),
    ]);
    final allReplies = results[0] as List<ReplyModel>;
    final blockedIds = results[1] as Set<String>;
    final reportedKeys = results[2] as Set<String>;

    final visibleReplies = allReplies.where((reply) {
      if (blockedIds.contains(reply.userId)) return false;
      final key = ModerationService.reportKey(
        postId: widget.post.id,
        replyId: reply.id,
      );
      if (reportedKeys.contains(key)) return false;
      return true;
    }).toList();

    if (!mounted) return;
    setState(() {
      _replies = visibleReplies;
      widget.post.replyCount = allReplies.length;
      _isLoadingReplies = false;
    });
  }

  Future<void> _reportPost() async {
    final submission = await showReportSheet(context, targetLabel: 'vent');
    if (submission == null || !mounted) return;

    final result = await _moderationService.reportContent(
      targetType: 'post',
      postId: widget.post.id,
      targetUserId: widget.post.userId,
      reason: submission.reason,
      details: submission.details,
    );
    if (!mounted) return;

    _showMessage(result['message'] as String);
    if (result['success'] == true) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _blockPostAuthor() async {
    final confirmed = await showConfirmBlockDialog(
      context,
      username: widget.post.username,
    );
    if (!confirmed || !mounted) return;

    final ok = await _moderationService.blockUser(
      targetUserId: widget.post.userId,
      username: widget.post.username,
    );
    if (!mounted) return;

    if (ok) {
      Navigator.pop(context, true);
    } else {
      _showMessage('Could not block user. Please try again.');
    }
  }

  Future<void> _reportReply(ReplyModel reply) async {
    final submission = await showReportSheet(context, targetLabel: 'reply');
    if (submission == null || !mounted) return;

    final result = await _moderationService.reportContent(
      targetType: 'reply',
      postId: widget.post.id,
      replyId: reply.id,
      targetUserId: reply.userId,
      reason: submission.reason,
      details: submission.details,
    );
    if (!mounted) return;

    if (result['success'] == true) {
      setState(() => _replies.removeWhere((r) => r.id == reply.id));
    }
    _showMessage(result['message'] as String);
  }

  Future<void> _blockReplyAuthor(ReplyModel reply) async {
    final confirmed = await showConfirmBlockDialog(
      context,
      username: reply.username,
    );
    if (!confirmed || !mounted) return;

    final ok = await _moderationService.blockUser(
      targetUserId: reply.userId,
      username: reply.username,
    );
    if (!mounted) return;

    if (ok) {
      setState(() => _replies.removeWhere((r) => r.userId == reply.userId));
      _showMessage('Blocked ${reply.username}.');
    } else {
      _showMessage('Could not block user. Please try again.');
    }
  }

  Future<void> _likePost() async {
    if (_isLiking) return;
    _isLiking = true;

    final previousIsLiked = widget.post.isLiked;
    final previousLikesCount = _likesCount;
    final targetLiked = !previousIsLiked;

    // Update UI instantly
    setState(() {
      widget.post.isLiked = targetLiked;
      _likesCount =
          (previousLikesCount + (targetLiked ? 1 : -1)).clamp(0, 1 << 30);
      widget.post.likesCount = _likesCount;
    });

    // Sync with database
    final isNowLiked = await _postService.toggleLike(
      widget.post,
      targetLiked: targetLiked,
    );
    _isLiking = false;
    if (!mounted) return;

    if (isNowLiked != targetLiked) {
      setState(() {
        widget.post.isLiked = previousIsLiked;
        _likesCount = previousLikesCount;
        widget.post.likesCount = previousLikesCount;
      });
      _showMessage('Could not update like. Please try again.');
    }
  }

  Future<void> _submitReply() async {
    final content = _replyController.text.trim();
    if (content.isEmpty) return;

    setState(() => _isSubmittingReply = true);

    final result = await _postService.addReply(
      postId: widget.post.id,
      content: content,
    );

    setState(() => _isSubmittingReply = false);

    if (result['success']) {
      _replyController.clear();
      setState(() => _showSelfHarmBanner = false);
      FocusScope.of(context).unfocus();
      await _loadReplies();
      // Scroll to bottom to see new reply
      await Future.delayed(const Duration(milliseconds: 300));
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } else {
      _showMessage(result['message']);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.surfaceHigh,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  String _timeAgo(DateTime dateTime) {
    final difference = DateTime.now().difference(dateTime);
    if (difference.inSeconds < 60) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return '${(difference.inDays / 7).floor()}w ago';
  }

  Future<void> _toggleSave() async {
    final post = widget.post;
    final target = !post.isSaved;
    setState(() => post.isSaved = target);
    final result = await _postService.setSaved(post, target);
    if (!mounted) return;
    setState(() => post.isSaved = result);
    showSaveSnackBar(context, saved: result, failed: result != target);
  }

  Future<void> _editPost() async {
    final saved = await PostScreen.openEditor(context, widget.post);
    if (saved && mounted) setState(() {});
  }

  Future<void> _confirmDeletePost() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Delete Vent',
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Are you sure you want to delete this vent? This action cannot be undone.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final result = await _postService.deletePost(widget.post.id);
      if (!mounted) return;
      if (result['success'] == true) {
        Navigator.pop(context, true);
      } else {
        _showMessage(result['message'] ?? 'Failed to delete vent');
      }
    }
  }

  Future<void> _confirmDeleteReply(ReplyModel reply) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text(
          'Delete Reply',
          style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Are you sure you want to delete this reply?',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final result = await _postService.deleteReply(
        postId: widget.post.id,
        replyId: reply.id,
      );
      if (!mounted) return;
      if (result['success'] == true) {
        _showMessage('Reply deleted');
        _loadReplies();
      } else {
        _showMessage(result['message'] ?? 'Failed to delete reply');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _swipeDragDx = 0,
      onHorizontalDragUpdate: (details) {
        _swipeDragDx += details.delta.dx;
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final isSwipeRight = velocity > 300 || _swipeDragDx > 80;
        _swipeDragDx = 0;
        if (isSwipeRight && Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      },
      onHorizontalDragCancel: () => _swipeDragDx = 0,
      child: Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(
            Icons.arrow_back_ios,
            color: AppColors.textPrimary,
          ),
        ),
        title: const Text(
          'Vent',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              widget.post.isSaved
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              color: widget.post.isSaved
                  ? AppColors.accent
                  : AppColors.textSecondary,
            ),
            tooltip: widget.post.isSaved ? 'Remove from saved' : 'Save vent',
            onPressed: _toggleSave,
          ),
          if (FirebaseAuth.instance.currentUser?.uid == widget.post.userId)
            IconButton(
              icon: const Icon(
                Icons.edit_outlined,
                color: AppColors.textSecondary,
              ),
              tooltip: 'Edit Vent',
              onPressed: _editPost,
            ),
          if (FirebaseAuth.instance.currentUser?.uid == widget.post.userId)
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: AppColors.danger,
              ),
              tooltip: 'Delete Vent',
              onPressed: _confirmDeletePost,
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: VentMoreMenu(
                iconColor: AppColors.textSecondary,
                onReport: _reportPost,
                onBlock: _blockPostAuthor,
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Column(
            children: [
          // Scrollable content
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              children: [
                // Post Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceRaised,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // User Info Row
                      Row(
                        children: [
                          UserAvatar(
                            imageUrl: widget.post.profilePictureUrl,
                            radius: 22,
                            backgroundColor: AppColors.surfaceHigh,
                            fallbackIcon: Icons.person_outline,
                            iconSize: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.post.username,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      _timeAgo(widget.post.createdAt),
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    if (widget.post.editedAt != null)
                                      EditedBadge(
                                        editedAt: widget.post.editedAt!,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (widget.post.mood != null) ...[
                            const SizedBox(width: 8),
                            MoodBadge(mood: widget.post.mood!),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Full Post Content
                      Text(
                        widget.post.content,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Like Button
                      GestureDetector(
                        onTap: _likePost,
                        child: Row(
                          children: [
                            Icon(
                              widget.post.isLiked
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: widget.post.isLiked
                                  ? AppColors.like
                                  : AppColors.textSecondary,
                              size: 22,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$_likesCount',
                              style: TextStyle(
                                color: widget.post.isLiked
                                    ? AppColors.like
                                    : AppColors.textSecondary,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Replies Header
                Row(
                  children: [
                    const Text(
                      'Replies',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_replies.length}',
                        style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Replies List
                if (_isLoadingReplies)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: CircularProgressIndicator(
                        color: AppColors.accent,
                      ),
                    ),
                  )
                else if (_replies.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No replies yet. Be the first to reply!',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  )
                else
                  ...List.generate(_replies.length, (index) {
                    final reply = _replies[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Reply User Info
                          Row(
                            children: [
                              UserAvatar(
                                imageUrl: reply.profilePictureUrl,
                                radius: 16,
                                backgroundColor: AppColors.surfaceHigh,
                                fallbackIcon: Icons.person_outline,
                                iconSize: 16,
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    reply.username,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    _timeAgo(reply.createdAt),
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              const Spacer(),
                              if (FirebaseAuth.instance.currentUser?.uid ==
                                  reply.userId)
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppColors.danger,
                                    size: 18,
                                  ),
                                  tooltip: 'Delete Reply',
                                  splashRadius: 16,
                                  constraints: const BoxConstraints(),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => _confirmDeleteReply(reply),
                                )
                              else
                                VentMoreMenu(
                                  tooltip: 'Reply options',
                                  iconSize: 18,
                                  onReport: () => _reportReply(reply),
                                  onBlock: () => _blockReplyAuthor(reply),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),

                          // Reply Content
                          Text(
                            reply.content,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),

          // Compassionate support notice if the draft mentions self-harm
          if (_showSelfHarmBanner)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: SelfHarmSupportBanner(
                onGetHelp: () => showSupportResourcesDialog(context),
              ),
            ),

          // Reply Input Box at Bottom
          Container(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
              top: 12,
              bottom: 12,
            ),
            decoration: const BoxDecoration(
              color: AppColors.surfaceRaised,
              border: Border(
                top: BorderSide(
                  color: AppColors.border,
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                // Reply Text Field
                Expanded(
                  child: TextField(
                    controller: _replyController,
                    maxLength: 500,
                    onChanged: (value) {
                      final hasSignal =
                          SafetyHelper.containsSelfHarmSignal(value);
                      if (hasSignal != _showSelfHarmBanner) {
                        setState(() => _showSelfHarmBanner = hasSignal);
                      }
                    },
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Write a reply...',
                      hintStyle: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 14,
                      ),
                      filled: true,
                      fillColor: AppColors.surfaceHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(
                          color: AppColors.accent,
                          width: 1.5,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),

                // Send Button
                GestureDetector(
                  onTap: _isSubmittingReply ? null : _submitReply,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: _isSubmittingReply
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: AppColors.onAccent,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(
                            Icons.send,
                            color: AppColors.onAccent,
                            size: 18,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
  ),
);
  }
}