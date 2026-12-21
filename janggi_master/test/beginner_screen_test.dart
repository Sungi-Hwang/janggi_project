import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/game/game_state.dart';
import 'package:janggi_master/models/piece.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/models/rule_mode.dart';
import 'package:janggi_master/screens/beginner_screen.dart';
import 'package:janggi_master/screens/game_screen.dart' show GameMode;
import 'package:janggi_master/widgets/janggi_board_widget.dart';

Position _pos(String square) => Position(
    file: square.codeUnitAt(0) - 65, rank: int.parse(square.substring(1)) - 1);

void main() {
  for (final mode in RuleMode.values) {
    testWidgets('Seven beginner moves by board taps, $mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => BeginnerScreen(ruleMode: mode))),
                    child: const Text('입문'),
                  ))));
      await tester.tap(find.text('입문'));
      await tester.pumpAndSettle();
      final finder = find.byType(JanggiBoardWidget);
      JanggiBoardWidget board() => tester.widget<JanggiBoardWidget>(finder);
      Future<void> hit(String square) async {
        final rect = tester.getRect(finder);
        final spacing = (rect.width - 70) / 8;
        final pos = _pos(square);
        await tester.tapAt(rect.topLeft +
            Offset(35 + spacing * pos.file, 37 + spacing * (9 - pos.rank)));
        await tester.pumpAndSettle();
      }

      await hit('D4');
      expect(find.textContaining('먼저 C4'), findsOneWidget);
      expect(board().selectedPosition, isNull);
      final rules = GameState(gameMode: GameMode.twoPlayer, ruleMode: mode);
      addTearDown(rules.dispose);
      const moves = [
        ('C4', 'D4'),
        ('B4', 'B7'),
        ('C4', 'D6'),
        ('C4', 'E7'),
        ('B3', 'B7'),
        ('E2', 'D3'),
        ('D3', 'E3')
      ];
      for (final (index, (from, to)) in moves.indexed) {
        final last = index == moves.length - 1;
        rules.applyCustomStartPosition(
            customBoard: board().board, startingPlayer: PieceColor.blue);
        expect(rules.isInCheck, last);
        final piece = board().board.getPiece(_pos(from));
        expect(piece?.color, PieceColor.blue);
        await hit(from);
        expect(board().selectedPosition, _pos(from));
        expect(board().validMoves, contains(_pos(to)));
        if (index == 0) {
          await hit('C3');
          expect(find.textContaining('뒤로'), findsOneWidget);
          await hit('C5');
          expect(find.textContaining('갈 수 있는 칸'), findsOneWidget);
          expect(find.text('다음 단계'), findsNothing);
        }
        if (index == 4) {
          expect(board().validMoves, isNot(contains(_pos('B4'))));
        }
        if (index == 5) expect(board().validMoves, isNot(contains(_pos('C2'))));
        if (last) {
          expect(board().validMoves, isNot(contains(_pos('D2'))));
          await hit('D2');
          expect(find.textContaining('아직 장군'), findsOneWidget);
        }
        await tester.tap(find.text('힌트 보기'));
        await tester.pumpAndSettle();
        expect(find.text('$from → $to'), findsOneWidget);
        await hit(to);
        expect(board().board.getPiece(_pos(to)), piece);
        expect(board().board.isEmpty(_pos(from)), isTrue);
        expect(board().selectedPosition, isNull);
        expect(board().validMoves, isEmpty);
        if (last) {
          rules.applyCustomStartPosition(
              customBoard: board().board, startingPlayer: PieceColor.blue);
          expect(rules.isInCheck, isFalse);
          expect(find.textContaining('모두 마쳤어요'), findsOneWidget);
        }
        await tester.tap(find.text(last ? '홈으로' : '다음 단계'));
        await tester.pumpAndSettle();
      }
      expect(find.text('입문'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
