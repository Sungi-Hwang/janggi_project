import '../models/board.dart';
import '../models/move.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../models/puzzle_objective.dart';

/// A factual exchange in the recorded line, not a search for a better move.
class MaterialLoss {
  const MaterialLoss(this.before, this.piece, this.lost, this.recovered);
  final int before;
  final Piece piece;
  final int lost;
  final int recovered;
  int get net => lost - recovered;
  String get side => piece.color == PieceColor.blue ? '초' : '한';
  String get label => GameReview.label(piece);
}

/// An immutable move list and a single snapshot from this game. The live board
/// and the engine history are never changed by stepping through a review.
class GameReview {
  GameReview(Board board, List<Move> history, {PieceColor? player})
      : moves = List.unmodifiable(history),
        _end = board.copy() {
    final found = <MaterialLoss>[];
    for (var i = 1; i < moves.length; i++) {
      final victim = moves[i].capturedPiece;
      if (victim == null ||
          victim.type == PieceType.general ||
          (player != null && victim.color != player)) {
        continue;
      }
      // Both adjacent turns belong to the side whose piece was taken.
      final gain = _points(moves[i - 1].capturedPiece) +
          (i + 1 < moves.length ? _points(moves[i + 1].capturedPiece) : 0);
      final loss = MaterialLoss(i - 1, victim, _points(victim), gain);
      if (loss.net >= 3) found.add(loss);
    }
    found.sort((a, b) =>
        a.net == b.net ? a.before.compareTo(b.before) : b.net.compareTo(a.net));
    losses = List.unmodifiable(found.take(3));
  }

  final Board _end;
  final List<Move> moves;
  late final List<MaterialLoss> losses;

  // Traditional material points, excluding the second-player bonus. Taking
  // the enemy general ends play and must suppress a sacrifice warning.
  static int _points(Piece? piece) => switch (piece?.type) {
        PieceType.general => 100,
        PieceType.chariot => 13,
        PieceType.cannon => 7,
        PieceType.horse => 5,
        PieceType.elephant || PieceType.guard => 3,
        PieceType.soldier => 2,
        null => 0,
      };

  static String label(Piece p) =>
      p.type == PieceType.soldier && p.color == PieceColor.red
          ? '병'
          : PuzzleObjective.pieceTypeLabel(p.type);

  static String _square(Position p) =>
      '${String.fromCharCode(65 + p.file)}${p.rank + 1}';

  Board positionAt(int played) {
    RangeError.checkValueInInterval(played, 0, moves.length, 'played');
    final board = _end.copy();
    for (var i = moves.length - 1; i >= played; i--) {
      final m = moves[i];
      if (m.isPass) continue;
      board.movePiece(m.to, m.from);
      board.setPiece(m.to, m.capturedPiece);
    }
    return board;
  }

  String describe(int index, Board position) {
    final move = moves[index];
    if (move.isPass) return '${index + 1}수 · 한 수 쉼';
    final piece = position.getPiece(move.from)!;
    final who = piece.color == PieceColor.blue ? '초' : '한';
    final taken = move.capturedPiece;
    final capture = taken == null ? '' : ' · ${label(taken)} 잡음';
    return '${index + 1}수 · $who ${label(piece)} ${_square(move.from)} → ${_square(move.to)}$capture';
  }
}
