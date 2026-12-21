import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/post_model.dart';
import '../theme/app_colors.dart';
import '../utils/avatar_helper.dart';
import '../utils/feed_query.dart';
import 'mood_widgets.dart';
import 'safety_widgets.dart';
import 'vent_widgets.dart';

/// Feed-style vent card (hover highlight, like / reply / save / share row,
/// mood + edited badges, owner Edit/Delete menu, and non-owner Report/Block menu).
///
/// Optional callbacks hide their controls when null: the owner menu needs
/// [onEditTap] or [onDeleteTap], the non-owner menu needs [onReportTap] or
/// [onBlockTap], and the bookmark button needs [onSaveTap].
class VentCard extends StatefulWidget {
  final PostModel post;
  final String timeAgo;
  final List<String> highlightTerms;
  final VoidCallback onTap;
  final VoidCallback onLikeTap;
  final VoidCallback? onDeleteTap;
  final VoidCallback? onEditTap;
  final VoidCallback? onMoodTap;
  final VoidCallback? onSaveTap;
  final VoidCallback? onReportTap;
  final VoidCallback? onBlockTap;

  /// Optional override for ownership checks (defaults to comparing the signed-in
  /// Firebase user against `post.userId`).
  final bool? isOwner;

  const VentCard({
    super.key,
    required this.post,
    required this.timeAgo,
    this.highlightTerms = const [],
    required this.onTap,
    required this.onLikeTap,
    this.onDeleteTap,
    this.onEditTap,
    this.onMoodTap,
    this.onSaveTap,
    this.onReportTap,
    this.onBlockTap,
    this.isOwner,
  });

  @override
  State<VentCard> createState() => _VentCardState();
}

class _VentCardState extends State<VentCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final currentUid =
        Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser?.uid : null;
    final isOwner = widget.isOwner ?? (currentUid == post.userId);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _isHovered ? AppColors.surfaceHover : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isHovered
                  ? AppColors.accent.withOpacity(0.45)
                  : AppColors.border,
              width: 1,
            ),
            boxShadow: _isHovered
                ? [
                    BoxShadow(
                      color: AppColors.shadow.withOpacity(0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User Info Row
              Row(
                children: [
                  UserAvatar(
                    imageUrl: post.profilePictureUrl,
                    radius: 20,
                    backgroundColor: AppColors.surfaceHigh,
                    fallbackIcon: Icons.person_outline,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                post.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 3,
                              height: 3,
                              decoration: const BoxDecoration(
                                color: AppColors.textMuted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              widget.timeAgo,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Anonymous Member',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                              ),
                            ),
                            if (post.editedAt != null)
                              EditedBadge(editedAt: post.editedAt!),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (post.mood != null) ...[
                    const SizedBox(width: 8),
                    MoodBadge(mood: post.mood!, onTap: widget.onMoodTap),
                  ],
                  if ((widget.onEditTap != null ||
                          widget.onDeleteTap != null) &&
                      isOwner) ...[
                    const SizedBox(width: 4),
                    VentOwnerMenu(
                      onEdit: () => widget.onEditTap?.call(),
                      onDelete: () => widget.onDeleteTap?.call(),
                    ),
                  ] else if ((widget.onReportTap != null ||
                          widget.onBlockTap != null) &&
                      !isOwner) ...[
                    const SizedBox(width: 4),
                    VentMoreMenu(
                      onReport: widget.onReportTap,
                      onBlock: widget.onBlockTap,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // Post Content with Human-Readable Typography
              // (search keywords are highlighted while searching)
              Text.rich(
                TextSpan(
                  children: highlightMatches(
                    post.content,
                    widget.highlightTerms,
                    TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      backgroundColor: AppColors.accent.withValues(alpha: 0.35),
                    ),
                  ),
                ),
                style: const TextStyle(
                  color: AppColors.textBody,
                  fontSize: 15,
                  height: 1.55,
                  letterSpacing: 0.2,
                ),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 16),

              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 12),

              // Action Buttons Row (Like, Reply, Share)
              Row(
                children: [
                  // Like Button
                  InkWell(
                    onTap: widget.onLikeTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            post.isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: post.isLiked
                                ? AppColors.like
                                : AppColors.textSecondary,
                            size: 19,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${post.likesCount}',
                            style: TextStyle(
                              color: post.isLiked
                                  ? AppColors.like
                                  : AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),

                  // Reply / Comment Button
                  InkWell(
                    onTap: widget.onTap,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.chat_bubble_outline_rounded,
                            color: AppColors.textSecondary,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            post.replyCount > 0
                                ? '${post.replyCount}'
                                : 'Replies',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),

                  // Save / Bookmark Button
                  if (widget.onSaveTap != null)
                    IconButton(
                      icon: Icon(
                        post.isSaved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        color: post.isSaved
                            ? AppColors.accent
                            : AppColors.textMuted,
                        size: 20,
                      ),
                      tooltip: post.isSaved ? 'Remove from saved' : 'Save vent',
                      splashRadius: 18,
                      onPressed: widget.onSaveTap,
                    ),

                  // Share Button
                  IconButton(
                    icon: const Icon(
                      Icons.share_outlined,
                      color: AppColors.textMuted,
                      size: 18,
                    ),
                    tooltip: 'Copy vent',
                    splashRadius: 18,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: post.content));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: const Text('Vent text copied to clipboard!'),
                          backgroundColor: AppColors.surfaceHigh,
                          behavior: SnackBarBehavior.floating,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
