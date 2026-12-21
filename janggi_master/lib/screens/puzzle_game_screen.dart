import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../game/game_state.dart';
import '../models/move.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../models/puzzle_objective.dart';
import '../providers/settings_provider.dart';
import '../screens/game_screen.dart' show GameMode;
import '../services/puzzle_alternatives.dart';
import '../services/puzzle_explanation.dart';
import '../services/puzzle_progress_service.dart';
import '../services/puzzle_recall.dart';
import '../services/puzzle_refutations.dart';
import '../services/random_puzzle_service.dart';
import '../utils/gib_parser.dart';
import '../utils/gib_puzzle_locator.dart';
import '../widgets/evaluation_bar.dart';
import '../widgets/game_notification_overlay.dart';
import '../widgets/janggi_board_widget.dart';
import '../widgets/player_info_bar.dart';

enum PuzzleTerminalStatus {
  none,
  solved,
  failed,
}

PieceColor? puzzleWinnerFromReason(String? reason) {
  switch (reason) {
    case 'blue_wins_checkmate':
    case 'blue_wins_capture':
    case 'blue_wins_points':
      return PieceColor.blue;
    case 'red_wins_checkmate':
    case 'red_wins_capture':
    case 'red_wins_points':
      return PieceColor.red;
    default:
      return null;
  }
}

PuzzleTerminalStatus evaluatePuzzleTerminalStatus({
  required GameState gameState,
  required PieceColor playerColor,
  required int playerSolvedMoveCount,
  required int playerTotalMoveCount,
}) {
  final withinMoveLimit = playerSolvedMoveCount <= playerTotalMoveCount;
  if (gameState.isGameOver) {
    final winner = puzzleWinnerFromReason(gameState.gameOverReason);
    if (winner == playerColor && withinMoveLimit) {
      return PuzzleTerminalStatus.solved;
    }
    return PuzzleTerminalStatus.failed;
  }

  if (gameState.currentPlayer != playerColor &&
      gameState.currentPlayerHasNoEscape &&
      withinMoveLimit) {
    return PuzzleTerminalStatus.solved;
  }

  if (gameState.currentPlayerHasNoEscape) {
    return PuzzleTerminalStatus.failed;
  }

  return PuzzleTerminalStatus.none;
}

/// Puzzle play screen.
/// Player controls the side to move in the puzzle.
/// If the player deviates from the stored line, the puzzle still succeeds
/// as long as the opponent has no legal reply within the allowed player moves.
class PuzzleGameScreen extends StatefulWidget {
  const PuzzleGameScreen({
    super.key,
    required this.game,
  }) : review = null;

  PuzzleGameScreen.review(PuzzleRecall entry, {super.key})
      : game = entry.game,
        review = entry;

  final Map<String, dynamic> game;
  final PuzzleRecall? review;

  @override
  State<PuzzleGameScreen> createState() => _PuzzleGameScreenState();
}

enum _PuzzleAction { retryHere, retry, hint, leave, next, home }

class _PuzzleGameScreenState extends State<PuzzleGameScreen> {
  late final GameState _gameState;

  bool _isInitialized = false;
  bool _isAutoPlaying = false;
  bool _showingResult = false;
  bool _attemptResultRecorded = false;
  bool _cleanReview = true;
  bool _restoreFailed = false;
  int get _reviewBoundary => widget.review?.prefix.length ?? 0;

  List<String> _primaryMoves = <String>[];
  List<String>? _alternativeMoves;
  List<String> get _solutionMoves => _alternativeMoves ?? _primaryMoves;
  int _solutionStartIndex = 0;
  int _solutionIndex = 0;
  int _lastValidatedMoveCount = 0;
  int _targetPlayerMoveCount = 0;
  bool _isFollowingSolutionLine = true;

  PieceColor _playerColor = PieceColor.blue;
  String _objectiveType = PuzzleObjective.mate;
  Map<String, dynamic> _objective = <String, dynamic>{};
  MaterialGainRuntimeResult? _materialGainResult;

  @override
  void initState() {
    super.initState();
    _gameState = GameState(
      gameMode: GameMode.twoPlayer,
      ruleMode: context.read<SettingsProvider>().ruleMode,
    );
    _gameState.addListener(_onGameStateChanged);
    _initializePuzzle();
  }

  @override
  void dispose() {
    _gameState.removeListener(_onGameStateChanged);
    _gameState.dispose();
    super.dispose();
  }

