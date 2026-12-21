import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight client-side safety checks, rate limiting, and shared community
/// guidelines copy for campus rollouts.
class SafetyHelper {
  SafetyHelper._();

  static final RegExp _emailPattern = RegExp(
    r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
  );

  // Matches 10-13 digit phone numbers with optional +, spaces, hyphens, or dots
  // (including Indian 5-5 splits like +91 98765-43210), avoiding short numbers
  // like years (2026) or room numbers.
  static final RegExp _phonePattern = RegExp(
    r'(?<!\w)(?:\+?\d{1,3}[\s.-]?)?(?:\(?\d{3,5}\)?[\s.-]?)\d{3,5}(?:[\s.-]?\d{3,4})?(?!\w)',
  );

  static final List<RegExp> _selfHarmPatterns = [
    RegExp(r'\bkill\s+myself\b', caseSensitive: false),
    RegExp(r'\bend\s+(?:my|it\s+all)\b', caseSensitive: false),
    RegExp(r'\bcommit\s+suicide\b', caseSensitive: false),
    RegExp(r'\bsuicidal\b', caseSensitive: false),
    RegExp(r'\bwant\s+to\s+die\b', caseSensitive: false),
    RegExp(r'\bdon.?t\s+want\s+to\s+(?:live|be\s+here)\b', caseSensitive: false),
    RegExp(r'\bself[\s-]?harm\b', caseSensitive: false),
    RegExp(r'\bhurt\s+myself\b', caseSensitive: false),
  ];

  /// Returns true if [text] appears to contain an email address or phone number.
  static bool containsPersonalInfo(String text) {
    if (_emailPattern.hasMatch(text)) return true;

    for (final match in _phonePattern.allMatches(text)) {
      final digitsOnly = match.group(0)!.replaceAll(RegExp(r'\D'), '');
      if (digitsOnly.length >= 10 && digitsOnly.length <= 13) {
        return true;
      }
    }
    return false;
  }

  /// Returns true if [text] contains phrases that may indicate self-harm distress.
  /// Used only to gently surface support resources — never to block or shame.
  static bool containsSelfHarmSignal(String text) {
    return _selfHarmPatterns.any((pattern) => pattern.hasMatch(text));
  }

  /// Shared campus community guidelines shown at signup and in About.
  static const List<String> communityGuidelines = [
    'Keep it anonymous — do not name, target, or expose real students or staff.',
    'Never share personal info (phone numbers, emails, hostel room numbers, or social handles).',
    'No harassment, bullying, hate speech, threats, or explicit content.',
    'No spam, ads, or fake rumors.',
    'Use Report or Block if you see something harmful. Be kind — you never know what someone is carrying.',
  ];

  static const String privacySummary =
      'Posts and replies show only your chosen username and optional avatar. '
      'Your saved vents, blocked list, and reported items are private to your account. '
      'Reports are reviewed by moderators to keep the community safe.';
}

/// Simple client-side cooldown to prevent accidental double-posting or spam.
class PostRateLimiter {
  static const String _lastPostKey = 'last_post_timestamp_ms';
  static const Duration defaultCooldown = Duration(seconds: 30);

  final Duration cooldown;
  final DateTime Function() _now;

  PostRateLimiter({
    this.cooldown = defaultCooldown,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Returns remaining cooldown duration, or [Duration.zero] if posting is allowed.
  Future<Duration> remainingCooldown() async {
    final prefs = await SharedPreferences.getInstance();
    final lastMs = prefs.getInt(_lastPostKey);
    if (lastMs == null) return Duration.zero;

    final elapsed = _now().difference(
      DateTime.fromMillisecondsSinceEpoch(lastMs),
    );
    if (elapsed.isNegative || elapsed >= cooldown) return Duration.zero;
    return cooldown - elapsed;
  }

  /// Records a successful post submission timestamp.
  Future<void> recordPost() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastPostKey, _now().millisecondsSinceEpoch);
  }
}
