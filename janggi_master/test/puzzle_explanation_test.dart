import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/board.dart';
import 'package:janggi_master/models/move.dart';
import 'package:janggi_master/models/piece.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/models/puzzle_objective.dart';
import 'package:janggi_master/services/puzzle_explanation.dart';

void main() {
  const a1 = Position(file: 0, rank: 0);
  const a10 = Position(file: 0, rank: 9);
  const b10 = Position(file: 1, rank: 9);
  const rook = Piece(type: PieceType.chariot, color: PieceColor.blue);
  const pawn = Piece(type: PieceType.soldier, color: PieceColor.red);
  const redRook = Piece(type: PieceType.chariot, color: PieceColor.red);

  test(
      'replays real captures before each move including rank 10, without mutations',
      () {
    final finalBoard = Board()..setPiece(a10, redRook);
    final review = PuzzleExplanation.fromPosition(
      board: finalBoard,
      history: const [
        Move(from: a1, to: a10, capturedPiece: pawn),
        Move(from: b10, to: a10, capturedPiece: rook),
      ],
      solved: false,
      moveLimit: 2,
      inCheck: true,
      gameOverReason: 'red_wins_checkmate',
    );
    expect(review.reason, contains('내 궁'));
    expect(review.frames, hasLength(3));
    final start = review.frames.first;
    expect(start.board.getPiece(a1), rook);
    expect(start.board.getPiece(a10), pawn);
    expect(start.board.getPiece(b10), redRook);
    expect(start.description, '차 A1 → A10 · 병 잡음');
    expect(review.frames[1].label, contains('상대'));
    expect(review.frames[1].board.getPiece(a10), rook);
    expect(review.frames.last.board.getPiece(a10), redRook);
    expect(finalBoard.getPiece(a10), redRook);
    expect(finalBoard.getPiece(a1), isNull);
    finalBoard.clear();
    expect(review.frames.last.board.getPiece(a10), redRook);
  });

  test('a reply is an example and is never added to move history', () {
    final board = Board()
      ..setPiece(a10, rook)
      ..setPiece(b10, redRook);
    const reply = Move(from: b10, to: a10);
    final review = PuzzleExplanation.fromPosition(
      board: board,
      history: const [Move(from: a1, to: a10)],
      solved: false,
      moveLimit: 1,
      inCheck: false,
      legalReply: reply,
    );
    expect(review.frames, hasLength(2));
    expect(review.frames.last.arrow, reply);
    expect(review.frames.last.description, '차 B10 → A10 · 차 잡음');
    expect(review.reason, contains('예시'));
    expect(review.reason, isNot(contains('장군')));
    expect(board.getPiece(b10), redRook);
  });

  test(
      'no-escape wins, points, general capture, and data issues remain distinct',
      () {
    PuzzleExplanation explain({String? reason, String? error}) =>
        PuzzleExplanation.fromPosition(
          board: Board(),
          history: const [],
          solved: error == null,
          moveLimit: 1,
          inCheck: false,
          gameOverReason: reason,
          problem: error,
        );
    expect(explain().reason, isNot(contains('장군')));
    expect(explain(reason: 'blue_wins_points').reason, contains('점수'));
    expect(explain(reason: 'blue_wins_capture').reason, contains('잡아'));
    expect(explain(reason: 'red_wins_checkmate').reason, contains('외통'));
    expect(explain(error: '응수 미확인').reason, '응수 미확인');
  });

  test('material gain uses the measured exchange rather than mate language',
      () {
    final result = PuzzleObjective.evaluateMaterialGain(
      objective: const {
        'targetPieceTypes': ['chariot']
      },
      playerColor: PieceColor.blue,
      capturedByBlue: const [redRook],
      capturedByRed: const [
        Piece(type: PieceType.horse, color: PieceColor.blue)
      ],
    );
    final review = PuzzleExplanation.fromPosition(
      board: Board(),
      history: const [],
      solved: result.success,
      moveLimit: 2,
      inCheck: false,
      gain: result,
    );
    expect(review.reason, contains('+450'));
    expect(review.reason, contains('졸 하나'));
    expect(review.reason, isNot(contains('외통')));
  });
}