  void _onGameStateChanged() {
    if (!_isInitialized) return;

    final historyLength = _gameState.moveHistory.length;

    if (historyLength < _lastValidatedMoveCount) {
      _recomputeProgressFromHistory();
      return;
    }

    if (_showingResult || historyLength == _lastValidatedMoveCount) {
      return;
    }
    if (historyLength == 0) {
      return;
    }

    _recomputeProgressFromHistory();

    if (_handleMaterialGainProgress()) {
      return;
    }

    final terminalStatus = evaluatePuzzleTerminalStatus(
      gameState: _gameState,
      playerColor: _playerColor,
      playerSolvedMoveCount: _playerSolvedMoveCount(),
      playerTotalMoveCount: _playerTotalMoveCount(),
    );
    switch (terminalStatus) {
      case PuzzleTerminalStatus.solved:
        _finishAttempt(solved: true);
        return;
      case PuzzleTerminalStatus.failed:
        _handlePuzzleFailure();
        return;
      case PuzzleTerminalStatus.none:
        break;
    }

    if (_gameState.currentPlayer != _playerColor) {
      _respondToPlayer();
    }
  }

  Future<void> _respondToPlayer() async {
    if (!_isFollowingSolutionLine &&
        _playerTotalMoveCount() == 3 &&
        widget.game['mateIn'] == 3) {
      final history = List<Move>.of(_gameState.moveHistory);
      final raw = await PuzzleRefutations.lookup(widget.game, history);
      if (!mounted ||
          !_isInitialized ||
          _showingResult ||
          _gameState.moveHistory.isEmpty ||
          !identical(history.last, _gameState.moveHistory.last)) {
        return;
      }
      final move = raw == null ? null : _parseSolutionMove(raw.uci);
      if (move != null && raw != null) {
        final reply = move.copyWith(isPass: move.from == move.to);
        if (_gameState.canPlayMove(reply)) {
          await _finishAttempt(
              solved: false,
              verifiedReply: reply,
              bikjang: raw.bikjang,
              counterCheck: raw.counterCheck);
          return;
        }
      }
    }
    if (_playerSolvedMoveCount() >= _playerTotalMoveCount()) {
      _handlePuzzleFailure();
      return;
    }
    await _playOpponentMoveIfNeeded();
  }

  Future<void> _initializePuzzle() async {
    try {
      _isInitialized = false;
      _isAutoPlaying = false;
      _showingResult = false;
      _attemptResultRecorded = false;
      _lastValidatedMoveCount = 0;
      _targetPlayerMoveCount = 0;
      _isFollowingSolutionLine = true;
      _alternativeMoves = null;
      _materialGainResult = null;

      final fen = widget.game['fen'] as String?;
      final solution = widget.game['solution'] as List<dynamic>?;
      final normalizedObjective = PuzzleObjective.normalizePuzzleMap(
        widget.game,
      );
      _objectiveType =
          normalizedObjective[PuzzleObjective.keyObjectiveType] as String;
      _objective = Map<String, dynamic>.from(
        normalizedObjective[PuzzleObjective.keyObjective] as Map,
      );

      if (fen != null && solution != null && solution.isNotEmpty) {
        _primaryMoves = List<String>.from(solution);
        _solutionStartIndex = 0;
        _solutionIndex = 0;
        _targetPlayerMoveCount =
            PuzzleObjective.playerMoveCount(normalizedObjective);

        final toMove = widget.game['toMove'] as String? ?? 'blue';
        _playerColor = toMove == 'red' ? PieceColor.red : PieceColor.blue;

        _gameState.setPositionFromFen(fen, _playerColor);
        final prefix = widget.review?.prefix;
        if (prefix != null && prefix.isNotEmpty) {
          final moves =
              prefix.map(_parseSolutionMove).whereType<Move>().toList();
          if (moves.length != prefix.length ||
              !(await _gameState.restorePuzzlePrefix(moves))) {
            if (mounted) setState(() => _restoreFailed = true);
            return;
          }
          if (!mounted) return;
          _alternativeMoves = alternativeMateLine(
              fen: fen, primary: _primaryMoves, opening: prefix.first);
          _recomputeProgressFromHistory();
        }

        setState(() {
          _isInitialized = true;
        });

        _playOpponentMoveIfNeeded();
        return;
      }

      final moves = List<String>.from(widget.game['moves'] ?? const <String>[]);
      if (moves.isEmpty) {
        return;
      }

      _primaryMoves = moves;
      _solutionStartIndex =
          await GibPuzzleLocator.findPuzzleStartPosition(moves);
      if (!mounted) return;
      _solutionIndex = _solutionStartIndex;
      _targetPlayerMoveCount =
          PuzzleObjective.playerMoveCount(normalizedObjective);

      final board =
          GibParser.replayMovesToPosition(moves, upToMove: _solutionStartIndex);
      if (board == null) {
        return;
      }

      final nextMoveNumber = _solutionStartIndex + 1;
      _playerColor =
          (nextMoveNumber % 2 == 1) ? PieceColor.red : PieceColor.blue;

      _gameState.setPuzzlePosition(board, _playerColor);

      setState(() {
        _isInitialized = true;
      });

      _playOpponentMoveIfNeeded();
    } catch (error) {
      debugPrint('Error initializing puzzle: $error');
      if (mounted) setState(() => _restoreFailed = true);
    }
  }

