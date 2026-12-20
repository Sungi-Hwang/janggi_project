import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/providers/settings_provider.dart';
import 'package:janggi_master/screens/puzzle_game_screen.dart';
import 'package:janggi_master/services/daily_puzzle.dart';
import 'package:janggi_master/services/puzzle_progress_service.dart';
import 'package:janggi_master/services/settings_service.dart';
import 'package:janggi_master/widgets/janggi_board_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const game = <String, dynamic>{
  'id': 'review-test',
  'title': '1수 외통',
  'fen': '5ar2/7R1/5k3/1p3b1p1/6p2/5P1c1/7r1/4CC3/4AA3/R1B1K1B2 w - - 0 1',
  'solution': ['a1a8'],
  'mateIn': 1,
  'toMove': 'blue',
};

Future<void> start(WidgetTester t, Map<String, dynamic> puzzle) async {
  await t.binding.setSurfaceSize(const Size(390, 840));
  addTearDown(() => t.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsService();
  await settings.init();
  await t.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => SettingsProvider(settings),
      child: MaterialApp(home: PuzzleGameScreen(game: puzzle)),
    ),
  );
  await t.pump();
}

JanggiBoardWidget active(WidgetTester t) =>
    t.widget<JanggiBoardWidget>(find.byType(JanggiBoardWidget).first);

Future<void> play(WidgetTester t, int rank) async {
  active(t).onSquareTapped!(const Position(file: 0, rank: 0));
  await t.pump();
  active(t).onSquareTapped!(Position(file: 0, rank: rank));
  await t.pump();
  await t.pump(const Duration(milliseconds: 350));
  await t.pump(const Duration(milliseconds: 350));
  await t.pumpAndSettle();
}

Future<void> playUci(WidgetTester t, String move) async {
  for (final match in RegExp(r'([a-i])(10|[1-9])').allMatches(move)) {
    active(t).onSquareTapped!(Position(
      file: match[1]!.codeUnitAt(0) - 'a'.codeUnitAt(0),
      rank: int.parse(match[2]!) - 1,
    ));
    await t.pump();
  }
  for (var i = 0; i < 3; i++) {
    await t.pump(const Duration(milliseconds: 350));
  }
  await t.pumpAndSettle();
}

void main() {
  for (final line in const [
    ['i8i9', 'b9b8', 'b8e8'],
    ['b9f9', 'i8e8', 'c7b9'],
    ['h3h8', 'b9d9', 'c7b9'],
  ]) {
    testWidgets('m3_28 ${line.first} counts only the completed mate',
        (t) async {
      final catalog = await t.runAsync(DailyPuzzle.loadCatalog);
      await start(t, catalog!.singleWhere((p) => p['id'] == 'm3_28'));
      await playUci(t, line.first);
      expect(find.textContaining('다른 외통 첫 수'), findsOneWidget);
      expect(find.text('대표 수순'), findsOneWidget);
      expect((await PuzzleProgressService.loadProgress('m3_28')).attempts, 0);

      await t.tap(find.byIcon(Icons.refresh));
      await t.pumpAndSettle();
      expect(active(t).hintMove?.toUCI(), 'b9b8');
      expect(find.text('대표 수순'), findsNothing);
      await playUci(t, line.first);
      for (final move in line.skip(1)) {
        expect((await PuzzleProgressService.loadProgress('m3_28')).attempts, 0);
        await t.tap(find.byIcon(Icons.lightbulb));
        await t.pumpAndSettle();
        expect(active(t).hintMove?.toUCI(), move);
        await playUci(t, move);
      }
      expect(find.text('퍼즐 완료'), findsOneWidget);
      final result = await PuzzleProgressService.loadProgress('m3_28');
      expect(result.attempts, 1);
      expect(result.solvedCount, 1);
      await t.pump(const Duration(seconds: 2));
    });
  }

  testWidgets(
      'failure waits for review and retries with a legal first move hint',
      (t) async {
    await start(t, game);
    await play(t, 1);
    await t.pump(const Duration(seconds: 2));
    expect(find.textContaining('가능한 응수 예시'), findsOneWidget);
    expect(find.textContaining('차 A1 → A2'), findsOneWidget);
    await t.tap(find.text('내 수 복기'));
    await t.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await t.tap(find.byTooltip('다음 장면'));
    await t.pumpAndSettle();
    expect(find.text('상대가 둘 수 있는 예시'), findsOneWidget);
    await t.tap(find.text('결과로'));
    await t.pumpAndSettle();
    await t.tap(find.text('첫 수 힌트로 재도전'));
    await t.pumpAndSettle();
    expect(active(t).hintMove?.toUCI(), 'a1a8');
    expect(
        (await PuzzleProgressService.loadProgress('review-test')).attempts, 1);
    await play(t, 7);
    expect(find.text('퍼즐 완료'), findsOneWidget);
    await t.tap(find.text('내 수 복기'));
    await t.pumpAndSettle();
    expect(find.text('차 A1 → A8'), findsOneWidget);
    await t.tap(find.text('결과로'));
    await t.pumpAndSettle();
    final record = await PuzzleProgressService.loadProgress('review-test');
    expect(record.attempts, 2);
    expect(record.solvedCount, 1);
    await t.tap(find.text('다시 풀기'));
    await t.pumpAndSettle();
    expect(active(t).hintMove, isNull);
    expect(active(t).onSquareTapped, isNotNull);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('daily puzzle keeps next and home actions after review',
      (t) async {
    await start(t, {...game, 'feedType': 'generated'});
    await play(t, 7);
    expect(find.text('퍼즐 완료'), findsOneWidget);
    expect(find.text('다음 문제'), findsOneWidget);
    expect(find.text('메인 메뉴'), findsOneWidget);
    await t.tap(find.text('내 수 복기'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('퍼즐 완료'), findsOneWidget);
    expect(
        (await PuzzleProgressService.loadProgress('review-test')).attempts, 1);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets(
      'invalid generated reply offers another puzzle without a failed attempt',
      (t) async {
    await start(t, {
      ...game,
      'feedType': 'generated',
      'mateIn': 2,
      'solution': ['a1a2', 'g10a1', 'a2a8'],
    });
    await play(t, 1);
    expect(find.text('문제 확인이 필요해요'), findsOneWidget);
    expect(find.text('다음 문제'), findsOneWidget);
    expect(find.text('첫 수 힌트로 재도전'), findsNothing);
    expect(
        (await PuzzleProgressService.loadProgress('review-test')).attempts, 0);
    await t.pump(const Duration(seconds: 2));
  });
}
