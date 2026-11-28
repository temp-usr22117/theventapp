import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_colors.dart';

/// A modern, Telegram and Google Photos-inspired floating bottom navigation bar.
///
/// Features:
/// - Rounded pill/capsule shape with glassmorphism (BackdropFilter blur)
/// - 4 slots: Home, Saved, Post (create a new vent), and Profile
/// - Interactive sliding gesture: users can slide/drag their finger across the bar
///   to smoothly navigate between tabs with haptic feedback
/// - Animated sliding indicator pill that glides behind the active tab
/// - Center prominent gradient button for creating a new post
class ModernFloatingNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onPostTap;

  const ModernFloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.onPostTap,
  });

  @override
  State<ModernFloatingNavBar> createState() => _ModernFloatingNavBarState();
}

class _ModernFloatingNavBarState extends State<ModernFloatingNavBar>
    with SingleTickerProviderStateMixin {
  /// Tab index shown in each slot, left to right; null is the Post button.
  /// Tabs: 0 = Home, 1 = Saved, 2 = Profile.
  static const List<int?> _slotTabs = [0, 1, null, 2];
  static const int _postSlot = 2;

  static int _slotOfTab(int tab) {
    final slot = _slotTabs.indexOf(tab);
    return slot == -1 ? 0 : slot;
  }

  /// Slot currently under the finger while dragging.
  int? _hoveredIndex;
  bool _isDragging = false;
  bool _isPostPressed = false;

  void _handleDrag(DragUpdateDetails details, double totalWidth) {
    if (totalWidth <= 0) return;
    final dx = details.localPosition.dx.clamp(0.0, totalWidth);
    final ratio = dx / totalWidth;

    final newHovered =
        (ratio * _slotTabs.length).floor().clamp(0, _slotTabs.length - 1);

    if (newHovered != _hoveredIndex) {
      HapticFeedback.selectionClick();
      setState(() {
        _hoveredIndex = newHovered;
      });

      // Dragging onto a tab switches to it smoothly
      final tab = _slotTabs[newHovered];
      if (tab != null && widget.currentIndex != tab) {
        widget.onTabSelected(tab);
      }
    }
  }

  void _handleDragEnd() {
    if (_hoveredIndex == _postSlot) {
      HapticFeedback.mediumImpact();
      widget.onPostTap();
    }
    setState(() {
      _isDragging = false;
      _hoveredIndex = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Effective active tab for the sliding indicator (0 Home, 1 Saved, 2 Profile)
    final activeTab = widget.currentIndex;

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          height: 66,
          child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            final itemWidth = totalWidth / _slotTabs.length;

            return GestureDetector(
              onHorizontalDragStart: (details) {
                setState(() => _isDragging = true);
                _handleDrag(
                  DragUpdateDetails(
                    globalPosition: details.globalPosition,
                    localPosition: details.localPosition,
                  ),
                  totalWidth,
                );
              },
              onHorizontalDragUpdate: (details) =>
                  _handleDrag(details, totalWidth),
              onHorizontalDragEnd: (_) => _handleDragEnd(),
              onHorizontalDragCancel: () {
                setState(() {
                  _isDragging = false;
                  _hoveredIndex = null;
                });
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(36),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                  child: Container(
                    height: 66,
                    decoration: BoxDecoration(
                      color: AppColors.navBar,
                      borderRadius: BorderRadius.circular(36),
                      border: Border.all(
                        color: AppColors.textPrimary.withValues(alpha: 0.12),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                          spreadRadius: 2,
                        ),
                        BoxShadow(
                          color: AppColors.shadow.withValues(alpha: 0.15),
                          blurRadius: 20,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Animated sliding indicator pill behind the active tab
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                          left: _slotOfTab(activeTab) * itemWidth + 6.0,
                          top: 8.0,
                          bottom: 8.0,
                          width: itemWidth - 12.0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(
                                color: AppColors.accent.withValues(alpha: 0.4),
                                width: 1.0,
                              ),
                            ),
                          ),
                        ),

                        // Navigation Items Row
                        Row(
                          children: [
                            // 1. Home Tab
                            Expanded(
                              child: _buildNavItem(
                                index: 0,
                                label: 'Home',
                                icon: Icons.home_outlined,
                                activeIcon: Icons.home_rounded,
                                isSelected: activeTab == 0,
                                isHovered: _isDragging && _hoveredIndex == 0,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  widget.onTabSelected(0);
                                },
                              ),
                            ),

                            // 2. Saved Tab
                            Expanded(
                              child: _buildNavItem(
                                index: 1,
                                label: 'Saved',
                                icon: Icons.bookmark_border_rounded,
                                activeIcon: Icons.bookmark_rounded,
                                isSelected: activeTab == 1,
                                isHovered: _isDragging && _hoveredIndex == 1,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  widget.onTabSelected(1);
                                },
                              ),
                            ),

                            // 3. Post Action Button
                            Expanded(
                              child: _buildCenterPostButton(),
                            ),

                            // 4. Profile Tab
                            Expanded(
                              child: _buildNavItem(
                                index: 3,
                                label: 'Profile',
                                icon: Icons.person_outline_rounded,
                                activeIcon: Icons.person_rounded,
                                isSelected: activeTab == 2,
                                isHovered: _isDragging && _hoveredIndex == 3,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  widget.onTabSelected(2);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  }

  Widget _buildNavItem({
    required int index,
    required String label,
    required IconData icon,
    required IconData activeIcon,
    required bool isSelected,
    required bool isHovered,
    required VoidCallback onTap,
  }) {
    final effectiveActive = isSelected || isHovered;
    final color = effectiveActive ? AppColors.accentLight : AppColors.textSecondary;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(26),
      splashColor: AppColors.accent.withValues(alpha: 0.1),
      highlightColor: Colors.transparent,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: effectiveActive ? 1.12 : 1.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutBack,
              child: Icon(
                effectiveActive ? activeIcon : icon,
                color: effectiveActive ? AppColors.textPrimary : color,
                size: 23,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                color: effectiveActive ? AppColors.textPrimary : color,
                fontSize: 11,
                fontWeight: effectiveActive ? FontWeight.w700 : FontWeight.w500,
                letterSpacing: 0.3,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCenterPostButton() {
    final isHovered = _isDragging && _hoveredIndex == _postSlot;

    return GestureDetector(
      onTapDown: (_) => setState(() => _isPostPressed = true),
      onTapUp: (_) {
        setState(() => _isPostPressed = false);
        HapticFeedback.mediumImpact();
        widget.onPostTap();
      },
      onTapCancel: () => setState(() => _isPostPressed = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Center(
        child: FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedScale(
          scale: _isPostPressed || isHovered ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeInOut,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: AppColors.textPrimary.withValues(alpha: 0.25),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.shadow.withValues(alpha: 0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                  spreadRadius: 1,
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_rounded,
                  color: AppColors.onAccent,
                  size: 20,
                ),
                SizedBox(width: 4),
                Text(
                  'Post',
                  style: TextStyle(
                    color: AppColors.onAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
        ),
      ),
    );
  }
}