  Future<void> _playOpponentMoveIfNeeded() async {
    if (!_isInitialized || !mounted) return;
    if (_isAutoPlaying || _showingResult) return;
    if (_gameState.currentPlayer == _playerColor) return;

    Move? autoMove = _expectedSolutionMoveForCurrentTurn();
    if (autoMove == null && _isMaterialGainPuzzle) {
      _handlePuzzleDataFailure(message: '검증된 응수 수순을 찾지 못했습니다.');
      return;
    }
    if (autoMove == null) {
      await _gameState.getHint();
      if (!mounted ||
          !_isInitialized ||
          _gameState.currentPlayer == _playerColor) {
        return;
      }
      autoMove = _gameState.hintMove;
      if (_gameState.showHint) {
        _gameState.hideHint();
      }
    }

    if (autoMove == null) {
      debugPrint('No opponent response available for current puzzle state.');
      _handlePuzzleDataFailure(message: '검증된 응수 수순을 찾지 못했습니다.');
      return;
    }

    final piece = _gameState.board.getPiece(autoMove.from);
    if (piece == null || piece.color != _gameState.currentPlayer) {
      debugPrint('Auto move mismatch for ${autoMove.toUCI()}');
      _handlePuzzleDataFailure(message: '검증된 응수 수순이 현재 국면과 맞지 않습니다.');
      return;
    }

    if (!_gameState.canPlayMove(
      autoMove,
      requiredColor: _gameState.currentPlayer,
    )) {
      debugPrint('Auto move is not playable: ${autoMove.toUCI()}');
      _handlePuzzleDataFailure(message: '검증된 응수 수순이 현재 규칙과 맞지 않습니다.');
      return;
    }

    _isAutoPlaying = true;
    if (mounted) {
      setState(() {});
    }

    try {
      await Future.delayed(const Duration(milliseconds: 220));
      if (!mounted || !_isInitialized) return;

      await _gameState.onSquareTapped(autoMove.from);
      await _gameState.onSquareTapped(autoMove.to);
    } finally {
      _isAutoPlaying = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  void _handlePuzzleDataFailure({required String message}) {
    // An unavailable response cannot establish that the player's move failed.
    _finishAttempt(solved: false, problem: message, dataError: true);
  }

  void _handlePuzzleFailure({String? message}) {
    _finishAttempt(solved: false, problem: message);
  }

  Future<void> _resetPuzzle({bool withHint = false}) async {
    if (_gameState.isAnimating || _isAutoPlaying) return;
    setState(() => _isInitialized = false);
    await _initializePuzzle();
    if (!mounted || !withHint || !_canPlayerMove()) return;
    final hint = _expectedSolutionMoveForCurrentTurn();
    if (hint != null && _gameState.canPlayMove(hint)) {
      _savePracticePosition(hint: true);
      _gameState.setManualHint(hint.from, hint.to);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('이 국면에서 첫 수 힌트를 확인할 수 없어요.')),
      );
    }
  }

  void _undoPuzzleTurn() {
    if (_isAutoPlaying || _showingResult || _gameState.isAnimating) return;
    if (_gameState.moveHistory.length <= _reviewBoundary) return;

    if (_gameState.currentPlayer == _playerColor &&
        _gameState.moveHistory.isNotEmpty) {
      _gameState.undoMove();
    }
    if (_gameState.moveHistory.isNotEmpty) {
      _gameState.undoMove();
    }
  }

  Future<void> _handleBoardTap(Position position) async {
    if (!_canPlayerMove()) return;
    await _gameState.onSquareTapped(position);
  }

  bool _canPlayerMove() {
    return _isInitialized &&
        !_isAutoPlaying &&
        !_showingResult &&
        _gameState.currentPlayer == _playerColor;
  }

