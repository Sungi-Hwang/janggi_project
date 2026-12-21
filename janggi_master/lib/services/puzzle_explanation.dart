import '../models/board.dart';
import '../models/move.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../models/puzzle_objective.dart';

/// A read-only position immediately before a played move or a legal reply.
class PuzzleReviewFrame {
  const PuzzleReviewFrame(this.board, this.label, this.description,
      [this.arrow]);

  final Board board;
  final String label;
  final String description;
  final Move? arrow;
}

/// Explain the result from the played line, not the example solution.
/// The screen supplies a reply only after checking it against the active rules.
class PuzzleExplanation {
  const PuzzleExplanation._(this.reason, this.frames, this.retryFrames);

  final String reason;
  final List<PuzzleReviewFrame> frames;
  final List<PuzzleReviewFrame> retryFrames;

  static String _square(Position p) =>
      '${String.fromCharCode(65 + p.file)}${p.rank + 1}';

  static String _piece(Piece piece) =>
      piece.type == PieceType.soldier && piece.color == PieceColor.red
          ? '병'
          : PuzzleObjective.pieceTypeLabel(piece.type);

  static String _move(Board board, Move move) {
    if (move.isPass) return '한 수 쉼';
    final piece = board.getPiece(move.from);
    final captured = board.getPiece(move.to);
    final name = piece == null ? '기물' : _piece(piece);
    final capture = captured == null ? '' : ' · ${_piece(captured)} 잡음';
    return '$name ${_square(move.from)} → ${_square(move.to)}$capture';
  }

  static String _gainText(MaterialGainRuntimeResult gain, int? minimum) {
    if (!gain.hasTargetCapture) {
      return '목표 기물을 잡지 못했어요. 다시 풀 때는 먼저 목표 기물이 어디에 있는지 찾아보세요.';
    }
    final net = gain.netMaterialGainCp;
    final signed = net > 0 ? '+$net' : '$net';
    final balance = '잡은 기물의 가치에서 잃은 기물의 가치를 빼면 $signed입니다. '
        '이 문제에서는 졸 하나를 100으로 계산해요.';
    if (gain.success) return '목표 기물을 잡았어요. $balance';
    if (minimum != null && net < minimum) {
      return '$balance 최소 이득인 +$minimum에 못 미쳐요. 상대에게 내준 기물을 확인해 보세요.';
    }
    return '$balance 이 문제에서 요구하는 형세 조건을 충족하지 못했어요.';
  }

