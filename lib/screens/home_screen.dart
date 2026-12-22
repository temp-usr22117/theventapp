import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/mood.dart';
import '../models/post_model.dart';
import '../services/moderation_service.dart';
import '../services/post_service.dart';
import '../utils/avatar_helper.dart';
import '../utils/feed_query.dart';
import '../utils/responsive.dart';
import '../widgets/app_logo.dart';
import '../widgets/feed_controls.dart';
import '../widgets/mood_widgets.dart';
import '../widgets/safety_widgets.dart';
import '../widgets/vent_card.dart';
import '../widgets/vent_widgets.dart';
import 'post_screen.dart';
import '../theme/app_colors.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback? onPostTap;

  const HomeScreen({super.key, this.onPostTap});

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  final PostService _postService = PostService();
  final ModerationService _moderationService = ModerationService();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  List<PostModel> _posts = [];
  Set<String> _blockedUserIds = {};
  Set<String> _reportedKeys = {};
  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;
  bool _hasMore = false;
  bool _isLoading = true;
  bool _isLoadingMore = false;
  Mood? _selectedMood;
  FeedSort _sort = FeedSort.latest;
  bool _isSearching = false;
  String _query = '';

  /// Filtered + sorted view of [_posts]. Recomputed only when the feed or the
  /// query changes (not on likes), so cards don't jump around in "Top".
  List<PostModel> _visiblePosts = [];

  void _refreshVisible() {
    _visiblePosts = applyFeedQuery(
      _posts,
      mood: _selectedMood,
      query: _query,
      sort: _sort,
    );
  }

  bool get _hasActiveFilters => _query.trim().isNotEmpty || _selectedMood != null;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadPosts();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_hasMore || _isLoading || _isLoadingMore) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 300) {
      _loadMorePosts();
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _setMoodFilter(Mood? mood) {
    if (mood == _selectedMood) return;
    setState(() {
      _selectedMood = mood;
      _refreshVisible();
    });
    _scrollToTop();
  }

  void _setSort(FeedSort sort) {
    if (sort == _sort) return;
    setState(() {
      _sort = sort;
      _refreshVisible();
    });
    _scrollToTop();
  }

  void _setQuery(String query) {
    setState(() {
      _query = query;
      _refreshVisible();
    });
    _scrollToTop();
  }

  void _openSearch() => setState(() => _isSearching = true);

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _isSearching = false;
      _query = '';
      _refreshVisible();
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedMood = null;
      _refreshVisible();
    });
    _scrollToTop();
  }

  PreferredSizeWidget _buildFeedControls() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(MoodFilterBar.height),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: Responsive.feedMaxWidth),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 0, 10),
                child: FeedSortToggle(value: _sort, onChanged: _setSort),
              ),
              Expanded(
                child: MoodFilterBar(
                  selected: _selectedMood,
                  onChanged: _setMoodFilter,
                  padding: const EdgeInsets.fromLTRB(10, 6, 16, 10),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildSearchAppBar() {
    return AppBar(
      backgroundColor: AppColors.background,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
        tooltip: 'Close search',
        onPressed: _closeSearch,
      ),
      titleSpacing: 0,
      title: TextField(
        controller: _searchController,
        autofocus: true,
        textInputAction: TextInputAction.search,
        cursorColor: AppColors.accent,
        style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
        decoration: const InputDecoration(
          hintText: 'Search vents by keyword...',
          hintStyle: TextStyle(color: AppColors.textMuted, fontSize: 16),
          border: InputBorder.none,
        ),
        onChanged: _setQuery,
      ),
      actions: [
        if (_query.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
            tooltip: 'Clear search',
            onPressed: () {
              _searchController.clear();
              _setQuery('');
            },
          ),
        const SizedBox(width: 8),
      ],
      bottom: _buildFeedControls(),
    );
  }

  Widget _searchButton() {
    return IconButton(
      icon: const Icon(Icons.search_rounded, color: AppColors.textSecondary),
      tooltip: 'Search vents',
      onPressed: _openSearch,
    );
  }

  void loadPosts() => _loadPosts();

  Future<void> _loadPosts() async {
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
    });

    final results = await Future.wait([
      _moderationService.getBlockedUserIds(),
      _moderationService.getReportedKeys(),
    ]);
    final blockedIds = results[0];
    final reportedKeys = results[1];

    final page = await _postService.getPostsPage(
      blockedUserIds: blockedIds,
      reportedKeys: reportedKeys,
    );
    if (!mounted) return;
    setState(() {
      _blockedUserIds = blockedIds;
      _reportedKeys = reportedKeys;
      _posts = page.posts;
      _lastDocument = page.lastDocument;
      _hasMore = page.hasMore;
      _isLoading = false;
      _refreshVisible();
    });
  }

  Future<void> _loadMorePosts() async {
    if (!_hasMore || _isLoadingMore || _lastDocument == null) return;
    setState(() => _isLoadingMore = true);

    final page = await _postService.getPostsPage(
      startAfter: _lastDocument,
      blockedUserIds: _blockedUserIds,
      reportedKeys: _reportedKeys,
    );
    if (!mounted) return;

    final existingIds = _posts.map((p) => p.id).toSet();
    final newPosts =
        page.posts.where((p) => !existingIds.contains(p.id)).toList();

    setState(() {
      _posts.addAll(newPosts);
      _lastDocument = page.lastDocument ?? _lastDocument;
      _hasMore = page.hasMore;
      _isLoadingMore = false;
      _refreshVisible();
    });
  }

  final Set<String> _likingPostIds = {};

  // Toggle like instantly on home screen with safe rollback on error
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

  String _timeAgo(DateTime dateTime) {
    final difference = DateTime.now().difference(dateTime);
    if (difference.inSeconds < 60) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return '${(difference.inDays / 7).floor()}w ago';
  }

  void _triggerCreatePost() {
    if (widget.onPostTap != null) {
      widget.onPostTap!();
    } else {
      Navigator.pushNamed(context, '/post').then((_) => _loadPosts());
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = Responsive.isWide(context);
    final user = FirebaseAuth.instance.currentUser;
    final visiblePosts = _visiblePosts;

    return PopScope(
      // Android back closes the search before leaving the feed.
      canPop: !_isSearching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSearching) _closeSearch();
      },
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: _isSearching
          ? _buildSearchAppBar()
          : isWide
          ? AppBar(
              backgroundColor: AppColors.background,
              elevation: 0,
              automaticallyImplyLeading: false,
              title: const Text(
                'Home Feed',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              actions: [
                _searchButton(),
                IconButton(
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.textSecondary,
                  ),
                  tooltip: 'Refresh feed',
                  onPressed: _loadPosts,
                ),
                const SizedBox(width: 16),
              ],
              bottom: _buildFeedControls(),
            )
          : AppBar(
              backgroundColor: AppColors.background,
              elevation: 0,
              leading: IconButton(
                icon: const Icon(
                  Icons.menu_rounded,
                  color: AppColors.textPrimary,
                ),
                tooltip: 'Open menu',
                onPressed: () {
                  Scaffold.of(context).openDrawer();
                },
              ),
              title: Row(
                children: [
                  const AppLogo(size: 32),
                  const SizedBox(width: 10),
                  const Text(
                    'TheVent',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
              actions: [
                _searchButton(),
                IconButton(
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.textSecondary,
                  ),
                  tooltip: 'Refresh',
                  onPressed: _loadPosts,
                ),
              ],
              bottom: _buildFeedControls(),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Responsive.feedMaxWidth,
          ),
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(
                    color: AppColors.accent,
                  ),
                )
              : _posts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.inbox_outlined,
                            color: AppColors.textSecondary,
                            size: 64,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'No vents yet',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Be the first one to vent!',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton.icon(
                            onPressed: _triggerCreatePost,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Create a Vent'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.onAccent,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadPosts,
                      color: AppColors.accent,
                      child: ListView.builder(
                        controller: _scrollController,
                        // Keep pull-to-refresh working when a filter leaves
                        // only a few (or no) items on screen.
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          isWide ? 32 : 100, // bottom padding for mobile bar
                        ),
                        itemCount: (visiblePosts.isEmpty ? 1 : visiblePosts.length) +
                            (isWide ? 1 : 0) +
                            (_hasMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          // Top "What's on your mind" card on desktop/wide screen
                          if (isWide && index == 0) {
                            return _buildQuickCreateVentCard(user);
                          }

                          if (visiblePosts.isEmpty) {
                            if (index == (isWide ? 1 : 0)) {
                              return _buildNoMatches();
                            }
                            return _buildLoadMoreFooter();
                          }

                          final postIndex = isWide ? index - 1 : index;
                          if (postIndex >= visiblePosts.length) {
                            return _buildLoadMoreFooter();
                          }
                          final post = visiblePosts[postIndex];
                          return _buildPostCard(post);
                        },
                      ),
                    ),
        ),
      ),
      ),
    );
  }

  /// Shown when the active search / mood filter matches none of the vents.
  Widget _buildNoMatches() {
    final mood = _selectedMood;
    final query = _query.trim();
    final moodSuffix = mood == null ? '' : ' in ${mood.label}';

    return Padding(
      padding: const EdgeInsets.only(top: 64),
      child: Column(
        children: [
          Icon(
            query.isNotEmpty
                ? Icons.search_off_rounded
                : mood?.icon ?? Icons.filter_alt_off_rounded,
            color: query.isEmpty && mood != null
                ? mood.color
                : AppColors.textSecondary,
            size: 56,
          ),
          const SizedBox(height: 16),
          Text(
            query.isNotEmpty
                ? 'No vents match "$query"$moodSuffix'
                : 'No ${mood?.label.toLowerCase() ?? ''} vents yet',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            query.isNotEmpty
                ? 'Try different keywords.'
                : 'Try another mood, or share how you feel.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          if (_hasActiveFilters) ...[
            const SizedBox(height: 20),
            TextButton(
              onPressed: _clearFilters,
              child: const Text(
                'Show all vents',
                style: TextStyle(
                  color: AppColors.accentLight,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Quick composer card on Web/Desktop (Twitter / Reddit style)
  Widget _buildQuickCreateVentCard(User? user) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.border,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          UserAvatar(
            imageUrl: user?.photoURL,
            radius: 19,
            backgroundColor: AppColors.surfaceHigh,
            fallbackIcon: Icons.person_outline_rounded,
            iconSize: 20,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: _triggerCreatePost,
              borderRadius: BorderRadius.circular(24),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.border,
                  ),
                ),
                child: const Text(
                  "What's on your mind? Vent anonymously...",
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _triggerCreatePost,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onAccent,
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text(
              'Vent',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreFooter() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: _isLoadingMore
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: AppColors.accent,
                  strokeWidth: 2.2,
                ),
              )
            : TextButton.icon(
                onPressed: _loadMorePosts,
                icon: const Icon(
                  Icons.expand_more_rounded,
                  color: AppColors.accentLight,
                ),
                label: const Text(
                  'Load more vents',
                  style: TextStyle(
                    color: AppColors.accentLight,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildPostCard(PostModel post) {
    return VentCard(
      post: post,
      timeAgo: _timeAgo(post.createdAt),
      highlightTerms: searchTerms(_query),
      onTap: () {
        Navigator.pushNamed(
          context,
          '/post-details',
          arguments: post,
        ).then((_) {
          _loadPosts();
        });
      },
      onLikeTap: () => _toggleLike(post),
      onDeleteTap: () => _confirmDeletePost(post),
      onEditTap: () => _editPost(post),
      onMoodTap: post.mood == null ? null : () => _setMoodFilter(post.mood),
      onSaveTap: () => _toggleSave(post),
      onReportTap: () => _reportPost(post),
      onBlockTap: () => _blockAuthor(post),
    );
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
      setState(() {
        _reportedKeys.add(post.id);
        _posts.removeWhere((p) => p.id == post.id);
        _refreshVisible();
      });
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
      setState(() {
        _blockedUserIds.add(post.userId);
        _posts.removeWhere((p) => p.userId == post.userId);
        _refreshVisible();
      });
      showSafetySnackBar(context, 'Blocked ${post.username}.');
    } else {
      showSafetySnackBar(
        context,
        'Could not block user. Please try again.',
        isError: true,
      );
    }
  }

  Future<void> _toggleSave(PostModel post) async {
    final target = !post.isSaved;
    setState(() => post.isSaved = target);
    final result = await _postService.setSaved(post, target);
    if (!mounted) return;
    setState(() => post.isSaved = result);
    showSaveSnackBar(context, saved: result, failed: result != target);
  }

  Future<void> _editPost(PostModel post) async {
    final saved = await PostScreen.openEditor(context, post);
    // The post is updated in place; just rebuild (and re-apply the filter).
    if (saved && mounted) setState(_refreshVisible);
  }

  Future<void> _confirmDeletePost(PostModel post) async {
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
              style: TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final result = await _postService.deletePost(post.id);
      if (!mounted) return;
      if (result['success'] == true) {
        setState(() {
          _posts.removeWhere((p) => p.id == post.id);
          _refreshVisible();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Vent deleted successfully'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['message'] ?? 'Failed to delete vent'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }
    }
  }
}
