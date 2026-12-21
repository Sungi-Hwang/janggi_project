import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/board.dart';
import 'package:janggi_master/models/move.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/models/piece.dart';
import 'package:janggi_master/services/game_review.dart';
import 'package:janggi_master/theme/janggi_skin.dart';
import 'package:janggi_master/widgets/game_review_screen.dart';
import 'package:janggi_master/widgets/janggi_board_widget.dart';

const blue = Piece(type: PieceType.chariot, color: PieceColor.blue);
const red = Piece(type: PieceType.chariot, color: PieceColor.red);
const pawn = Piece(type: PieceType.soldier, color: PieceColor.red);
const a1 = Position(file: 0, rank: 0);
const b1 = Position(file: 1, rank: 0);
const b10 = Position(file: 1, rank: 9);
const c1 = Position(file: 2, rank: 0);
const pass = Move(from: b10, to: b10, isPass: true);
const capture = Move(from: a1, to: b1, capturedPiece: pawn);
const reply = Move(from: b10, to: b1, capturedPiece: blue);
const trade = Move(from: c1, to: b1, capturedPiece: red);

void main() {
  test('review rewinds custom setup and passes without changing history', () {
    final board = Board()..setPiece(b1, red);
    final moves = [pass, capture, reply];
    final review = GameReview(board, moves, player: PieceColor.blue);
    expect(review.losses.single.before, 1);
    expect(review.losses.single.net, 11);
    expect(review.positionAt(0).getPiece(b10), red);
    expect(review.positionAt(1).getPiece(b1), pawn);
    expect(review.positionAt(1).getPiece(a1), blue);
    expect(review.positionAt(2).getPiece(b1), blue);
    expect(board.getPiece(b1), red);
    expect(GameReview(board, moves, player: PieceColor.red).losses, isEmpty);
    board.clear();
    moves.clear();
    expect(review.positionAt(3).getPiece(b1), red);
    expect(review.moves.length, 3);
  });
  test('immediate recapture and equal exchanges are not highlighted', () {
    final board = Board()..setPiece(b1, blue);
    expect(GameReview(board, [capture, reply, trade]).losses, isEmpty);
    expect(GameReview(board, [capture]).losses, isEmpty);
  });
  testWidgets('opens the moment before the loss and follows the actual moves',
      (t) async {
    await t.binding.setSurfaceSize(const Size(360, 790));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final review =
        GameReview(Board()..setPiece(b1, red), [pass, capture, reply]);
    await t.pumpWidget(MaterialApp(
        home: GameReviewScreen(
            review: review,
            flip: true,
            boardSkin: JanggiSkin.boardKoreanWood,
            pieceSkin: JanggiSkin.pieceTraditional)));
    JanggiBoardWidget board() =>
        t.widget<JanggiBoardWidget>(find.byType(JanggiBoardWidget));
    expect(board().flipBoard, isTrue);
    expect(board().hintMove, capture);
    expect(board().board.getPiece(b1), pawn);
    await t.tap(find.byTooltip('다음 수'));
    await t.pumpAndSettle();
    expect(board().hintMove, reply);
    expect(board().board.getPiece(b1), blue);
    await t.tap(find.byTooltip('마지막'));
    await t.pumpAndSettle();
    expect(board().hintMove, isNull);
    expect(board().board.getPiece(b1), red);
    await t.tap(find.byTooltip('처음'));
    await t.pumpAndSettle();
    expect(board().hintMove, isNull);
    expect(find.textContaining('한 수 쉼'), findsOneWidget);
    await t.tap(find.text('2수 · 초 −11점'));
    await t.pumpAndSettle();
    expect(board().hintMove, capture);
    expect(board().board.getPiece(b1), pawn);
  });
}