  factory PuzzleExplanation.fromPosition({
    required Board board,
    required List<Move> history,
    required bool solved,
    required int moveLimit,
    required bool inCheck,
    String? gameOverReason,
    Move? legalReply,
    bool verified = false,
    bool bikjang = false,
    bool counterCheck = false,
    MaterialGainRuntimeResult? gain,
    int? minimumGain,
    String? problem,
  }) {
    // Rewind a copy using actual captures. This also works after an undo or
    // when the player solves the position with a different legal line.
    var position = board.copy();
    final steps = <PuzzleReviewFrame>[];
    for (var i = history.length - 1; i >= 0; i--) {
      final move = history[i];
      final before = position.copy();
      if (!move.isPass) {
        if (before.getPiece(move.to) == null) break;
        before.movePiece(move.to, move.from);
        before.setPiece(move.to, move.capturedPiece);
      }
      steps.add(PuzzleReviewFrame(
        before,
        '${i.isEven ? '내 수' : '상대 수'} · ${i ~/ 2 + 1}번째',
        _move(before, move),
        move.isPass ? null : move,
      ));
      position = before;
    }

    String reason;
    final used = (history.length + 1) ~/ 2;
    if (problem != null) {
      reason = problem;
    } else if (gain != null) {
      reason = _gainText(gain, minimumGain);
    } else if (gameOverReason?.endsWith('_capture') == true) {
      reason = solved
          ? '상대 궁을 잡아 대국이 끝났어요.'
          : '내 궁을 잡혔어요. 먼저 내 궁을 지킬 수 있는 수를 찾아보세요.';
    } else if (gameOverReason?.endsWith('_points') == true) {
      reason =
          solved ? '대국이 끝났을 때 내 점수가 더 높아 점수로 이겼어요.' : '대국이 끝났을 때 상대가 점수로 이겼어요.';
    } else if (gameOverReason?.endsWith('_checkmate') == true) {
      reason = solved
          ? '상대 궁에 장군을 불렀어요. 상대가 궁을 옮겨도, 다른 기물로 막아도 피할 수 없을 때를 외통이라고 해요.'
          : '내 궁이 장군을 피할 수 없는 외통에 걸렸어요. 상대가 마지막에 공격한 길을 복기해 보세요.';
    } else if (gameOverReason != null) {
      reason = '승부가 나지 않고 대국이 끝났어요. 주어진 수 안에 상대가 둘 수 있는 수를 모두 막아 보세요.';
    } else if (solved) {
      reason = inCheck
          ? '상대 궁에 장군을 불렀고, 상대에게 장군을 피할 수 있는 수가 남지 않았어요.'
          : '상대가 규칙에 맞게 둘 수 있는 수가 남지 않았어요. 내 $used수로 목표를 달성했어요.';
    } else if (legalReply != null) {
      final reply = _move(board, legalReply);
      final String defense;
      if (bikjang && legalReply.isPass) {
        defense = '두 궁이 마주 본 빅장이에요. 상대가 한 수 쉬어 빅장을 받아들이면 외통이 성립하지 않아요.';
      } else if (legalReply.isPass) {
        defense = '상대가 한 수 쉴 수 있어요. 말은 움직이지 않고 차례만 넘겨요.';
      } else if (board.getPiece(legalReply.to) != null) {
        final captured = _piece(board.getPiece(legalReply.to)!);
        defense = '상대가 ${_square(legalReply.to)} 칸에 있는 내 $captured 말을 잡아요.';
      } else if (board.getPiece(legalReply.from)?.type == PieceType.general) {
        defense = '상대 궁이 ${_square(legalReply.to)} 칸으로 피할 수 있어요.';
      } else if (inCheck) {
        defense = '상대가 ${_square(legalReply.to)} 칸에서 장군을 막을 수 있어요.';
      } else {
        defense = '상대에게 아직 ${_square(legalReply.to)} 칸으로 옮길 수 있는 말이 있어요.';
      }
      final result = used >= moveLimit
          ? '주어진 $moveLimit수를 모두 썼지만 외통이 아니에요.'
          : '이렇게 받으면 $moveLimit수 안에 외통을 강제할 수 없어요.';
      final counter = counterCheck ? ' 이번에는 내 궁이 장군을 받아요.' : '';
      reason = bikjang ? defense : '$defense$counter $result';
      if (!verified) reason += '\n가능한 응수 예시 · $reply';
    } else {
      reason = '이번에는 목표를 이루지 못했어요. 직전 수를 복기하며 내 궁을 지킬 길을 찾아보세요.';
    }

    final showReply = !solved &&
        problem == null &&
        gain == null &&
        gameOverReason == null &&
        legalReply != null;
    final frames = [
      ...steps.reversed,
      PuzzleReviewFrame(
        board.copy(),
        showReply ? (verified ? '상대가 막는 수' : '상대가 둘 수 있는 예시') : '마지막 국면',
        showReply ? _move(board, legalReply) : reason,
        showReply && !legalReply.isPass ? legalReply : null,
      ),
    ];
    // Replay only the latest player turn. Never append the hypothetical
    // defense to the real history or move any pieces on the live board.
    final retryFrames = frames.skip((history.length - 1) ~/ 2 * 2).toList();
    if (showReply) {
      final after = board.copy();
      if (!legalReply.isPass) after.movePiece(legalReply.from, legalReply.to);
      retryFrames.add(PuzzleReviewFrame(after, '응수 뒤의 판', reason));
    }
    return PuzzleExplanation._(reason, frames, retryFrames);
  }
}