  int _playerSolvedMoveCount() {
    return (_gameState.moveHistory.length + 1) ~/ 2;
  }

  int _playerTotalMoveCount() {
    if (_targetPlayerMoveCount > 0) {
      return _targetPlayerMoveCount;
    }

    final totalMoves = (_solutionMoves.length - _solutionStartIndex).clamp(
      0,
      _solutionMoves.length,
    );
    return (totalMoves + 1) ~/ 2;
  }

  void _recomputeProgressFromHistory() {
    final history = _gameState.moveHistory;
    // Undoing the opening must also restore the original hint and reply.
    if (history.isEmpty) {
      _alternativeMoves = null;
    } else if (history.length == 1 &&
        !_isMaterialGainPuzzle &&
        _playerColor == PieceColor.blue &&
        _targetPlayerMoveCount == 3 &&
        _solutionStartIndex == 0) {
      _alternativeMoves = alternativeMateLine(
        fen: widget.game['fen'] as String?,
        primary: _primaryMoves,
        opening: history.first.toUCI(),
      );
    }
    var matchedMoves = 0;

    while (_solutionStartIndex + matchedMoves < _solutionMoves.length &&
        matchedMoves < history.length) {
      final expectedMove = _parseSolutionMove(
          _solutionMoves[_solutionStartIndex + matchedMoves]);
      final actualMove = history[matchedMoves];
      if (expectedMove == null || expectedMove != actualMove) {
        break;
      }
      matchedMoves++;
    }

    _solutionIndex = _solutionStartIndex + matchedMoves;
    _isFollowingSolutionLine = matchedMoves == history.length;
    _lastValidatedMoveCount = history.length;

    if (_gameState.showHint) {
      _gameState.hideHint();
    }
  }

  bool get _isMaterialGainPuzzle =>
      _objectiveType == PuzzleObjective.materialGain;

  bool _handleMaterialGainProgress() {
    if (!_isMaterialGainPuzzle) {
      return false;
    }

    if (!_isFollowingSolutionLine) {
      _handlePuzzleFailure(
        message: '이 문제는 기물을 잡는 순서까지 확인해요. '
            '내 ${_playerSolvedMoveCount()}번째 수가 예시와 달라 이후의 이득을 확인할 수 없어요. '
            '복기에서 어느 말을 옮겼는지 확인해 보세요.',
      );
      return true;
    }

    if (_solutionIndex >= _solutionMoves.length) {
      final result = PuzzleObjective.evaluateMaterialGain(
        objective: _objective,
        playerColor: _playerColor,
        capturedByBlue: _gameState.capturedByBlue,
        capturedByRed: _gameState.capturedByRed,
      );
      _materialGainResult = result;
      if (result.success) {
        _finishAttempt(solved: true);
      } else {
        _handlePuzzleFailure();
      }
      return true;
    }

    if (_gameState.isGameOver || _gameState.currentPlayerHasNoEscape) {
      _handlePuzzleFailure(message: '기물 교환을 끝까지 확인하기 전에 대국이 끝났어요.');
      return true;
    }

    if (_gameState.currentPlayer != _playerColor) {
      _playOpponentMoveIfNeeded();
    }
    return true;
  }

  Move? _expectedSolutionMoveForCurrentTurn() {
    if (!_isFollowingSolutionLine) return null;
    if (_solutionIndex < _solutionStartIndex ||
        _solutionIndex >= _solutionMoves.length) {
      return null;
    }

    final move = _parseSolutionMove(_solutionMoves[_solutionIndex]);
    if (move == null) return null;

    final piece = _gameState.board.getPiece(move.from);
    if (piece == null || piece.color != _gameState.currentPlayer) {
      return null;
    }

    return move;
  }

  PieceColor _oppositeColor(PieceColor color) {
    return color == PieceColor.blue ? PieceColor.red : PieceColor.blue;
  }

  String _sideLabel(PieceColor color) {
    return color == PieceColor.blue ? '초' : '한';
  }

  String get _objectiveInstruction {
    if (widget.review != null) {
      return '복습 · 막혔던 자리에서 남은 수를 두세요. 힌트 없이 풀어 보세요.';
    }
    if (_alternativeMoves != null && _isFollowingSolutionLine) {
      return '다른 외통 첫 수를 찾았어요. 이어서 풀거나 대표 수순을 연습해 보세요.';
    }
    return PuzzleObjective.instructionForPuzzle(<String, dynamic>{
      'objectiveType': _objectiveType,
      'objective': _objective,
      'mateIn': widget.game['mateIn'],
      'solution': _solutionMoves,
    });
  }

