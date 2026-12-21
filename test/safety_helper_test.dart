import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theventapp/models/post_model.dart';
import 'package:theventapp/models/report_reason.dart';
import 'package:theventapp/utils/safety_helper.dart';

void main() {
  group('SafetyHelper.containsPersonalInfo', () {
    test('detects email addresses', () {
      expect(
        SafetyHelper.containsPersonalInfo('Email me at student.name@uni.edu'),
        isTrue,
      );
      expect(
        SafetyHelper.containsPersonalInfo('reach out: foo+bar@gmail.com!'),
        isTrue,
      );
    });

    test('detects 10 to 13 digit phone numbers', () {
      expect(SafetyHelper.containsPersonalInfo('call 9876543210'), isTrue);
      expect(SafetyHelper.containsPersonalInfo('text +91 98765-43210'), isTrue);
      expect(SafetyHelper.containsPersonalInfo('num (987) 654-3210'), isTrue);
    });

    test('ignores normal campus numbers and text', () {
      expect(
        SafetyHelper.containsPersonalInfo('Class of 2026 exams are brutal.'),
        isFalse,
      );
      expect(
        SafetyHelper.containsPersonalInfo('Paid 1500 for hostel mess this month'),
        isFalse,
      );
      expect(
        SafetyHelper.containsPersonalInfo('Room 402 at 3:30am is still loud'),
        isFalse,
      );
    });
  });

  group('SafetyHelper.containsSelfHarmSignal', () {
    test('detects distress phrases case-insensitively', () {
      expect(
        SafetyHelper.containsSelfHarmSignal('Honestly I just want to die'),
        isTrue,
      );
      expect(
        SafetyHelper.containsSelfHarmSignal('Feeling SUICIDAL after finals'),
        isTrue,
      );
      expect(
        SafetyHelper.containsSelfHarmSignal('Struggling with self-harm lately'),
        isTrue,
      );
    });

    test('ignores everyday campus venting', () {
      expect(
        SafetyHelper.containsSelfHarmSignal('This assignment is killing my sleep'),
        isFalse,
      );
      expect(
        SafetyHelper.containsSelfHarmSignal('I am so tired of canteen food'),
        isFalse,
      );
    });
  });

  group('ReportReason.fromKey', () {
    test('round-trips every reason key', () {
      for (final reason in ReportReason.values) {
        expect(ReportReason.fromKey(reason.key), reason);
      }
    });

    test('returns null for unknown or non-string keys', () {
      expect(ReportReason.fromKey('unknown'), isNull);
      expect(ReportReason.fromKey(null), isNull);
      expect(ReportReason.fromKey(123), isNull);
    });
  });

  group('PostRateLimiter', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('allows posting initially and enforces cooldown afterwards', () async {
      var now = DateTime(2026, 12, 21, 12, 0, 0);
      final limiter = PostRateLimiter(
        cooldown: const Duration(seconds: 30),
        now: () => now,
      );

      expect(await limiter.remainingCooldown(), Duration.zero);

      await limiter.recordPost();
      expect(
        await limiter.remainingCooldown(),
        const Duration(seconds: 30),
      );

      now = now.add(const Duration(seconds: 12));
      expect(
        await limiter.remainingCooldown(),
        const Duration(seconds: 18),
      );

      now = now.add(const Duration(seconds: 20));
      expect(await limiter.remainingCooldown(), Duration.zero);
    });
  });

  group('PostModel Phase 1 fields', () {
    Map<String, dynamic> map({Object? replyCount, Object? isHidden}) => {
          'id': 'p1',
          'user_id': 'u1',
          'content': 'hello campus',
          'likes_count': 2,
          'reply_count': replyCount,
          'is_hidden': isHidden,
          'created_at': '2026-12-21T00:00:00.000',
          'users': {'username': 'anon', 'profile_picture_url': null},
        };

    test('defaults replyCount to 0 and isHidden to false', () {
      final post = PostModel.fromMap(map());
      expect(post.replyCount, 0);
      expect(post.isHidden, isFalse);
    });

    test('parses reply_count and is_hidden', () {
      final post = PostModel.fromMap(map(replyCount: 7, isHidden: true));
      expect(post.replyCount, 7);
      expect(post.isHidden, isTrue);
    });
  });
}
