import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theventapp/models/post_model.dart';
import 'package:theventapp/models/report_reason.dart';
import 'package:theventapp/widgets/safety_widgets.dart';
import 'package:theventapp/widgets/vent_card.dart';

PostModel _otherPost({int replyCount = 0}) => PostModel(
      id: 'p1',
      userId: 'other-user',
      content: 'Exams are really stressful this week.',
      likesCount: 5,
      replyCount: replyCount,
      createdAt: DateTime(2026, 12, 21),
      username: 'sleepy_student',
    );

void main() {
  group('VentCard Phase 1 additions', () {
    testWidgets('displays numeric reply count when greater than zero',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VentCard(
              post: _otherPost(replyCount: 4),
              timeAgo: '2h ago',
              onTap: () {},
              onLikeTap: () {},
            ),
          ),
        ),
      );

      expect(find.text('4'), findsOneWidget);
      expect(find.text('Replies'), findsNothing);
    });

    testWidgets('shows Report and Block menu for other users posts',
        (tester) async {
      var reported = 0;
      var blocked = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VentCard(
              post: _otherPost(),
              timeAgo: '2h ago',
              onTap: () {},
              onLikeTap: () {},
              onReportTap: () => reported++,
              onBlockTap: () => blocked++,
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      expect(reported, 1);

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block user'));
      await tester.pumpAndSettle();
      expect(blocked, 1);
    });
  });

  group('showReportSheet', () {
    testWidgets('requires selecting a reason and returns submission',
        (tester) async {
      ReportSubmission? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showReportSheet(context, targetLabel: 'vent');
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final submitBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Submit Report'),
      );
      expect(submitBtn.onPressed, isNull);

      await tester.tap(find.text(ReportReason.doxxing.label));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Contains phone number');
      await tester.tap(find.text('Submit Report'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.reason, ReportReason.doxxing);
      expect(result!.details, 'Contains phone number');
    });
  });

  group('SelfHarmSupportBanner', () {
    testWidgets('fires onGetHelp when Get Help is tapped', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelfHarmSupportBanner(onGetHelp: () => tapped = true),
          ),
        ),
      );

      expect(find.textContaining("You're not alone"), findsOneWidget);
      await tester.tap(find.text('Get Help'));
      expect(tapped, isTrue);
    });
  });
}
