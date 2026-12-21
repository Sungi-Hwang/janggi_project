import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/models/puzzle_practice.dart';
import 'package:janggi_master/models/rule_mode.dart';
import 'package:janggi_master/providers/settings_provider.dart';
import 'package:janggi_master/services/puzzle_progress_service.dart';
import 'package:janggi_master/services/puzzle_recall.dart';
import 'package:janggi_master/services/puzzle_refutations.dart';
import 'package:janggi_master/services/settings_service.dart';
import 'package:janggi_master/widgets/daily_puzzle_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'puzzle_review_flow_test.dart' show active, playUci, start;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> puzzle;
  late List<Map<String, dynamic>> library;
  const alt = ['i8i9', 'e10i10'];
  final date = DateTime(2026, 12, 31, 23, 59);
  final next = DateTime(2027, 1, 1);
  setUpAll(() async {
    final raw = await rootBundle.loadString('assets/puzzles/puzzles.json');
    library = (jsonDecode(raw)['puzzles'] as List).cast<Map<String, dynamic>>();
    puzzle = library.singleWhere((p) => p['id'] == 'm3_28');
    await PuzzleRefutations.lookup(puzzle, []);
    SharedPreferences.setMockInitialValues({});
    await PuzzleRecall.remember(puzzle, alt, hint: true);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every verified position in the bundled collection round-trips',
      () async {
    var count = 0;
    for (final game in library) {
      final line = List<String>.from(game['solution']);
      for (var ply = 0; ply < line.length; ply += 2) {
        expect(
            await PuzzleRecall.remember(game, line.take(ply).toList(),
                hint: true),
            isTrue);
        count++;
      }
    }
    expect(await PuzzleRecall.load(), hasLength(count));
  });

  test('position-level schedule advances only on due dates and graduates',
      () async {
    await PuzzleRecall.remember(puzzle, alt, hint: false, at: date);
    var item = (await PuzzleRecall.load()).single;
    expect(item.turn, 2);
    expect(item.due, practiceDay(next));
    expect(await item.advance(at: date), isFalse);
    var now = next;
    for (final days in [3, 7, 21]) {
      expect(await item.advance(at: now), isTrue);
      expect(await item.advance(at: now), isFalse);
      item = (await PuzzleRecall.load()).single;
      expect(item.when(practiceDay(now)), '$days일 뒤');
      now = DateTime(now.year, now.month, now.day + days);
      expect(item.due, practiceDay(now));
    }
    expect(await item.advance(at: now), isTrue);
    expect(await PuzzleRecall.load(), isEmpty);
  });

  test('priority by misses, different prefixes and assistance reset', () async {
    await PuzzleRecall.remember(puzzle, [], hint: true, at: date);
    await PuzzleRecall.remember(puzzle, alt, hint: false, at: date);
    await PuzzleRecall.remember(puzzle, alt, hint: false, at: date);
    await PuzzleRecall.remember(puzzle, ['b9b8', 'd8e9'],
        hint: false, at: date);
    final items = await PuzzleRecall.load(at: next);
    expect(items, hasLength(3));
    expect(items.first.prefix, alt);
    expect(items.first.misses, 2);
    expect(items.last.hinted, true);
    await items.first.advance(at: next);
    await PuzzleRecall.remember(puzzle, alt, hint: true, at: next);
    final reset = (await PuzzleRecall.load(at: next)).last;
    expect(reset.level, 0);
    expect(reset.due, practiceDay(next) + 1);
    expect(reset.reason, '오답 2회 · 힌트 사용');
  });

  test('rejects stale, unverified, private and generated positions', () async {
    for (final prefix in <List<String>>[
      ['i8i9'],
      ['i8i9', 'a1a2'],
      ['a1a2', 'a2a1']
    ]) {
      expect(await PuzzleRecall.remember(puzzle, prefix, hint: true), isFalse);
    }
    for (final data in [
      {...puzzle, 'feedType': 'generated'},
      {...puzzle, 'fen': 'unrelated'},
      {
        ...puzzle,
        'solution': ['a1a2']
      },
      {...puzzle, 'id': 'custom:1'},
    ]) {
      expect(await PuzzleRecall.remember(data, [], hint: false), isFalse);
    }
    expect(await PuzzleRecall.load(), isEmpty);
  });

  testWidgets(
      'piece hint selects a legal piece without displaying the final square',
      (t) async {
    await start(t, puzzle);
    await t.tap(find.text('기물만'));
    await t.pumpAndSettle();
    expect(active(t).selectedPosition, const Position(file: 1, rank: 8));
    expect(active(t).hintMove, isNull);
    final first = (await PuzzleRecall.load()).single;
    expect(first.hinted, isTrue);
    expect(first.prefix, isEmpty);
    await t.pump(const Duration(seconds: 3));
    await playUci(t, 'f9');
    await t.tap(find.byIcon(Icons.lightbulb));
    await t.pumpAndSettle();
    expect(active(t).hintMove?.toUCI(), 'i8e8');
    final item = (await PuzzleRecall.load()).firstWhere((e) => e.turn == 2);
    expect(item.prefix, ['b9f9', 'e10e9']);
    expect(item.hinted, isTrue);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets(
      'wrong second move records only the verified prefix and survives same-day retry',
      (t) async {
    await start(t, puzzle);
    await playUci(t, 'i8i9');
    await playUci(t, 'e2d3');
    final first = (await PuzzleRecall.load()).single;
    expect(first.prefix, alt);
    expect(first.misses, 1);
    expect(first.hinted, isFalse);
    await t.tap(find.text('이 자리에서 다시 두기'));
    await t.pumpAndSettle();
    await playUci(t, 'h3h8');
    await playUci(t, 'b9b8');
    expect(find.text('퍼즐 완료'), findsOneWidget);
    expect((await PuzzleRecall.load()).single.due, first.due);
    expect((await PuzzleProgressService.loadProgress('m3_28')).attempts, 2);
    await t.pump(const Duration(seconds: 2));
  });

  for (final mode in RuleMode.values) {
    testWidgets(
        '$mode opens a due position from home without hints and preserves the full-solve statistics',
        (t) async {
      await t.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final settings = SettingsService();
      await settings.init();
      await settings.setRuleMode(mode);
      final now = DateTime.now(),
          yesterday = DateTime(now.year, now.month, now.day - 1);
      await PuzzleRecall.remember(puzzle, alt, hint: false, at: yesterday);
      await PuzzleRecall.remember(puzzle, [], hint: true, at: yesterday);
      await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => SettingsProvider(settings),
        child: const MaterialApp(home: Scaffold(body: DailyPuzzleCard())),
      ));
      await t
          .runAsync(() => rootBundle.loadString('assets/puzzles/puzzles.json'));
      await t.pumpAndSettle();
      expect((await PuzzleRecall.load()).length, 2);
      expect(find.textContaining('오늘의 3수'), findsOneWidget);
      await t.tap(find.text('오늘의 복습 2개'));
      await t.pumpAndSettle();
      await t.tap(find.text('오답 1'));
      await t.pumpAndSettle();
      expect(find.textContaining('· 1번째 수'), findsNothing);
      await t.tap(find.textContaining('· 2번째 수'));
      await t.pumpAndSettle();
      expect(active(t).hintMove, isNull);
      expect(active(t).selectedPosition, isNull);
      expect(find.text('진행: 1 / 3'), findsOneWidget);
      expect(active(t).board.getPiece(const Position(file: 8, rank: 9)),
          isNotNull);
      await t.tap(find.text('무르기'));
      await t.pumpAndSettle();
      expect(find.text('진행: 1 / 3'), findsOneWidget);
      await playUci(t, 'h3h8');
      await playUci(t, 'b9b8');
      expect(find.text('복습 완료'), findsOneWidget);
      expect((await PuzzleProgressService.loadProgress('m3_28')).attempts, 0);
      final item =
          (await PuzzleRecall.load()).singleWhere((item) => item.turn == 2);
      expect(item.level, 1);
      expect(item.due, practiceDay(now) + 3);
      await t.tap(find.text('메인 메뉴'));
      await t.pumpAndSettle();
      expect(find.text('오늘의 복습 1개'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pumpWidget(const SizedBox());
    });
  }
}
