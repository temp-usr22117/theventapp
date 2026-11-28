import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theventapp/models/post_model.dart';
import 'package:theventapp/widgets/vent_card.dart';
import 'package:theventapp/widgets/vent_widgets.dart';

PostModel _post({bool isSaved = false}) => PostModel(
      id: 'p1',
      userId: 'someone-else',
      content: 'Long day, needed to let this out.',
      likesCount: 3,
      createdAt: DateTime(2026, 11, 28),
      username: 'anon',
      isSaved: isSaved,
    );

Future<void> _pumpCard(
  WidgetTester tester,
  PostModel post, {
  VoidCallback? onSaveTap,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: VentCard(
            post: post,
            timeAgo: '1h ago',
            onTap: () {},
            onLikeTap: () {},
            onSaveTap: onSaveTap,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('PostModel.isSaved', () {
    Map<String, dynamic> map({Object? isSaved}) => {
          'id': 'p1',
          'user_id': 'u1',
          'content': 'hello world',
          'likes_count': 0,
          'created_at': '2026-01-01T00:00:00.000',
          'is_saved': isSaved,
          'users': {'username': 'anon', 'profile_picture_url': null},
        };

    test('defaults to false', () {
      expect(PostModel.fromMap(map()).isSaved, isFalse);
    });

    test('reads is_saved', () {
      expect(PostModel.fromMap(map(isSaved: true)).isSaved, isTrue);
    });
  });

  group('VentCard bookmark', () {
    testWidgets('shows outline bookmark for unsaved vents and fires onSaveTap',
        (tester) async {
      var taps = 0;
      await _pumpCard(tester, _post(), onSaveTap: () => taps++);

      expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);
      expect(find.byTooltip('Save vent'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.bookmark_border_rounded));
      expect(taps, 1);
    });

    testWidgets('shows filled bookmark for saved vents', (tester) async {
      await _pumpCard(tester, _post(isSaved: true), onSaveTap: () {});

      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
      expect(find.byTooltip('Remove from saved'), findsOneWidget);
    });

    testWidgets('hides bookmark and owner menu when callbacks are null',
        (tester) async {
      await _pumpCard(tester, _post());

      expect(find.byIcon(Icons.bookmark_border_rounded), findsNothing);
      expect(find.byTooltip('Vent options'), findsNothing);
    });
  });

  group('showSaveSnackBar', () {
    Future<BuildContext> pumpHost(WidgetTester tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(builder: (c) {
              ctx = c;
              return const SizedBox.shrink();
            }),
          ),
        ),
      );
      return ctx;
    }

    testWidgets('confirms a save', (tester) async {
      final ctx = await pumpHost(tester);
      showSaveSnackBar(ctx, saved: true);
      await tester.pump();
      expect(find.text('Vent saved'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('offers Undo on removal', (tester) async {
      final ctx = await pumpHost(tester);
      var undone = false;
      showSaveSnackBar(ctx, saved: false, onUndo: () => undone = true);
      await tester.pumpAndSettle(); // let the snackbar finish sliding in
      expect(find.text('Removed from saved'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      expect(undone, isTrue);
    });

    testWidgets('reports failures without Undo', (tester) async {
      final ctx = await pumpHost(tester);
      showSaveSnackBar(ctx, saved: true, failed: true, onUndo: () {});
      await tester.pump();
      expect(
        find.text('Could not update saved vents. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Undo'), findsNothing);
    });
  });
}
