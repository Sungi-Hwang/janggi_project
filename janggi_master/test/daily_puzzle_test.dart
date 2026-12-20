import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/puzzle_practice.dart';
import 'package:janggi_master/services/daily_puzzle.dart';
import 'package:janggi_master/services/puzzle_progress_service.dart';
import 'package:janggi_master/widgets/daily_puzzle_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('seen or failed attempts and legacy IDs never create practice days',
      () async {
    SharedPreferences.setMockInitialValues({
      'solved_puzzle_ids': ['previous'],
      'generated_puzzle_stats_v1': '{"todayCount":7,"streak":4}',
    });
    final time = DateTime(2026, 1, 1);
    await PuzzleProgressService.recordFailedAttempt('failed',
        completedAt: time);
    final stats = await PuzzleProgressService.loadPractice();
    expect(stats.streak(practiceDay(time)), 0);
    expect(stats.activeDays(practiceDay(time)), 0);
    expect(stats.snapshot.solvedPuzzleCount, 1);
  });

  test('one active day per date including repeats, gaps and distinct weeks',
      () async {
    final today = practiceDay(DateTime(2026, 1, 1));
    for (final d in [-8, -7, -6, -3, -2, -1, -1]) {
      await PuzzleProgressService.recordSolvedAttempt('repeat',
          completedAt: DateTime(2026, 1, 1 + d, 10));
    }
    final stats = await PuzzleProgressService.loadPractice();
    expect(stats.streak(today), 3);
    expect(stats.streak(today + 1), 0);
    expect(stats.activeDays(today), 4);
    expect(stats.activeDays(today - 7), 2);
    expect(stats.snapshot.solvedPuzzleCount, 1);
    expect(
        stats.weekEnding(today), [true, false, false, true, true, true, false]);
    await PuzzleProgressService.recordSolvedAttempt('repeat',
        completedAt: DateTime(2026, 1, 1, 23, 59));
    expect((await PuzzleProgressService.loadPractice()).streak(today), 4);
  });

  test('daily number resolves to the same three-move item without spoilers',
      () async {
    final catalog = await DailyPuzzle.loadCatalog();
    expect(catalog.length, greaterThan(1));
    final ids = <String>{};
    for (int i = 0; i < catalog.length; i++) {
      final first = DailyPuzzle.forDay(catalog, DateTime(2028, 2, 28 + i));
      final late =
          DailyPuzzle.forDay(catalog, DateTime(2028, 2, 28 + i, 23, 59));
      expect(first.id, late.id);
      expect(first.invitation, late.invitation);
      expect(first.game['mateIn'], 3);
      expect(first.game['title'], '3수 외통 #${first.number}');
      expect(first.invitation, contains(first.game['title']));
      final link = Uri.parse(first.invitation.split('\n').last);
      expect(link.origin, 'https://janggi-hansu.hwangsun.chatgpt.site');
      expect(link.queryParameters, {'p': first.id, 'src': 'share'});
      expect(first.invitation, isNot(contains(first.game['fen'])));
      for (final move in first.game['solution'] as List) {
        expect(first.invitation, isNot(contains(move)));
      }
      ids.add(first.id);
    }
    expect(ids, hasLength(catalog.length));
  });

  testWidgets('home shows real progress and only copies after a tap',
      (tester) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    rootBundle.evict('assets/puzzles/puzzles.json');
    addTearDown(() => rootBundle.evict('assets/puzzles/puzzles.json'));
    const bundle = '{"puzzles":[{"id":"test","mateIn":3}]}';
    messenger.setMockMessageHandler('flutter/assets',
        (_) async => const StringCodec().encodeMessage(bundle));
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 278, child: DailyPuzzleCard())),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('연속 풀이 0일'), findsOneWidget);
    expect(copied, isNull);
    await tester.tap(find.byTooltip('오늘의 3수 공유 문구 복사'));
    await tester.pump();
    expect(copied, contains('묘수풀이 → 3수 → 3수 외통 #'));
    await PuzzleProgressService.recordSolvedAttempt('test');
    await tester.pumpAndSettle();
    expect(find.textContaining('연속 풀이 1일'), findsOneWidget);
    expect(find.textContaining('최근 7일 중 1일 성공'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