  Future<void> _finishAttempt({
    required bool solved,
    String? problem,
    bool dataError = false,
    Move? verifiedReply,
    bool bikjang = false,
    bool counterCheck = false,
  }) async {
    if (!mounted || _showingResult) return;
    setState(() => _showingResult = true);
    if (!dataError) {
      if (!solved) _savePracticePosition(hint: false);
      // A suffix is not a full solve. Review mode is deliberately isolated
      // from official successes, streaks and randomized feed quotas.
      if (widget.review == null) {
        _recordAttemptResult(solved: solved);
      } else if (solved && _cleanReview) {
        _cleanReview = false;
        unawaited(_persist(widget.review!.advance()));
      }
    }

    final state = _gameState;
    Move? reply;
    if (!solved &&
        !_isMaterialGainPuzzle &&
        !state.isGameOver &&
        state.currentPlayer != _playerColor &&
        problem == null) {
      final candidate = verifiedReply ?? state.firstLegalMoveForCurrentPlayer;
      if (candidate != null && state.canPlayMove(candidate)) reply = candidate;
    }
    final explanation = PuzzleExplanation.fromPosition(
      board: state.board,
      history: state.moveHistory,
      solved: solved,
      moveLimit: _playerTotalMoveCount(),
      inCheck: state.isInCheck,
      gameOverReason: state.gameOverReason,
      legalReply: reply,
      verified: verifiedReply != null,
      bikjang: bikjang,
      counterCheck: counterCheck,
      gain: _materialGainResult,
      minimumGain: _objective['minNetMaterialGainCp'] as int?,
      problem: problem,
    );
    final settings = context.read<SettingsProvider>();
    final generated = widget.game['feedType'] == 'generated';
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final action = await showDialog<_PuzzleAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _PuzzleResultDialog(
        explanation: explanation,
        solved: solved,
        generated: generated,
        reviewing: widget.review != null,
        dataError: dataError,
        flipBoard: _playerColor == PieceColor.red,
        boardSkin: settings.boardSkin,
        pieceSkin: settings.pieceSkin,
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _PuzzleAction.retryHere:
        // A review response is only a preview. Undo an actual opponent
        // move only when a complete pair was played.
        if (_gameState.moveHistory.length.isEven) _gameState.undoMove();
        _gameState.undoMove();
        setState(() {
          _attemptResultRecorded = false;
          _materialGainResult = null;
          _showingResult = false;
        });
      case _PuzzleAction.retry:
      case _PuzzleAction.hint:
        await _resetPuzzle(withHint: action == _PuzzleAction.hint);
      case _PuzzleAction.home:
        Navigator.popUntil(context, (route) => route.isFirst);
      case _PuzzleAction.next:
      case _PuzzleAction.leave:
      case null:
        Navigator.pop(context, solved);
    }
  }

  void _recordAttemptResult({required bool solved}) {
    if (_attemptResultRecorded) {
      return;
    }

    final puzzleId = widget.game['id'] as String?;
    if (puzzleId == null || puzzleId.isEmpty) {
      return;
    }

    _attemptResultRecorded = true;
    final completedAt = DateTime.now();
    if (solved) {
      unawaited(
        PuzzleProgressService.recordSolvedAttempt(
          puzzleId,
          completedAt: completedAt,
        ),
      );
    } else {
      unawaited(
        PuzzleProgressService.recordFailedAttempt(
          puzzleId,
          completedAt: completedAt,
        ),
      );
    }

    if (widget.game['feedType'] == 'generated') {
      unawaited(
        RandomPuzzleService.recordAttempt(
          puzzleId: puzzleId,
          solved: solved,
          completedAt: completedAt,
        ),
      );
    }
  }

  Move? _parseSolutionMove(String rawMove) {
    final move = rawMove.trim();

    final uciMatch = RegExp(
      r'^([a-i])(10|[1-9])([a-i])(10|[1-9])$',
      caseSensitive: false,
    ).firstMatch(move);

    if (uciMatch != null) {
      final from = _parseUciSquare('${uciMatch.group(1)}${uciMatch.group(2)}');
      final to = _parseUciSquare('${uciMatch.group(3)}${uciMatch.group(4)}');
      if (from != null && to != null) {
        return Move(from: from, to: to);
      }
    }

    final gib = GibParser.parseGibMove(move);
    if (gib != null) {
      return Move(from: gib['from']!, to: gib['to']!);
    }

    return null;
  }

  Position? _parseUciSquare(String square) {
    if (square.length < 2) return null;

    final fileCode = square[0].toLowerCase().codeUnitAt(0);
    final minFile = 'a'.codeUnitAt(0);
    final maxFile = 'i'.codeUnitAt(0);
    if (fileCode < minFile || fileCode > maxFile) return null;

    final rank = int.tryParse(square.substring(1));
    if (rank == null || rank < 1 || rank > 10) return null;

    return Position(
      file: fileCode - minFile,
      rank: rank - 1,
    );
  }

  Future<void> _persist(Future<bool> operation) async {
    try {
      await operation;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('복습 일정을 기기에 저장하지 못했어요.')),
        );
      }
    }
  }

  void _savePracticePosition({required bool hint}) {
    _cleanReview = false;
    if (_isMaterialGainPuzzle || _solutionStartIndex != 0) return;
    final history = _gameState.moveHistory;
    // If an earlier move already departed from the verified line, restart
    // there rather than from an arbitrary engine reply to that move.
    final maxLength = hint ? history.length : history.length - 1;
    if (maxLength < 0) return;
    final matched = _solutionIndex.clamp(0, maxLength);
    final prefix = history
        .take(matched - matched % 2)
        .map((move) => move.toUCI())
        .toList();
    unawaited(_persist(PuzzleRecall.remember(widget.game, prefix, hint: hint)));
  }

  Future<void> _pieceOnly() async {
    final move = _expectedSolutionMoveForCurrentTurn();
    if (!_canPlayerMove() || move == null || !_gameState.canPlayMove(move)) {
      return;
    }
    final piece = _gameState.board.getPiece(move.from);
    if (piece == null) return;
    _savePracticePosition(hint: true);
    if (_gameState.showHint) _gameState.hideHint();
    if (_gameState.selectedPosition != move.from) {
      await _gameState.onSquareTapped(move.from);
    }
    if (!mounted) return;
    final name =
        piece.type == PieceType.soldier && piece.color == PieceColor.red
            ? '병'
            : PuzzleObjective.pieceTypeLabel(piece.type);
    final square =
        '${String.fromCharCode(65 + move.from.file)}${move.from.rank + 1}';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('$square의 $name 선택 · 표시된 칸 중 어디로 갈까요?')));
  }

  Future<void> _toggleHint() async {
    if (_gameState.showHint) {
      _gameState.hideHint();
      return;
    }
    if (!_canPlayerMove()) return;

    final move = _expectedSolutionMoveForCurrentTurn();
    if (move != null) {
      _savePracticePosition(hint: true);
      _gameState.setManualHint(move.from, move.to);
      return;
    }

    await _gameState.getHint();
  }

  @override
  Widget build(BuildContext context) {
    if (_restoreFailed) {
      return Scaffold(
          body: Center(
              child: TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('이 위치를 복원할 수 없어요. 돌아가기'),
      )));
    }
    return ChangeNotifierProvider<GameState>.value(
      value: _gameState,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5E6D3),
        body: SafeArea(
          child: !_isInitialized
              ? const Center(child: CircularProgressIndicator())
              : Consumer<GameState>(
                  builder: (context, gameState, child) {
                    final settings = context.watch<SettingsProvider>();
                    final playerColor = _playerColor;
                    final opponentColor = _oppositeColor(playerColor);
                    final flipBoard = playerColor == PieceColor.red;

                    final topColor = opponentColor;
                    final bottomColor = playerColor;
                    final topCaptured = topColor == PieceColor.red
                        ? gameState.capturedByRed
                        : gameState.capturedByBlue;
                    final bottomCaptured = bottomColor == PieceColor.red
                        ? gameState.capturedByRed
                        : gameState.capturedByBlue;

                    return Stack(
                      children: [
                        Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 16,
                              ),
                              color: Colors.black.withValues(alpha: 0.8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.arrow_back,
                                          color: Colors.white,
                                        ),
                                        onPressed: () => Navigator.pop(context),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          widget.game['title'] ?? '퍼즐',
                                          style: const TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '진행: ${_playerSolvedMoveCount()} / ${_playerTotalMoveCount()}',
                                        style: const TextStyle(
                                          color: Colors.amber,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 56,
                                      right: 8,
                                    ),
                                    child: Text(
                                      _objectiveInstruction,
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.82,
                                        ),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PlayerInfoBar(
                              name: '${_sideLabel(topColor)} (AI)',
                              isTop: true,
                              capturedPieces: topCaptured,
                              pieceColor: _oppositeColor(topColor),
                              pieceSkin: settings.pieceSkin,
                              onTap: () {},
                            ),
                            Expanded(
                              child: Container(
                                color: Colors.black12,
                                child: Row(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 18,
                                        horizontal: 2,
                                      ),
                                      child: EvaluationBar(
                                        score: gameState.evaluationScore,
                                        type: gameState.evaluationType,
                                        isBlueTurn: gameState.currentPlayer ==
                                            PieceColor.blue,
                                        visible: gameState.showEvaluation,
                                      ),
                                    ),
                                    Expanded(
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: AspectRatio(
                                            aspectRatio: 9 / 10,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black
                                                        .withValues(alpha: 0.3),
                                                    blurRadius: 10,
                                                    spreadRadius: 2,
                                                  ),
                                                ],
                                              ),
                                              child: JanggiBoardWidget(
                                                board: gameState.board,
                                                selectedPosition:
                                                    gameState.selectedPosition,
                                                validMoves:
                                                    gameState.validMoves,
                                                onSquareTapped: _canPlayerMove()
                                                    ? _handleBoardTap
                                                    : null,
                                                flipBoard: flipBoard,
                                                animatingMove:
                                                    gameState.animatingMove,
                                                isAnimating:
                                                    gameState.isAnimating,
                                                animatingPiece:
                                                    gameState.animatingPiece,
                                                hintMove: gameState.showHint
                                                    ? gameState.hintMove
                                                    : null,
                                                boardSkin: settings.boardSkin,
                                                pieceSkin: settings.pieceSkin,
                                                showCoordinates:
                                                    settings.showCoordinates,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                ),
                              ),
                            ),
                            PlayerInfoBar(
                              name: '${_sideLabel(bottomColor)} (Player)',
                              isTop: false,
                              capturedPieces: bottomCaptured,
                              pieceColor: _oppositeColor(bottomColor),
                              pieceSkin: settings.pieceSkin,
                              onTap: () {},
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 16,
                              ),
                              decoration: const BoxDecoration(
                                color: Color(0xFF3E2723),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 4,
                                    offset: Offset(0, -2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  _buildGameButton(
                                    icon: Icons.refresh,
                                    label: widget.review != null
                                        ? '복습 초기화'
                                        : _alternativeMoves == null
                                            ? '다시 시작'
                                            : '대표 수순',
                                    color: Colors.white,
                                    onPressed: _canPlayerMove() &&
                                            !gameState.isAnimating
                                        ? () => _resetPuzzle(
                                            withHint: widget.review == null &&
                                                _alternativeMoves != null)
                                        : null,
                                  ),
                                  _buildGameButton(
                                    icon: Icons.touch_app_outlined,
                                    label: '기물만',
                                    color: Colors.amber,
                                    onPressed: _canPlayerMove() &&
                                            !gameState.isAnimating &&
                                            _expectedSolutionMoveForCurrentTurn() !=
                                                null
                                        ? _pieceOnly
                                        : null,
                                  ),
                                  _buildGameButton(
                                    icon: Icons.lightbulb,
                                    label: '힌트',
                                    color: Colors.amber,
                                    onPressed: _canPlayerMove() &&
                                            !gameState.isAnimating
                                        ? _toggleHint
                                        : null,
                                  ),
                                  _buildGameButton(
                                    icon: Icons.undo,
                                    label: '무르기',
                                    color: Colors.blueAccent,
                                    onPressed: _canPlayerMove() &&
                                            !gameState.isAnimating &&
                                            gameState.moveHistory.length >
                                                _reviewBoundary
                                        ? _undoPuzzleTurn
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (gameState.showCheckNotification)
                          const GameNotificationOverlay(
                            type: NotificationType.check,
                          ),
                        if (gameState.showEscapeCheckNotification)
                          const GameNotificationOverlay(
                            type: NotificationType.escapeCheck,
                          ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  Widget _buildGameButton({
    required IconData icon,
    required String label,
    required Color color,
    VoidCallback? onPressed,
  }) {
    return Expanded(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: color,
          disabledForegroundColor: Colors.grey,
          padding: const EdgeInsets.symmetric(vertical: 6),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 30),
          const SizedBox(height: 3),
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}

/// Review navigates immutable snapshots only. It never plays a move, requests
/// an engine hint, or records a second result for this attempt.
class _PuzzleResultDialog extends StatefulWidget {
  const _PuzzleResultDialog({
    required this.explanation,
    required this.solved,
    required this.generated,
    required this.reviewing,
    required this.dataError,
    required this.flipBoard,
    required this.boardSkin,
    required this.pieceSkin,
  });

  final PuzzleExplanation explanation;
  final bool solved;
  final bool generated;
  final bool reviewing;
  final bool dataError;
  final bool flipBoard;
  final String boardSkin;
  final String pieceSkin;

  @override
  State<_PuzzleResultDialog> createState() => _PuzzleResultDialogState();
}

class _PuzzleResultDialogState extends State<_PuzzleResultDialog> {
  bool get _retry => !widget.solved && !widget.dataError;
  late int? _step = _retry ? 0 : null;

  @override
  Widget build(BuildContext context) {
    final frames = _retry && _step != null
        ? widget.explanation.retryFrames
        : widget.explanation.frames;
    final step = _step;
    final playing = step != null;
    final last = frames.length - 1;
    final title = widget.dataError
        ? '문제 확인이 필요해요'
        : widget.solved
            ? (widget.reviewing ? '복습 완료' : '퍼즐 완료')
            : '다시 도전해 보세요';
    final skip = widget.generated && (widget.solved || widget.dataError);
    void finish(_PuzzleAction action) => Navigator.pop(context, action);

    return PopScope<_PuzzleAction>(
      canPop: !playing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && playing) setState(() => _step = null);
      },
      child: Dialog(
        backgroundColor: const Color(0xFFFFF9EF),
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: SizedBox(
          width: 396,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  playing ? (_retry ? '어디서 막혔을까요?' : '내 수 복기') : title,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                if (playing) ...[
                  Text(
                    frames[step].label,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  AspectRatio(
                    aspectRatio: 9 / 10,
                    child: IgnorePointer(
                      child: JanggiBoardWidget(
                        board: frames[step].board,
                        flipBoard: widget.flipBoard,
                        hintMove: frames[step].arrow,
                        boardSkin: widget.boardSkin,
                        pieceSkin: widget.pieceSkin,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(frames[step].description,
                      style: const TextStyle(height: 1.35)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: '이전 장면',
                        icon: const Icon(Icons.chevron_left),
                        onPressed: step == 0
                            ? null
                            : () => setState(() => _step = step - 1),
                      ),
                      Text('${step + 1} / ${frames.length}'),
                      if (_retry && step != last)
                        TextButton.icon(
                          onPressed: () => setState(() => _step = step + 1),
                          icon: const Icon(Icons.chevron_right),
                          label:
                              Text(step == 0 && last > 1 ? '상대 수 보기' : '결과 보기'),
                        )
                      else
                        IconButton(
                          tooltip: '다음 장면',
                          icon: const Icon(Icons.chevron_right),
                          onPressed: step == last
                              ? null
                              : () => setState(() => _step = step + 1),
                        ),
                    ],
                  ),
                ] else ...[
                  if (last > 0) ...[
                    Text(
                      '${frames[last - 1].label}  ·  ${frames[last - 1].description}',
                      style: const TextStyle(
                        color: Color(0xFF704521),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(widget.explanation.reason,
                      style: const TextStyle(height: 1.5)),
                  if (widget.reviewing)
                    const Text('복습 결과는 기존 문제 풀이 기록과 따로 관리해요.'),
                  if (widget.dataError) const Text('이번 시도는 오답으로 기록하지 않았어요.'),
                  if (last > 0)
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _step = 0),
                      icon: const Icon(Icons.replay),
                      label: const Text('내 수 복기'),
                    ),
                ],
                const SizedBox(height: 8),
                if (_retry)
                  FilledButton.icon(
                    onPressed: () => finish(_PuzzleAction.retryHere),
                    icon: const Icon(Icons.undo),
                    label: const Text('이 자리에서 다시 두기'),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (playing)
                      TextButton(
                        onPressed: () => setState(() => _step = null),
                        child: const Text('결과로'),
                      )
                    else ...[
                      TextButton(
                        onPressed: () => finish(
                          widget.generated || widget.reviewing
                              ? _PuzzleAction.home
                              : _PuzzleAction.leave,
                        ),
                        child: Text(widget.generated || widget.reviewing
                            ? '메인 메뉴'
                            : '목록으로'),
                      ),
                      if (!widget.solved && !widget.dataError)
                        TextButton(
                          onPressed: () => finish(_PuzzleAction.hint),
                          child: Text(
                              widget.reviewing ? '복습 힌트로 재도전' : '첫 수 힌트로 재도전'),
                        ),
                      FilledButton(
                        onPressed: () => finish(
                          skip ? _PuzzleAction.next : _PuzzleAction.retry,
                        ),
                        child: Text(skip ? '다음 문제' : '다시 풀기'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
