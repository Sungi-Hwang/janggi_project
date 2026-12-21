import 'package:flutter/foundation.dart';
import '../models/board.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../models/move.dart';
import '../models/puzzle_objective.dart';
import '../models/rule_mode.dart';
import '../stockfish_ffi.dart';
import '../utils/stockfish_converter.dart';
import '../screens/game_screen.dart' show GameMode;
import '../services/sound_manager.dart';

class _UndoSnapshot {
  final Board board;
  final PieceColor currentPlayer;
  final Map<String, int> positionHistory;
  final int halfMoveClock;
  final List<Piece> capturedByRed;
  final List<Piece> capturedByBlue;
  final bool isInCheck;

  const _UndoSnapshot({
    required this.board,
    required this.currentPlayer,
    required this.positionHistory,
    required this.halfMoveClock,
    required this.capturedByRed,
    required this.capturedByBlue,
    required this.isInCheck,
  });
}

/// Manages the game state and logic
class GameState extends ChangeNotifier {
  static const bool _verboseInputLog = false;
  static const bool _verboseRulesLog = false;
  static const bool _verboseEngineLog = true;

  final Board _board = Board();
  PieceColor _currentPlayer = PieceColor.blue; // Blue (초) starts first
  Position? _selectedPosition;
  List<Position> _validMoves = [];
  List<Move> _moveHistory = [];
  final List<_UndoSnapshot> _undoHistory = [];

  // Game mode
  final GameMode _gameMode;
  final RuleMode _ruleMode;

  // AI settings
  int _aiDepth = 5; // Default: 중수 (Medium)
  int _aiThinkingTimeSec = 5; // Max thinking time per AI move
  PieceColor _aiColor = PieceColor.red; // AI plays as Red (한) by default
  bool _isEngineThinking = false;
  String _statusMessage = 'Blue to move (초 선공)';
  bool _isGameOver = false;

  // Sound manager
  final SoundManager _soundManager = SoundManager();

  // For repetition detection - track board positions (FEN strings)
  final Map<String, int> _positionHistory = {};
  int _halfMoveClock =
      0; // For 50-move rule (counts half-moves since last capture/pawn move)
  String _rootFen = '';
  EnginePositionState? _engineState;

  // Piece setup configurations
  PieceSetup _blueSetup =
      PieceSetup.horseElephantHorseElephant; // Default: 마상마상
  PieceSetup _redSetup = PieceSetup.horseElephantHorseElephant; // Default: 마상마상

  // Game over details
  String? _gameOverReason;

  // Animation state
  Move? _animatingMove; // The move currently being animated
  bool _isAnimating = false;
  Piece? _animatingPiece; // The piece being animated

  // Notification state
  bool _isInCheck = false; // Whether current player is in check
  bool _showCheckNotification = false; // Trigger for check notification
  bool _showEscapeCheckNotification =
      false; // Trigger for escape check notification

  // Captured pieces
  final List<Piece> _capturedByRed = []; // Pieces captured by Red (한)
  final List<Piece> _capturedByBlue = []; // Pieces captured by Blue (초)

  // Hint state
  Move? _hintMove; // The AI-suggested move
  bool _showHint = false; // Whether to show hint arrow (can change)

  // Evaluation state
  int? _evaluationScore; // Current score (cp or mate)
  String? _evaluationType; // 'cp' or 'mate'
  bool _showEvaluation = false; // Whether to show the evaluation bar

  // Getters
  Board get board => _board;
  PieceColor get currentPlayer => _currentPlayer;
  Position? get selectedPosition => _selectedPosition;
  List<Position> get validMoves => _validMoves;
  List<Move> get moveHistory => _moveHistory;
  bool get isEngineThinking => _isEngineThinking;
  String get statusMessage => _statusMessage;
  bool get isGameOver => _isGameOver;
  String? get gameOverReason => _gameOverReason;
  int get aiDepth => _aiDepth;
  int get aiThinkingTimeSec => _aiThinkingTimeSec;
  PieceColor get aiColor => _aiColor;
  Move? get animatingMove => _animatingMove;
  bool get isAnimating => _isAnimating;
  Piece? get animatingPiece => _animatingPiece;
  bool get isInCheck => _isInCheck;
  bool get showCheckNotification => _showCheckNotification;
  bool get showEscapeCheckNotification => _showEscapeCheckNotification;
  List<Piece> get capturedByRed => _capturedByRed;
  List<Piece> get capturedByBlue => _capturedByBlue;
  Move? get hintMove => _hintMove;
  bool get showHint => _showHint;
  int? get evaluationScore => _evaluationScore;
  String? get evaluationType => _evaluationType;
  bool get showEvaluation => _showEvaluation;
  bool get canPass => _engineState?.canPass ?? false;
  RuleMode get ruleMode => _ruleMode;
  Move? get firstLegalMoveForCurrentPlayer =>
      _findFirstLegalMoveForCurrentPlayer();
  bool get currentPlayerHasLegalMove =>
      _findFirstLegalMoveForCurrentPlayer() != null;
  bool get currentPlayerHasNoEscape => !currentPlayerHasLegalMove;

  bool canPlayMove(Move move, {PieceColor? requiredColor}) {
    return _isMovePlayableForRule(
      move,
      requiredColor: requiredColor ?? _currentPlayer,
    );
  }

  void _logInput(String message) {
    if (_verboseInputLog) {
      debugPrint(message);
    }
  }

  void _logRules(String message) {
    if (_verboseRulesLog) {
      debugPrint(message);
    }
  }

  void _logEngine(String message) {
    if (_verboseEngineLog) {
      debugPrint(message);
    }
  }

  /// Set AI difficulty level (depth)
  void setAIDifficulty(int depth) {
    _aiDepth = depth.clamp(1, 15);
    _logEngine('AI difficulty set to depth: $_aiDepth');
    notifyListeners();
  }

  /// Set AI color (which side AI plays)
  void setAIColor(PieceColor color) {
    _aiColor = color;
    _logEngine(
        'AI color set to: ${color == PieceColor.blue ? "초 (Blue)" : "한 (Red)"}');
    notifyListeners();
  }

  /// Set AI max thinking time (seconds)
  void setAIThinkingTimeSec(int seconds) {
    _aiThinkingTimeSec = seconds.clamp(1, 30);
    notifyListeners();
  }

  GameState({
    GameMode gameMode = GameMode.vsAI,
    int aiDifficulty = 5,
    int aiThinkingTimeSec = 5,
    PieceColor aiColor = PieceColor.red,
    PieceSetup blueSetup = PieceSetup.horseElephantHorseElephant,
    PieceSetup redSetup = PieceSetup.horseElephantHorseElephant,
    RuleMode ruleMode = RuleMode.casualDefault,
  })  : _gameMode = gameMode,
        _ruleMode = ruleMode,
        _aiDepth = aiDifficulty,
        _aiThinkingTimeSec = aiThinkingTimeSec,
        _aiColor = aiColor {
    _blueSetup = blueSetup;
    _redSetup = redSetup;
    _initializeGame();
  }

  /// Getter for game mode
  GameMode get gameMode => _gameMode;

  void _initializeGame() {
    _board.setupInitialPosition(
      blueSetup: _blueSetup,
      redSetup: _redSetup,
    );
    _currentPlayer = PieceColor.blue; // Blue (초) starts first
    _selectedPosition = null;
    _validMoves = [];
    _moveHistory = [];
    _undoHistory.clear();
    _isGameOver = false;
    _gameOverReason = null;
    _positionHistory.clear();
    _halfMoveClock = 0;
    _capturedByRed.clear();
    _capturedByBlue.clear();

    // Record initial position
    final initialFen = StockfishConverter.boardToFEN(_board, _currentPlayer);
    _rootFen = initialFen;
    _positionHistory[initialFen] = 1;

    _syncEngineState();
    _refreshEvaluation();
    notifyListeners();

    // If AI is Blue (초), AI should move first
    if (_gameMode == GameMode.vsAI && _aiColor == PieceColor.blue) {
      Future.microtask(() => _getAIMove());
    }
  }

  /// Set piece setup configurations and restart game
  void setPieceSetup({
    required PieceSetup blueSetup,
    required PieceSetup redSetup,
  }) {
    _blueSetup = blueSetup;
    _redSetup = redSetup;
    _initializeGame();
  }

  // Getters for piece setup
  PieceSetup get blueSetup => _blueSetup;
  PieceSetup get redSetup => _redSetup;
  String get _engineVariantName => _ruleMode.engineVariantName;
  bool get _usesHistoricalEngineState => _ruleMode.usesHistoricalEngineState;
  bool get _usesEngineLegality => _ruleMode.usesEngineLegality;
  bool get _appliesImmediateDrawRules => _ruleMode.appliesImmediateDrawRules;
  bool get _allowsLocalStatusSupplements =>
      _ruleMode.allowsLocalStatusSupplements;

  List<String> _moveHistoryUci() =>
      _moveHistory.map((move) => move.toUCI()).toList(growable: false);

  String _currentFen() => StockfishConverter.boardToFEN(_board, _currentPlayer);
  String get _baseStatusMessage =>
      _currentPlayer == PieceColor.blue ? 'Blue to move' : 'Red to move';

  PieceColor? _winnerColorFromEngine(String winner) {
    switch (winner) {
      case 'blue':
        return PieceColor.blue;
      case 'red':
        return PieceColor.red;
      default:
        return null;
    }
  }

  String _colorLabel(PieceColor color) {
    return color == PieceColor.blue ? 'Blue (초)' : 'Red (한)';
  }

  String _pointsStatusMessage(PieceColor winner, String reason) {
    final winnerLabel = _colorLabel(winner);
    switch (reason) {
      case 'bikjang':
        return 'Bikjang! $winnerLabel wins on points.';
      case 'pass':
        return '$winnerLabel wins on points after consecutive pass.';
      default:
        return '$winnerLabel wins on points.';
    }
  }

  Iterable<String> _engineLegalMoves({bool includePass = true}) sync* {
    final legalMoves = _engineState?.legalMoves;
    if (legalMoves == null) {
      return;
    }

    for (final legalMove in legalMoves) {
      if (includePass || !StockfishFFI.isPassUciMove(legalMove)) {
        yield legalMove;
      }
    }
  }

  Move? _firstEnginePassMove() {
    for (final legalMove in _engineLegalMoves()) {
      if (StockfishFFI.isPassUciMove(legalMove)) {
        return _parseUciMove(legalMove);
      }
    }
    return null;
  }

  bool _isMovePlayableForRule(
    Move move, {
    required PieceColor requiredColor,
  }) {
    if (_usesEngineLegality) {
      return _isEngineLegalMove(move, requiredColor: requiredColor);
    }

    if (move.isPass) {
      final normalized = move.toUCI().toLowerCase();
      return _engineLegalMoves().any(
        (candidate) => candidate.toLowerCase() == normalized,
      );
    }

    final piece = _board.getPiece(move.from);
    if (piece == null || piece.color != requiredColor) {
      return false;
    }

    return _getValidMovesForPosition(move.from).contains(move.to);
  }

  Move? _firstPlayableEngineMoveFor(
    PieceColor color, {
    bool includePass = false,
  }) {
    for (final legalMove in _engineLegalMoves(includePass: includePass)) {
      final parsedMove = _parseUciMove(legalMove);
      if (parsedMove == null) {
        continue;
      }
      if (_isMovePlayableForRule(parsedMove, requiredColor: color)) {
        return parsedMove;
      }
    }
    return null;
  }

  void _clearHintState({bool refreshEvaluation = false}) {
    _hintMove = null;
    _showHint = false;
    if (refreshEvaluation) {
      _refreshEvaluation();
    }
  }

  void _setHintState(Move move) {
    _hintMove = move;
    _showHint = true;
    _refreshEvaluation();
  }

  String _winnerReason(PieceColor winner, String suffix) {
    return winner == PieceColor.blue ? 'blue_wins_$suffix' : 'red_wins_$suffix';
  }

  String _statusMessageForGameOverReason(String reason) {
    switch (reason) {
      case 'blue_wins_checkmate':
        return 'Checkmate! ${_colorLabel(PieceColor.blue)} wins!';
      case 'blue_wins_capture':
        return 'Game Over! ${_colorLabel(PieceColor.blue)} wins by capturing the King!';
      case 'red_wins_checkmate':
        return 'Checkmate! ${_colorLabel(PieceColor.red)} wins!';
      case 'red_wins_capture':
        return 'Game Over! ${_colorLabel(PieceColor.red)} wins by capturing the King!';
      case 'blue_wins_points':
        return '${_colorLabel(PieceColor.blue)} wins on points!';
      case 'red_wins_points':
        return '${_colorLabel(PieceColor.red)} wins on points!';
      case 'threefold_repetition':
        return 'Draw by threefold repetition!';
      case 'fifty_move_rule':
        return 'Draw by 50-move rule!';
      case 'draw':
        return 'Game drawn.';
      default:
        return _statusMessage;
    }
  }

  void _applyGameOverStatus(String reason, {String? customMessage}) {
    _isGameOver = true;
    _gameOverReason = reason;
    _statusMessage = customMessage ?? _statusMessageForGameOverReason(reason);
  }

  void _showCheckEnteredNotification() {
    if (_restoringPuzzle) return;
    _showCheckNotification = true;
    _soundManager.playCheck();
    Future.delayed(const Duration(milliseconds: 1500), () {
      _showCheckNotification = false;
      notifyListeners();
    });
  }

  void _triggerEscapeCheckNotification() {
    if (_restoringPuzzle) return;
    _showCheckNotification = false;
    _showEscapeCheckNotification = true;
    _soundManager.playEscapeCheck();
    Future.delayed(const Duration(milliseconds: 1500), () {
      _showEscapeCheckNotification = false;
      notifyListeners();
    });
  }

  EnginePositionState? _fetchEngineState() {
    if (_usesHistoricalEngineState) {
      return StockfishFFI.getPositionState(
        variant: _engineVariantName,
        rootFen: _rootFen,
        moves: _moveHistoryUci(),
      );
    }

    return StockfishFFI.getPositionState(
      variant: _engineVariantName,
      rootFen: _currentFen(),
    );
  }

  String _exactEngineUciForMove(
    Position from,
    Position to, {
    bool isPass = false,
    String? fallback,
  }) {
    for (final candidate in _engineLegalMoves()) {
      final parsed = _parseUciMove(candidate);
      if (parsed == null) {
        continue;
      }
      if (parsed.from == from && parsed.to == to && parsed.isPass == isPass) {
        return candidate;
      }
    }

    return fallback ?? StockfishConverter.moveToUCI(from, to);
  }

  List<Position> _engineVerifiedMovesFor(Position from) {
    final destinations = <Position>[];
    for (final candidate in _engineLegalMoves(includePass: false)) {
      final parsed = _parseUciMove(candidate);
      if (parsed == null || parsed.isPass) {
        continue;
      }
      if (parsed.from == from) {
        destinations.add(parsed.to);
      }
    }

    return destinations;
  }

  bool _isEngineLegalMove(Move move, {PieceColor? requiredColor}) {
    final normalized = move.toUCI().toLowerCase();
    final matches = _engineLegalMoves().any(
      (candidate) => candidate.toLowerCase() == normalized,
    );
    if (!matches) {
      return false;
    }

    if (move.isPass) {
      return true;
    }

    final piece = _board.getPiece(move.from);
    if (piece == null) {
      return false;
    }

    return requiredColor == null || piece.color == requiredColor;
  }

  bool _applyCasualImmediateDrawRules() {
    if (!_appliesImmediateDrawRules) {
      return false;
    }

    if (_isThreefoldRepetition()) {
      _applyGameOverStatus('threefold_repetition');
      _isInCheck = false;
      return true;
    }

    if (_isFiftyMoveRule()) {
      _applyGameOverStatus('fifty_move_rule');
      _isInCheck = false;
      return true;
    }

    return false;
  }

  Future<String?> _requestBestMove({
    required int depth,
    required int movetime,
  }) async {
    if (_usesHistoricalEngineState) {
      if (_engineState == null) {
        _logEngine(
          '_requestBestMove: history-based engine state unavailable in official mode',
        );
        return null;
      }

      return StockfishFFI.getBestMoveFromHistoryIsolated(
        variant: _engineVariantName,
        rootFen: _rootFen,
        moves: _moveHistoryUci(),
        depth: depth,
        movetime: movetime,
      );
    }

    return StockfishFFI.getBestMoveIsolated(
      variant: _engineVariantName,
      fen: _currentFen(),
      depth: depth,
      movetime: movetime,
    );
  }

  void _syncEngineState({bool updateStatusMessage = true}) {
    try {
      StockfishFFI.init(variant: _engineVariantName);
      _engineState = _fetchEngineState();
    } catch (e) {
      _engineState = null;
      debugPrint('_syncEngineState: Error: $e');
    }

    if (updateStatusMessage) {
      _updateStatusMessage();
    }
  }

  /// Update status message with current player and check indication
  void _updateStatusMessage() {
    final state = _engineState;
    final previouslyInCheck = _isInCheck;

    if (state != null) {
      final localInCheck = _isKingInCheck(_currentPlayer);
      final localCheckmate = localInCheck && _isCheckmate(_currentPlayer);
      final allowLocalSupplements = _allowsLocalStatusSupplements;
      _isInCheck = allowLocalSupplements
          ? (localInCheck || state.inCheck)
          : state.inCheck;
      _isGameOver = allowLocalSupplements
          ? (state.gameOver || localCheckmate)
          : state.gameOver;

      if (_isGameOver) {
        if (allowLocalSupplements && localCheckmate && !state.gameOver) {
          final winnerColor = _currentPlayer == PieceColor.blue
              ? PieceColor.red
              : PieceColor.blue;
          _applyGameOverStatus(_winnerReason(winnerColor, 'checkmate'));
          return;
        }

        final winnerColor = _winnerColorFromEngine(state.winner);
        if (state.reason == 'checkmate' && winnerColor != null) {
          _applyGameOverStatus(_winnerReason(winnerColor, 'checkmate'));
        } else if (winnerColor != null) {
          _applyGameOverStatus(
            _winnerReason(winnerColor, 'points'),
            customMessage: _pointsStatusMessage(winnerColor, state.reason),
          );
        } else {
          _applyGameOverStatus('draw');
        }
        return;
      }

      if (_applyCasualImmediateDrawRules()) {
        return;
      }

      _gameOverReason = null;
      final baseMessage = _baseStatusMessage;

      if (_isInCheck) {
        _statusMessage = '$baseMessage - CHECK!';
        if (!previouslyInCheck) {
          _showCheckEnteredNotification();
        }
        return;
      }

      _statusMessage = state.bikjang ? '$baseMessage - BIKJANG' : baseMessage;

      if (previouslyInCheck) {
        _triggerEscapeCheckNotification();
      }
      return;
    }

    final localInCheck = _isKingInCheck(_currentPlayer);
    final localCheckmate = localInCheck && _isCheckmate(_currentPlayer);
    final statusBaseMessage = _baseStatusMessage;

    _isGameOver = localCheckmate;
    if (statusBaseMessage.isNotEmpty) {
      final baseMessage = statusBaseMessage;

      if (_isGameOver) {
        final winnerColor = _currentPlayer == PieceColor.blue
            ? PieceColor.red
            : PieceColor.blue;
        _applyGameOverStatus(_winnerReason(winnerColor, 'checkmate'));
        _logRules(
            '_updateStatusMessage: CHECKMATE - ${_currentPlayer.name} has no legal moves and is in check');
        return;
      }

      if (_applyCasualImmediateDrawRules()) {
        return;
      }

      _gameOverReason = null;
      final wasInCheck = previouslyInCheck;
      _isInCheck = localInCheck;

      if (_isInCheck) {
        _statusMessage = '$baseMessage - CHECK!';
        _logRules('_updateStatusMessage: ${_currentPlayer.name} is in CHECK');

        if (!wasInCheck) {
          _showCheckEnteredNotification();
        }
      } else {
        _statusMessage = baseMessage;

        if (wasInCheck && !_isInCheck) {
          _triggerEscapeCheckNotification();
          _logRules(
              '_updateStatusMessage: ${_currentPlayer.name} escaped check');
        }
      }
    }
  }

  /// Clear check notification (called after it's been shown)
  void clearCheckNotification() {
    _showCheckNotification = false;
    notifyListeners();
  }

  /// Start a new game
  void newGame() {
    _initializeGame();
  }

  Future<void> passTurn() async {
    if (_isGameOver || _isAnimating || _isEngineThinking) {
      return;
    }

    if (_gameMode == GameMode.vsAI && _currentPlayer == _aiColor) {
      return;
    }

    if (_engineState == null) {
      return;
    }

    final passMove = _firstEnginePassMove();
    if (passMove == null) {
      return;
    }

    _selectedPosition = null;
    _validMoves = [];
    notifyListeners();
    await _applyResolvedMove(passMove, isPlayerMove: true);
  }

  /// Apply custom start board if provided.
  /// When null, keeps current/default initialized state.
  void applyCustomStartPosition({
    required Board? customBoard,
    required PieceColor? startingPlayer,
  }) {
    if (customBoard == null || startingPlayer == null) {
      return;
    }
    _setBoardPosition(
      customBoard,
      startingPlayer,
      evaluateGameState: true,
    );
  }

  /// Set up a puzzle position from FEN string
  void setPositionFromFen(String fen, PieceColor startingPlayer) {
    _logInput('setPositionFromFen: $fen');

    // Parse FEN to Board
    final board = _parseFenToBoard(fen);
    if (board != null) {
      setPuzzlePosition(board, startingPlayer);
    } else {
      debugPrint('Failed to parse FEN');
    }
  }

  /// Parse FEN string to Board
  Board? _parseFenToBoard(String fen) {
    try {
      final board = Board();
      final parts = fen.split(' ');
      final ranks = parts[0].split('/');

      // FEN ranks go from rank 10 (top) to rank 1 (bottom)
      // Our board ranks go from 0 (bottom) to 9 (top)
      for (int fenRank = 0; fenRank < ranks.length && fenRank < 10; fenRank++) {
        int file = 0;
        for (int i = 0; i < ranks[fenRank].length && file < 9; i++) {
          final c = ranks[fenRank][i];
          if (int.tryParse(c) != null) {
            file += int.parse(c);
          } else {
            final piece = _fenCharToPiece(c);
            if (piece != null) {
              // Convert FEN rank to board rank
              final boardRank = 9 - fenRank;
              board.setPiece(Position(file: file, rank: boardRank), piece);
            }
            file++;
          }
        }
      }
      return board;
    } catch (e) {
      debugPrint('Error parsing FEN: $e');
      return null;
    }
  }

  /// Convert FEN character to Piece
  Piece? _fenCharToPiece(String c) {
    final isBlue = c == c.toUpperCase();
    final lower = c.toLowerCase();

    PieceType? type;
    switch (lower) {
      case 'k':
        type = PieceType.general;
        break;
      case 'a':
        type = PieceType.guard;
        break;
      case 'b':
        type = PieceType.elephant;
        break;
      case 'n':
        type = PieceType.horse;
        break;
      case 'r':
        type = PieceType.chariot;
        break;
      case 'c':
        type = PieceType.cannon;
        break;
      case 'p':
        type = PieceType.soldier;
        break;
    }

    if (type == null) return null;
    return Piece(type: type, color: isBlue ? PieceColor.blue : PieceColor.red);
  }

  /// Set up a puzzle position from FEN (for puzzle mode)
  void setPuzzlePosition(Board puzzleBoard, PieceColor startingPlayer) {
    _logInput('setPuzzlePosition: Setting up puzzle');
    _setBoardPosition(
      puzzleBoard,
      startingPlayer,
      evaluateGameState: false,
    );
    '${_currentPlayer == PieceColor.blue ? "초 (Blue)" : "한 (Red)"} to move';
  }

  /// Handle square tap
  Future<void> onSquareTapped(Position position) async {
    _logInput('onSquareTapped: position=$position');

    // Don't allow moves if game is over
    if (_isGameOver) {
      _logInput('onSquareTapped: Game is over, ignoring tap');
      return;
    }

    // Don't allow input during animation
    if (_isAnimating) {
      _logInput('onSquareTapped: Animation in progress, ignoring input');
      return;
    }

    if (_isEngineThinking) {
      _logInput('onSquareTapped: engine is thinking, ignoring');
      return;
    }

    // In AI mode, don't allow player to move during AI's turn
    if (_gameMode == GameMode.vsAI && _currentPlayer == _aiColor) {
      _logInput('onSquareTapped: AI turn, ignoring player input');
      return;
    }

    final piece = _board.getPiece(position);
    _logInput('onSquareTapped: piece at position=$piece');

    // If no piece selected yet
    if (_selectedPosition == null) {
      // Can only select current player's pieces
      if (piece != null && piece.color == _currentPlayer) {
        _logInput('onSquareTapped: selecting piece at $position');
        _selectedPosition = position;
        _validMoves = _getValidMovesForPosition(position);
        _logInput('onSquareTapped: found ${_validMoves.length} valid moves');
        notifyListeners();
      }
      return;
    }

    // If same square clicked, deselect
    if (_selectedPosition == position) {
      _logInput('onSquareTapped: deselecting piece');
      _selectedPosition = null;
      _validMoves = [];
      notifyListeners();
      return;
    }

    // If clicked on another piece of same color, select that instead
    if (piece != null && piece.color == _currentPlayer) {
      _logInput('onSquareTapped: selecting different piece at $position');
      _selectedPosition = position;
      _validMoves = _getValidMovesForPosition(position);
      _logInput(
          'onSquareTapped: found ${_validMoves.length} valid moves for new piece');
      notifyListeners();
      return;
    }

    // If clicked on a valid move position, make the move
    _logInput(
        'onSquareTapped: checking if $position is in valid moves: ${_validMoves.contains(position)}');
    if (_validMoves.contains(position)) {
      _logInput(
          'onSquareTapped: making move from $_selectedPosition to $position');
      // Clear highlights immediately before animation starts
      _validMoves = [];
      notifyListeners();

      await _makeMove(_selectedPosition!, position, isPlayerMove: true);
      _selectedPosition = null;
      notifyListeners();
    } else {
      _logInput(
          'onSquareTapped: position $position is NOT a valid move. Valid moves are: $_validMoves');
    }
  }

  bool _restoringPuzzle = false;

  /// Rebuild the same engine history, captures and check state as normal
  /// play, without showing a saved move as a new hint or playing its sound.
  Future<bool> restorePuzzlePrefix(List<Move> prefix) async {
    if (_gameMode != GameMode.twoPlayer ||
        _moveHistory.isNotEmpty ||
        _isAnimating ||
        _restoringPuzzle ||
        prefix.length.isOdd) {
      return false;
    }
    _restoringPuzzle = true;
    try {
      for (final move in prefix) {
        if (_isGameOver || !canPlayMove(move)) return false;
        await _applyResolvedMove(move);
      }
      return !_isGameOver;
    } finally {
      _restoringPuzzle = false;
    }
  }

  Future<void> _applyResolvedMove(Move move,
      {bool isPlayerMove = false}) async {
    final piece = _board.getPiece(move.from);
    if (piece == null) return;

    _undoHistory.add(_captureUndoSnapshot());

    if (_showHint) {
      _clearHintState();
    }

    _logInput(
        '_applyResolvedMove: ${move.isPass ? "pass" : "${move.from} -> ${move.to}"} (${move.toUCI()})');

    final resolvedEngineUci = _exactEngineUciForMove(
      move.from,
      move.to,
      isPass: move.isPass,
      fallback:
          move.engineUci ?? StockfishConverter.moveToUCI(move.from, move.to),
    );
    final captured = move.isPass ? null : _board.getPiece(move.to);

    final recordedMove = move.copyWith(
      capturedPiece: captured,
      engineUci: resolvedEngineUci,
    );

    if (!move.isPass && !_restoringPuzzle) {
      _isAnimating = true;
      _animatingPiece = piece;
      _animatingMove = recordedMove;
      notifyListeners();
      await Future.delayed(const Duration(milliseconds: 300));
    }
    if (!move.isPass) _board.movePiece(move.from, move.to);

    _moveHistory.add(recordedMove);

    if (captured != null) {
      if (piece.color == PieceColor.red) {
        _capturedByRed.add(captured);
      } else {
        _capturedByBlue.add(captured);
      }
      _halfMoveClock = 0;
      _positionHistory.clear();
      if (!_restoringPuzzle) _soundManager.playCapture();
    } else if (move.isPass) {
      _halfMoveClock++;
    } else {
      if (piece.type == PieceType.soldier) {
        _halfMoveClock = 0;
        _positionHistory.clear();
      } else {
        _halfMoveClock++;
      }
      if (!_restoringPuzzle) _soundManager.playMove();
    }

    if (captured != null && captured.type == PieceType.general) {
      _applyGameOverStatus(_winnerReason(piece.color, 'capture'));
    } else {
      _currentPlayer =
          _currentPlayer == PieceColor.blue ? PieceColor.red : PieceColor.blue;
      _recordPosition();
      if (_applyCasualImmediateDrawRules()) {
        _syncEngineState(updateStatusMessage: false);
      } else {
        _syncEngineState();
      }
    }

    _refreshEvaluation();

    final aiWon = _gameOverReason != null &&
        ((_aiColor == PieceColor.blue &&
                _gameOverReason!.startsWith('blue_wins')) ||
            (_aiColor == PieceColor.red &&
                _gameOverReason!.startsWith('red_wins')));
    if (_isGameOver && !_restoringPuzzle) {
      if (_gameMode == GameMode.vsAI) {
        if (aiWon) {
          _soundManager.playDefeat();
        } else {
          _soundManager.playVictory();
        }
      } else {
        _soundManager.playVictory();
      }
    }

    _isAnimating = false;
    _animatingMove = null;
    _animatingPiece = null;
    notifyListeners();

    if (!_isGameOver &&
        _gameMode == GameMode.vsAI &&
        _currentPlayer == _aiColor) {
      if (isPlayerMove) {
        final delayMs = _isInCheck ? 1000 : 300;
        await Future.delayed(Duration(milliseconds: delayMs));
        _getAIMove();
      } else {
        await _getAIMove();
      }
    }
  }

  /// Make a move on the board with animation
  Future<void> _makeMove(Position from, Position to,
      {bool isPlayerMove = false}) async {
    await _applyResolvedMove(
      Move(
        from: from,
        to: to,
        engineUci: _exactEngineUciForMove(
          from,
          to,
          fallback: StockfishConverter.moveToUCI(from, to),
        ),
      ),
      isPlayerMove: isPlayerMove,
    );
  }

  /// Get AI move from Stockfish
  Future<void> _getAIMove() async {
    _isEngineThinking = true;
    _statusMessage = 'AI thinking...';
    notifyListeners();

    try {
      _logEngine('_getAIMove: Starting AI move calculation');

      final searchTimeMs = _aiThinkingTimeSec * 1000;
      _logEngine(
          '_getAIMove: Requesting best move depth=$_aiDepth movetime=${_aiThinkingTimeSec}s ruleMode=${_ruleMode.name}...');
      final preferredBestMoveUci = await _requestBestMove(
        depth: _aiDepth,
        movetime: searchTimeMs,
      ).timeout(
        Duration(seconds: _aiThinkingTimeSec + 2),
        onTimeout: () {
          debugPrint('_getAIMove: Timeout waiting for Stockfish');
          return null;
        },
      );

      _logEngine('_getAIMove: Received best move: $preferredBestMoveUci');
      final resolvedBestMove = _resolveAiMove(preferredBestMoveUci);
      if (resolvedBestMove != null) {
        await _applyResolvedMove(resolvedBestMove);
      } else {
        _logEngine('_getAIMove: No legal AI move could be resolved');
        _statusMessage = 'AI could not resolve a legal move';
        _updateStatusMessage();
        _refreshEvaluation();
      }
    } catch (e, stackTrace) {
      _statusMessage = 'AI error: $e';
      debugPrint('AI move error: $e');
      debugPrint('Stack trace: $stackTrace');
      _currentPlayer = _humanColorFromAi();
      _updateStatusMessage();
      _refreshEvaluation();
    } finally {
      _isEngineThinking = false;
      _logEngine('_getAIMove: Calling final notifyListeners');
      notifyListeners();
    }
  }

  PieceColor _humanColorFromAi() {
    return _aiColor == PieceColor.blue ? PieceColor.red : PieceColor.blue;
  }

  Move? _resolveAiMove(String? bestMoveUCI) {
    final engineMove = _parseUciMove(bestMoveUCI);
    if (engineMove != null &&
        _isMovePlayableForRule(engineMove, requiredColor: _aiColor)) {
      return engineMove;
    }

    if (engineMove != null) {
      _logEngine(
          '_resolveAiMove: Discarding invalid engine move $bestMoveUCI for AI=$_aiColor');
    }

    final fallbackMove = _findFirstLegalMoveForCurrentPlayer();
    if (fallbackMove != null) {
      _logEngine(
          '_resolveAiMove: Falling back to first legal move ${StockfishConverter.toUCI(fallbackMove.from)} -> ${StockfishConverter.toUCI(fallbackMove.to)}');
    }
    return fallbackMove;
  }

  Move? _parseUciMove(String? uciMove) {
    if (uciMove == null) {
      return null;
    }

    final isPass = StockfishFFI.isPassUciMove(uciMove);
    if (!isPass && !StockfishFFI.isUsableUciMove(uciMove)) {
      return null;
    }

    try {
      int secondPartStart = 1;
      while (secondPartStart < uciMove.length &&
          uciMove[secondPartStart].codeUnitAt(0) >= '0'.codeUnitAt(0) &&
          uciMove[secondPartStart].codeUnitAt(0) <= '9'.codeUnitAt(0)) {
        secondPartStart++;
      }

      final fromUCI = uciMove.substring(0, secondPartStart);
      final toUCI = uciMove.substring(secondPartStart);
      final from = StockfishConverter.fromUCI(fromUCI);
      final to = StockfishConverter.fromUCI(toUCI);
      return Move(
        from: from,
        to: to,
        isPass: isPass,
        engineUci: uciMove.trim(),
      );
    } catch (e) {
      debugPrint('_parseUciMove: Failed to parse "$uciMove": $e');
      return null;
    }
  }

  Move? _findFirstLegalMoveForCurrentPlayer() {
    final engineMove = _firstPlayableEngineMoveFor(_currentPlayer);
    if (engineMove != null) {
      return engineMove;
    }

    final passMove = _firstEnginePassMove();
    if (passMove != null &&
        _isMovePlayableForRule(passMove, requiredColor: _currentPlayer)) {
      return passMove;
    }

    if (_usesHistoricalEngineState) {
      return null;
    }

    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final from = Position(file: file, rank: rank);
        final piece = _board.getPiece(from);
        if (piece == null || piece.color != _currentPlayer) {
          continue;
        }

        final validMoves = _getValidMovesForPosition(from);
        if (validMoves.isNotEmpty) {
          return Move(
            from: from,
            to: validMoves.first,
            engineUci: _exactEngineUciForMove(
              from,
              validMoves.first,
              fallback: StockfishConverter.moveToUCI(from, validMoves.first),
            ),
          );
        }
      }
    }

    return null;
  }

  /// Get valid moves for a position based on Janggi rules
  /// This includes check validation - moves that would leave the king in check are filtered out
  List<Position> _getValidMovesForPosition(Position from) {
    final piece = _board.getPiece(from);
    if (piece == null) return [];

    final state = _engineState;
    if (state != null && _usesEngineLegality) {
      if (piece.color != _currentPlayer) {
        return const <Position>[];
      }
      return _engineVerifiedMovesFor(from);
    }

    if (_usesEngineLegality) {
      return const <Position>[];
    }

    final moves = <Position>[];

    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final to = Position(file: file, rank: rank);
        if (to == from) continue;

        final targetPiece = _board.getPiece(to);
        if (targetPiece != null && targetPiece.color == piece.color) {
          continue;
        }

        if (_isValidMove(piece, from, to) && !_wouldMoveCauseCheck(from, to)) {
          moves.add(to);
        }
      }
    }

    return moves;
  }

  /// Check if a move is valid based on piece type and Janggi rules
  bool _isValidMove(Piece piece, Position from, Position to) {
    switch (piece.type) {
      case PieceType.general:
        // General can move one step orthogonally or diagonally within palace
        // Must stay in palace and can move along palace diagonals
        if (!from.isInPalace(isRedPalace: piece.color == PieceColor.red) ||
            !to.isInPalace(isRedPalace: piece.color == PieceColor.red)) {
          return false;
        }
        return _isOneStepMove(from, to);

      case PieceType.guard:
        // Guard moves like general
        if (!from.isInPalace(isRedPalace: piece.color == PieceColor.red) ||
            !to.isInPalace(isRedPalace: piece.color == PieceColor.red)) {
          return false;
        }
        return _isOneStepMove(from, to);

      case PieceType.horse:
        // Horse moves in L shape (1 orthogonal + 1 diagonal)
        // Must check if path is blocked
        return _isValidHorseMove(from, to);

      case PieceType.elephant:
        // Elephant moves in extended L shape (1 orthogonal + 2 diagonal)
        // Must check if path is blocked
        return _isValidElephantMove(from, to);

      case PieceType.chariot:
        // Chariot moves orthogonally any distance with clear path
        // Also can move along palace diagonals
        if (_isOrthogonalMove(from, to)) {
          return _isPathClear(from, to);
        }

        // Check palace diagonal movement
        // IMPORTANT: Palace diagonal rules depend on the palace the piece is
        // currently standing in, not the piece's color.
        final palaceColor = _sharedPalaceColor(from, to);
        if (palaceColor != null) {
          if (_isValidPalaceDiagonalMove(from, to, palaceColor)) {
            return _isPalaceDiagonalPathClear(from, to, palaceColor);
          }
        }

        return false;

      case PieceType.cannon:
        // Cannon moves orthogonally, must jump over exactly one piece
        // Also can move along palace diagonals
        // Cannot capture another cannon
        final targetPiece = _board.getPiece(to);
        if (targetPiece != null && targetPiece.type == PieceType.cannon) {
          return false;
        }

        // Check orthogonal movement
        if (_isOrthogonalMove(from, to)) {
          return _isValidCannonMove(from, to);
        }

        // Check palace diagonal movement
        final palaceColor = _sharedPalaceColor(from, to);
        if (palaceColor != null) {
          // For cannon, we don't use _isPalaceDiagonal because it doesn't support corner-to-corner
          // Instead, _isValidCannonDiagonalMove handles all diagonal cases
          return _isValidCannonDiagonalMove(from, to, palaceColor);
        }

        return false;

      case PieceType.soldier:
        // Soldier moves one step forward or sideways (not backward)
        return _isValidSoldierMove(piece, from, to);
    }
  }

  /// Check if horse move is valid (L-shape with blocking check)
  bool _isValidHorseMove(Position from, Position to) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;

    // Check L-shape pattern
    if (fileDiff.abs() == 2 && rankDiff.abs() == 1) {
      // Moving horizontally first
      final blockPos = Position(
        file: from.file + (fileDiff > 0 ? 1 : -1),
        rank: from.rank,
      );
      return _board.getPiece(blockPos) == null;
    } else if (fileDiff.abs() == 1 && rankDiff.abs() == 2) {
      // Moving vertically first
      final blockPos = Position(
        file: from.file,
        rank: from.rank + (rankDiff > 0 ? 1 : -1),
      );
      return _board.getPiece(blockPos) == null;
    }
    return false;
  }

  /// Check if elephant move is valid (extended L-shape with blocking check)
  bool _isValidElephantMove(Position from, Position to) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;

    // Check extended L-shape pattern
    if (fileDiff.abs() == 3 && rankDiff.abs() == 2) {
      // Moving horizontally first (1 horizontal, then 2 diagonal)
      final block1 = Position(
        file: from.file + (fileDiff > 0 ? 1 : -1),
        rank: from.rank,
      );
      final block2 = Position(
        file: from.file + (fileDiff > 0 ? 2 : -2),
        rank: from.rank + (rankDiff > 0 ? 1 : -1),
      );
      return _board.getPiece(block1) == null && _board.getPiece(block2) == null;
    } else if (fileDiff.abs() == 2 && rankDiff.abs() == 3) {
      // Moving vertically first (1 vertical, then 2 diagonal)
      final block1 = Position(
        file: from.file,
        rank: from.rank + (rankDiff > 0 ? 1 : -1),
      );
      final block2 = Position(
        file: from.file + (fileDiff > 0 ? 1 : -1),
        rank: from.rank + (rankDiff > 0 ? 2 : -2),
      );
      return _board.getPiece(block1) == null && _board.getPiece(block2) == null;
    }
    return false;
  }

  /// Check if cannon move is valid (must jump exactly one piece)
  bool _isValidCannonMove(Position from, Position to) {
    if (!_isOrthogonalMove(from, to)) return false;

    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;

    final fileStep = fileDiff == 0 ? 0 : (fileDiff > 0 ? 1 : -1);
    final rankStep = rankDiff == 0 ? 0 : (rankDiff > 0 ? 1 : -1);

    var current = Position(
      file: from.file + fileStep,
      rank: from.rank + rankStep,
    );

    int piecesJumped = 0;

    // Count pieces between from and to
    while (current != to) {
      final piece = _board.getPiece(current);
      if (piece != null) {
        piecesJumped++;
        // Cannon cannot jump over another cannon
        if (piece.type == PieceType.cannon) {
          return false;
        }
      }
      current = Position(
        file: current.file + fileStep,
        rank: current.rank + rankStep,
      );
    }

    // Must jump exactly one piece
    return piecesJumped == 1;
  }

  /// Check if cannon diagonal move in palace is valid (must jump exactly one piece)
  bool _isValidCannonDiagonalMove(
      Position from, Position to, bool isRedPalace) {
    final centerFile = 4;
    final centerRank = isRedPalace ? 8 : 1;
    final center = Position(file: centerFile, rank: centerRank);

    // Cannon MUST jump over exactly one piece on diagonal - NEVER moves without jumping!
    // Palace diagonal paths (STRAIGHT diagonals):
    // Blue: (d0)-(e1)-(f2) and (f0)-(e1)-(d2)
    // Red: (d7)-(e8)-(f9) and (f7)-(e8)-(d9)

    // Case 1: Corner to corner (jumping through center)
    if (from != center && to != center) {
      // Check if from and to are on the same diagonal line
      // Valid corner pairs: (d0, f2) and (f0, d2) for blue palace
      // Valid corner pairs: (d7, f9) and (f7, d9) for red palace
      final fileDiff = (to.file - from.file).abs();
      final rankDiff = (to.rank - from.rank).abs();

      // Corner to corner must be 2 steps diagonally
      if (fileDiff != 2 || rankDiff != 2) {
        return false;
      }

      final centerPiece = _board.getPiece(center);
      // Must have exactly one piece at center to jump over
      if (centerPiece != null && centerPiece.type != PieceType.cannon) {
        return true;
      }
      return false;
    }

    // Case 2: Center to corner or corner to center (ONE step diagonal)
    // For cannon, this is NOT allowed because there's no piece to jump over!
    // Cannon cannot move one step diagonally - it must jump over a piece
    // Example: e1(center) → d0(corner) is INVALID for cannon (no piece to jump)
    // Only valid if jumping: e1 → (jump over piece at intermediate) → corner

    if (from == center || to == center) {
      final cornerPos = from == center ? to : from;
      final centerPos = center;

      final fileDiff = (cornerPos.file - centerPos.file).abs();
      final rankDiff = (cornerPos.rank - centerPos.rank).abs();

      // One-step diagonal move (center to/from adjacent corner)
      if (fileDiff == 1 && rankDiff == 1) {
        // For cannon, one-step diagonal is NEVER allowed (no piece to jump over)
        // The diagonal line is direct: d0-e1 or e1-f2, etc.
        return false;
      }

      // Shouldn't reach here for valid palace positions
      return false;
    }

    return false;
  }

  /// Check if soldier move is valid
  bool _isValidSoldierMove(Piece piece, Position from, Position to) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;

    // Soldiers can move forward or sideways, never backward
    // Blue (楚) is at bottom (ranks 0-3), moves UP (increasing rank)
    // Red (漢) is at top (ranks 6-9), moves DOWN (decreasing rank)
    if (piece.color == PieceColor.blue) {
      // Blue moves up (increasing rank)
      // Forward: one step up
      if (rankDiff == 1 && fileDiff == 0) return true;
      // Sideways: one step left or right (same rank)
      if (rankDiff == 0 && fileDiff.abs() == 1) return true;
      // In palace, can move along valid palace diagonal lines (forward only)
      if (from.isInPalace(isRedPalace: false) &&
          to.isInPalace(isRedPalace: false) &&
          rankDiff == 1 &&
          fileDiff.abs() == 1) {
        // Must be on a valid palace diagonal line
        return _isPalaceDiagonal(from, to, false);
      }
    } else {
      // Red moves down (decreasing rank)
      // Forward: one step down
      if (rankDiff == -1 && fileDiff == 0) return true;
      // Sideways: one step left or right (same rank)
      if (rankDiff == 0 && fileDiff.abs() == 1) return true;
      // In palace, can move along valid palace diagonal lines (forward only)
      if (from.isInPalace(isRedPalace: true) &&
          to.isInPalace(isRedPalace: true) &&
          rankDiff == -1 &&
          fileDiff.abs() == 1) {
        // Must be on a valid palace diagonal line
        return _isPalaceDiagonal(from, to, true);
      }
    }

    return false;
  }

  /// Check if a move is along a palace diagonal line (for pieces that move 1 step)
  /// Palace diagonals only exist at specific positions:
  /// Blue palace (ranks 0-2, files 3-5):
  ///   (3,0)↔(4,1), (5,0)↔(4,1), (3,2)↔(4,1), (5,2)↔(4,1)
  /// Red palace (ranks 7-9, files 3-5):
  ///   (3,7)↔(4,8), (5,7)↔(4,8), (3,9)↔(4,8), (5,9)↔(4,8)
  bool _isPalaceDiagonal(Position from, Position to, bool isRedPalace) {
    final centerFile = 4; // e file
    final centerRank = isRedPalace ? 8 : 1; // Middle of palace

    // Valid diagonal connections to/from palace center
    final validDiagonals = [
      // Center to corners
      [
        Position(file: centerFile, rank: centerRank),
        Position(file: 3, rank: isRedPalace ? 7 : 0)
      ],
      [
        Position(file: centerFile, rank: centerRank),
        Position(file: 5, rank: isRedPalace ? 7 : 0)
      ],
      [
        Position(file: centerFile, rank: centerRank),
        Position(file: 3, rank: isRedPalace ? 9 : 2)
      ],
      [
        Position(file: centerFile, rank: centerRank),
        Position(file: 5, rank: isRedPalace ? 9 : 2)
      ],
    ];

    // Check if move matches any diagonal (in either direction)
    for (final diagonal in validDiagonals) {
      if ((from == diagonal[0] && to == diagonal[1]) ||
          (from == diagonal[1] && to == diagonal[0])) {
        return true;
      }
    }

    return false;
  }

  /// Check if chariot/cannon can move along palace diagonal (can move multiple steps)
  /// Chariot can move from corner to corner through center (if center is clear)
  /// e.g., d0 → e1 → f2 (Blue palace)
  bool _isValidPalaceDiagonalMove(
      Position from, Position to, bool isRedPalace) {
    // Must be diagonal move (same abs file and rank difference)
    final fileDiff = (to.file - from.file).abs();
    final rankDiff = (to.rank - from.rank).abs();
    if (fileDiff != rankDiff) return false;

    final centerFile = 4; // e file
    final centerRank = isRedPalace ? 8 : 1; // Middle of palace
    final center = Position(file: centerFile, rank: centerRank);

    // All palace diagonal moves must go through center
    // Valid moves:
    // 1. Corner to center (1 step): e.g., d0 → e1
    // 2. Center to corner (1 step): e.g., e1 → f2
    // 3. Corner to opposite corner (2 steps through center): e.g., d0 → f2

    // Define the 4 corners
    final corners = [
      Position(file: 3, rank: isRedPalace ? 7 : 0), // Bottom-left
      Position(file: 5, rank: isRedPalace ? 7 : 0), // Bottom-right
      Position(file: 3, rank: isRedPalace ? 9 : 2), // Top-left
      Position(file: 5, rank: isRedPalace ? 9 : 2), // Top-right
    ];

    // Check if from and to are on the same diagonal line
    // Case 1: from or to is center
    if (from == center) {
      return corners.contains(to);
    }
    if (to == center) {
      return corners.contains(from);
    }

    // Case 2: both are corners on opposite diagonal
    // d0(3,0) ↔ f2(5,2) or f0(5,0) ↔ d2(3,2)
    if (corners.contains(from) && corners.contains(to)) {
      // Check if they're on the same diagonal through center
      // Bottom-left ↔ Top-right: (3,0) ↔ (5,2) for Blue
      // Bottom-right ↔ Top-left: (5,0) ↔ (3,2) for Blue
      final baseRank = isRedPalace ? 7 : 0;
      final topRank = isRedPalace ? 9 : 2;

      return (from.file == 3 &&
              from.rank == baseRank &&
              to.file == 5 &&
              to.rank == topRank) ||
          (from.file == 5 &&
              from.rank == topRank &&
              to.file == 3 &&
              to.rank == baseRank) ||
          (from.file == 5 &&
              from.rank == baseRank &&
              to.file == 3 &&
              to.rank == topRank) ||
          (from.file == 3 &&
              from.rank == topRank &&
              to.file == 5 &&
              to.rank == baseRank);
    }

    return false;
  }

  /// Check if one-step move is valid within palace (orthogonal or valid diagonal)
  bool _isOneStepMove(Position from, Position to) {
    final fileDiff = (to.file - from.file).abs();
    final rankDiff = (to.rank - from.rank).abs();

    // Must be exactly one step
    if (fileDiff > 1 || rankDiff > 1) return false;
    if (fileDiff == 0 && rankDiff == 0) return false;

    // Orthogonal moves (horizontal/vertical) are always valid
    if (fileDiff == 0 || rankDiff == 0) return true;

    // Diagonal moves only valid along palace diagonal lines
    if (fileDiff == 1 && rankDiff == 1) {
      final isRedPalace = from.isInPalace(isRedPalace: true);
      return _isPalaceDiagonal(from, to, isRedPalace);
    }

    return false;
  }

  bool _isOrthogonalMove(Position from, Position to) {
    return from.file == to.file || from.rank == to.rank;
  }

  bool _isPathClear(Position from, Position to) {
    if (!_isOrthogonalMove(from, to)) return false;

    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;

    final fileStep = fileDiff == 0 ? 0 : (fileDiff > 0 ? 1 : -1);
    final rankStep = rankDiff == 0 ? 0 : (rankDiff > 0 ? 1 : -1);

    var current = Position(
      file: from.file + fileStep,
      rank: from.rank + rankStep,
    );

    while (current != to) {
      if (_board.getPiece(current) != null) {
        return false;
      }
      current = Position(
        file: current.file + fileStep,
        rank: current.rank + rankStep,
      );
    }

    return true;
  }

  bool? _sharedPalaceColor(Position from, Position to) {
    final inBluePalace = from.isInPalace(isRedPalace: false) &&
        to.isInPalace(isRedPalace: false);
    if (inBluePalace) {
      return false;
    }

    final inRedPalace =
        from.isInPalace(isRedPalace: true) && to.isInPalace(isRedPalace: true);
    if (inRedPalace) {
      return true;
    }

    return null;
  }

  /// Check if path is clear for palace diagonal move
  bool _isPalaceDiagonalPathClear(
      Position from, Position to, bool isRedPalace) {
    // For one-step diagonal, path is always clear
    if ((to.file - from.file).abs() == 1 && (to.rank - from.rank).abs() == 1) {
      return true;
    }

    // For multi-step diagonal (chariot/cannon in palace)
    final centerFile = 4;
    final centerRank = isRedPalace ? 8 : 1;
    final center = Position(file: centerFile, rank: centerRank);

    // Check if path goes through center
    // Path: corner → center or center → corner
    if (from == center || to == center) {
      // Direct diagonal, no pieces in between for 1-step
      return true;
    }

    // If both positions are corners, must go through center
    // Check if center is occupied
    return _board.getPiece(center) == null;
  }

  /// Check if a king of the given color is in check on a specific board
  /// Returns true if any opponent piece can attack the king
  bool _isKingInCheck(PieceColor kingColor, [Board? testBoard]) {
    final board = testBoard ?? _board;

    Position? kingPosition;
    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final pos = Position(file: file, rank: rank);
        final piece = board.getPiece(pos);
        if (piece != null &&
            piece.type == PieceType.general &&
            piece.color == kingColor) {
          kingPosition = pos;
          break;
        }
      }
      if (kingPosition != null) break;
    }

    if (kingPosition == null) {
      debugPrint('_isKingInCheck: No ${kingColor.name} king found!');
      return false;
    }

    _logRules(
        '_isKingInCheck: Checking if ${kingColor.name} king at $kingPosition is in check');

    final opponentColor =
        kingColor == PieceColor.blue ? PieceColor.red : PieceColor.blue;

    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final pos = Position(file: file, rank: rank);
        final piece = board.getPiece(pos);

        if (piece != null && piece.color == opponentColor) {
          if (_canAttackKingOnBoard(piece, pos, kingPosition, board)) {
            _logRules(
                '_isKingInCheck: YES! ${piece.color.name} ${piece.type.name} at $pos attacks king at $kingPosition');
            return true;
          }
        }
      }
    }

    _logRules('_isKingInCheck: No threats found to ${kingColor.name} king');
    return false;
  }

  /// Check if the current player is in checkmate
  /// Checkmate = king is in check AND no legal moves available
  bool _isCheckmate(PieceColor playerColor) {
    // First, check if the king is in check
    if (!_isKingInCheck(playerColor)) {
      return false; // Not in check, so can't be checkmate
    }

    // Check if there are any legal moves available
    // If any piece has at least one legal move, it's not checkmate
    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final pos = Position(file: file, rank: rank);
        final piece = _board.getPiece(pos);

        if (piece != null && piece.color == playerColor) {
          // Get valid moves for this piece (already filters out moves that leave king in check)
          final validMoves = _getValidMovesForPosition(pos);
          if (validMoves.isNotEmpty) {
            // Found at least one legal move, not checkmate
            return false;
          }
        }
      }
    }

    // King is in check and no legal moves available = checkmate
    return true;
  }

  /// Check for threefold repetition
  /// If the same position occurs 3 times, it's a draw
  bool _isThreefoldRepetition() {
    final currentFen = StockfishConverter.boardToFEN(_board, _currentPlayer);
    final count = _positionHistory[currentFen] ?? 0;
    return count >= 3;
  }

  /// Check for 50-move rule
  /// If 50 moves (100 half-moves) pass without a capture or pawn move, it's a draw
  bool _isFiftyMoveRule() {
    return _halfMoveClock >= 100;
  }

  /// Record the current position in history after a move
  void _recordPosition() {
    final currentFen = StockfishConverter.boardToFEN(_board, _currentPlayer);
    _positionHistory[currentFen] = (_positionHistory[currentFen] ?? 0) + 1;
    _logRules(
        '_recordPosition: Position count for this FEN: ${_positionHistory[currentFen]}');
  }

  _UndoSnapshot _captureUndoSnapshot() {
    return _UndoSnapshot(
      board: _board.copy(),
      currentPlayer: _currentPlayer,
      positionHistory: Map<String, int>.from(_positionHistory),
      halfMoveClock: _halfMoveClock,
      capturedByRed: List<Piece>.from(_capturedByRed),
      capturedByBlue: List<Piece>.from(_capturedByBlue),
      isInCheck: _isInCheck,
    );
  }

  void _restoreUndoSnapshot(_UndoSnapshot snapshot) {
    _copyBoard(snapshot.board);
    _currentPlayer = snapshot.currentPlayer;
    _positionHistory
      ..clear()
      ..addAll(snapshot.positionHistory);
    _halfMoveClock = snapshot.halfMoveClock;
    _capturedByRed
      ..clear()
      ..addAll(snapshot.capturedByRed);
    _capturedByBlue
      ..clear()
      ..addAll(snapshot.capturedByBlue);
    _isInCheck = snapshot.isInCheck;
  }

  void _setBoardPosition(
    Board sourceBoard,
    PieceColor startingPlayer, {
    required bool evaluateGameState,
  }) {
    _moveHistory.clear();
    _undoHistory.clear();
    _selectedPosition = null;
    _validMoves = [];
    _positionHistory.clear();
    _halfMoveClock = 0;
    _capturedByRed.clear();
    _capturedByBlue.clear();
    _hintMove = null;
    _showHint = false;
    _isGameOver = false;
    _gameOverReason = null;
    _isInCheck = false;
    _showCheckNotification = false;
    _showEscapeCheckNotification = false;
    _isAnimating = false;
    _animatingMove = null;
    _animatingPiece = null;
    _isEngineThinking = false;

    _copyBoard(sourceBoard);
    _currentPlayer = startingPlayer;

    final fen = StockfishConverter.boardToFEN(_board, _currentPlayer);
    _rootFen = fen;
    _positionHistory[fen] = 1;

    _syncEngineState(updateStatusMessage: evaluateGameState);
    if (!evaluateGameState) {
      _statusMessage =
          _currentPlayer == PieceColor.blue ? 'Blue to move' : 'Red to move';
    }

    _logInput(
        '_setBoardPosition: Setup complete, starting player: ${_currentPlayer.name}, evaluateGameState: $evaluateGameState');
    _refreshEvaluation();
    notifyListeners();

    if (!_isGameOver &&
        _gameMode == GameMode.vsAI &&
        _currentPlayer == _aiColor) {
      Future.microtask(() => _getAIMove());
    }
  }

  void _copyBoard(Board sourceBoard) {
    _board.clear();
    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final pos = Position(file: file, rank: rank);
        final piece = sourceBoard.getPiece(pos);
        if (piece != null) {
          _board.setPiece(pos, piece);
        }
      }
    }
  }

  /// Check if a move would leave the player's own king in check
  /// Returns true if the move would cause or leave the king in check (illegal move)
  bool _wouldMoveCauseCheck(Position from, Position to) {
    final piece = _board.getPiece(from);
    if (piece == null) return true; // Invalid move

    // Create a copy of the board to simulate the move
    final testBoard = _board.copy();
    testBoard.movePiece(from, to);

    // Check if this move would leave our own king in check
    return _isKingInCheck(piece.color, testBoard);
  }

  /// Validate move on a specific board (used for check detection)
  /// This is a version of _isValidMove that works on a test board
  bool _isValidMoveOnBoard(
      Piece piece, Position from, Position to, Board board) {
    switch (piece.type) {
      case PieceType.general:
      case PieceType.guard:
        // Must stay in palace and be one step move
        if (!from.isInPalace(isRedPalace: piece.color == PieceColor.red) ||
            !to.isInPalace(isRedPalace: piece.color == PieceColor.red)) {
          return false;
        }
        return _isOneStepMoveSimple(from, to);

      case PieceType.horse:
        return _isValidHorseMoveSimple(from, to, board);

      case PieceType.elephant:
        return _isValidElephantMoveSimple(from, to, board);

      case PieceType.chariot:
        if (_isOrthogonalMove(from, to)) {
          return _isPathClearOnBoard(from, to, board);
        }
        // Check palace diagonal movement
        // IMPORTANT: Check ACTUAL palace location, not piece color
        // A blue chariot can be in red palace and vice versa
        final inBluePalace = from.isInPalace(isRedPalace: false) &&
            to.isInPalace(isRedPalace: false);
        final inRedPalace = from.isInPalace(isRedPalace: true) &&
            to.isInPalace(isRedPalace: true);

        if (inBluePalace) {
          if (_isValidPalaceDiagonalMove(from, to, false)) {
            return _isPalaceDiagonalPathClearOnBoard(from, to, false, board);
          }
        } else if (inRedPalace) {
          if (_isValidPalaceDiagonalMove(from, to, true)) {
            return _isPalaceDiagonalPathClearOnBoard(from, to, true, board);
          }
        }
        return false;

      case PieceType.cannon:
        final targetPiece = board.getPiece(to);
        if (targetPiece != null && targetPiece.type == PieceType.cannon) {
          return false;
        }
        if (_isOrthogonalMove(from, to)) {
          return _isValidCannonMoveOnBoard(from, to, board);
        }
        final palaceColor = _sharedPalaceColor(from, to);
        if (palaceColor != null) {
          // Cannon can move multiple steps along palace diagonal (not just 1 step like guards)
          if (_isValidPalaceDiagonalMove(from, to, palaceColor)) {
            return _isValidCannonDiagonalMoveOnBoard(
                from, to, palaceColor, board);
          }
        }
        return false;

      case PieceType.soldier:
        return _isValidSoldierMoveSimple(piece, from, to);
    }
  }

  /// Check whether a piece attacks the king square on the given board.
  ///
  /// Attack detection must follow the same legality rules as ordinary captures.
  /// In particular, chariots and cannons can give check through palace
  /// diagonals when that capture is otherwise legal.
  bool _canAttackKingOnBoard(
      Piece piece, Position from, Position kingPosition, Board board) {
    return _isValidMoveOnBoard(piece, from, kingPosition, board);
  }

  // Helper methods for board-specific validation
  bool _isOneStepMoveSimple(Position from, Position to) {
    final fileDiff = (to.file - from.file).abs();
    final rankDiff = (to.rank - from.rank).abs();
    if (fileDiff > 1 || rankDiff > 1) return false;
    if (fileDiff == 0 && rankDiff == 0) return false;
    if (fileDiff == 0 || rankDiff == 0) return true;
    if (fileDiff == 1 && rankDiff == 1) {
      final isRedPalace = from.isInPalace(isRedPalace: true);
      return _isPalaceDiagonal(from, to, isRedPalace);
    }
    return false;
  }

  bool _isValidHorseMoveSimple(Position from, Position to, Board board) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;
    if (fileDiff.abs() == 2 && rankDiff.abs() == 1) {
      final blockPos =
          Position(file: from.file + (fileDiff > 0 ? 1 : -1), rank: from.rank);
      return board.getPiece(blockPos) == null;
    } else if (fileDiff.abs() == 1 && rankDiff.abs() == 2) {
      final blockPos =
          Position(file: from.file, rank: from.rank + (rankDiff > 0 ? 1 : -1));
      return board.getPiece(blockPos) == null;
    }
    return false;
  }

  bool _isValidElephantMoveSimple(Position from, Position to, Board board) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;
    if (fileDiff.abs() == 3 && rankDiff.abs() == 2) {
      final block1 =
          Position(file: from.file + (fileDiff > 0 ? 1 : -1), rank: from.rank);
      final block2 = Position(
          file: from.file + (fileDiff > 0 ? 2 : -2),
          rank: from.rank + (rankDiff > 0 ? 1 : -1));
      return board.getPiece(block1) == null && board.getPiece(block2) == null;
    } else if (fileDiff.abs() == 2 && rankDiff.abs() == 3) {
      final block1 =
          Position(file: from.file, rank: from.rank + (rankDiff > 0 ? 1 : -1));
      final block2 = Position(
          file: from.file + (fileDiff > 0 ? 1 : -1),
          rank: from.rank + (rankDiff > 0 ? 2 : -2));
      return board.getPiece(block1) == null && board.getPiece(block2) == null;
    }
    return false;
  }

  bool _isPathClearOnBoard(Position from, Position to, Board board) {
    if (!_isOrthogonalMove(from, to)) return false;
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;
    final fileStep = fileDiff == 0 ? 0 : (fileDiff > 0 ? 1 : -1);
    final rankStep = rankDiff == 0 ? 0 : (rankDiff > 0 ? 1 : -1);
    var current =
        Position(file: from.file + fileStep, rank: from.rank + rankStep);
    while (current != to) {
      if (board.getPiece(current) != null) return false;
      current = Position(
          file: current.file + fileStep, rank: current.rank + rankStep);
    }
    return true;
  }

  bool _isPalaceDiagonalPathClearOnBoard(
      Position from, Position to, bool isRedPalace, Board board) {
    if ((to.file - from.file).abs() == 1 && (to.rank - from.rank).abs() == 1) {
      return true;
    }
    final center = Position(file: 4, rank: isRedPalace ? 8 : 1);
    if (from == center || to == center) {
      return true;
    }
    return board.getPiece(center) == null;
  }

  bool _isValidCannonMoveOnBoard(Position from, Position to, Board board) {
    if (!_isOrthogonalMove(from, to)) return false;
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;
    final fileStep = fileDiff == 0 ? 0 : (fileDiff > 0 ? 1 : -1);
    final rankStep = rankDiff == 0 ? 0 : (rankDiff > 0 ? 1 : -1);
    var current =
        Position(file: from.file + fileStep, rank: from.rank + rankStep);
    int piecesJumped = 0;
    while (current != to) {
      final piece = board.getPiece(current);
      if (piece != null) {
        piecesJumped++;
        if (piece.type == PieceType.cannon) return false;
      }
      current = Position(
          file: current.file + fileStep, rank: current.rank + rankStep);
    }
    return piecesJumped == 1;
  }

  bool _isValidCannonDiagonalMoveOnBoard(
      Position from, Position to, bool isRedPalace, Board board) {
    final center = Position(file: 4, rank: isRedPalace ? 8 : 1);

    // Case 1: Corner to corner (jumping through center)
    if (from != center && to != center) {
      final fileDiff = (to.file - from.file).abs();
      final rankDiff = (to.rank - from.rank).abs();

      // Corner to corner must be 2 steps diagonally
      if (fileDiff != 2 || rankDiff != 2) {
        return false;
      }

      final centerPiece = board.getPiece(center);
      if (centerPiece != null && centerPiece.type != PieceType.cannon) {
        return true;
      }
      return false;
    }

    // Case 2: Center to corner or corner to center (ONE step diagonal)
    // For cannon, one-step diagonal is NOT allowed (no piece to jump over)
    if (from == center || to == center) {
      final cornerPos = from == center ? to : from;
      final centerPos = center;

      final fileDiff = (cornerPos.file - centerPos.file).abs();
      final rankDiff = (cornerPos.rank - centerPos.rank).abs();

      // One-step diagonal move - NOT allowed for cannon
      if (fileDiff == 1 && rankDiff == 1) {
        return false;
      }

      return false;
    }

    return false;
  }

  bool _isValidSoldierMoveSimple(Piece piece, Position from, Position to) {
    final fileDiff = to.file - from.file;
    final rankDiff = to.rank - from.rank;
    if (piece.color == PieceColor.blue) {
      if (rankDiff == 1 && fileDiff == 0) return true;
      if (rankDiff == 0 && fileDiff.abs() == 1) return true;
      if (from.isInPalace(isRedPalace: false) &&
          to.isInPalace(isRedPalace: false) &&
          rankDiff == 1 &&
          fileDiff.abs() == 1) {
        return _isPalaceDiagonal(from, to, false);
      }
    } else {
      if (rankDiff == -1 && fileDiff == 0) return true;
      if (rankDiff == 0 && fileDiff.abs() == 1) return true;
      if (from.isInPalace(isRedPalace: true) &&
          to.isInPalace(isRedPalace: true) &&
          rankDiff == -1 &&
          fileDiff.abs() == 1) {
        return _isPalaceDiagonal(from, to, true);
      }
    }
    return false;
  }

  /// Undo last move (or last 2 moves in AI mode to undo both player and AI moves)
  void undoMove() {
    if (_moveHistory.isEmpty || _undoHistory.isEmpty) return;

    // In AI mode, undo 2 moves (player + AI) to return to player's turn
    // In 2-player mode, undo 1 move
    final movesToUndo = (_gameMode == GameMode.vsAI) ? 2 : 1;

    for (int i = 0;
        i < movesToUndo && _moveHistory.isNotEmpty && _undoHistory.isNotEmpty;
        i++) {
      _moveHistory.removeLast();
      final snapshot = _undoHistory.removeLast();
      _restoreUndoSnapshot(snapshot);
    }

    // Clear selection and valid moves
    _selectedPosition = null;
    _validMoves = [];
    _hintMove = null;
    _showHint = false;
    _isAnimating = false;
    _animatingMove = null;
    _animatingPiece = null;
    _isEngineThinking = false;
    _isGameOver = false;
    _gameOverReason = null;
    _showCheckNotification = false;
    _showEscapeCheckNotification = false;

    _syncEngineState();
    _refreshEvaluation();
    notifyListeners();
  }

  /// DEBUG: Test game over dialog
  void testGameOver(String reason) {
    _applyGameOverStatus(reason);
    notifyListeners();
  }

  /// Get hint from AI (depth 12)
  Future<void> getHint() async {
    if (_isGameOver || _isEngineThinking) return;
    if (_isAnimating) return;

    // In AI mode, hints are only allowed on the human player's turn.
    if (_gameMode == GameMode.vsAI && _currentPlayer == _aiColor) {
      _logEngine('getHint: blocked on AI turn');
      return;
    }

    _logEngine('getHint: Requesting analysis with depth 12...');
    _isEngineThinking = true;
    notifyListeners();

    try {
      final preferredBestMoveUci = await _requestBestMove(
        depth: 12,
        movetime: 1500,
      ).timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          debugPrint('getHint: Timeout waiting for best move');
          return null;
        },
      );

      if (preferredBestMoveUci != null) {
        _logEngine('getHint: bestmove=$preferredBestMoveUci');
        final parsedMove = _parseUciMove(preferredBestMoveUci);
        if (parsedMove != null && !parsedMove.isPass) {
          final piece = _board.getPiece(parsedMove.from);
          if (piece != null && piece.color == _currentPlayer) {
            _setHintState(parsedMove);
          }
        } else {
          _clearHintState();
        }
      } else {
        _clearHintState();
      }
    } catch (e) {
      debugPrint('getHint: Error: $e');
    } finally {
      _isEngineThinking = false;
      notifyListeners();
    }
  }

  /// Hide the hint arrow
  void hideHint() {
    _clearHintState(refreshEvaluation: true);
    notifyListeners();
  }

  /// Set a manual hint move (for puzzles)
  void setManualHint(Position from, Position to) {
    _setHintState(Move(from: from, to: to));
    notifyListeners();
  }

  void _refreshEvaluation() {
    _evaluationType = 'cp';
    _evaluationScore = _materialScoreRelativeToCurrentPlayer();
    _showEvaluation = _showHint;
  }

  int _materialScoreRelativeToCurrentPlayer() {
    int blueCp = 0;
    int redCp = 0;
    for (int rank = 0; rank < 10; rank++) {
      for (int file = 0; file < 9; file++) {
        final piece = _board.getPiece(Position(file: file, rank: rank));
        if (piece == null) continue;
        final value = _pieceValueCp(piece.type);
        if (piece.color == PieceColor.blue) {
          blueCp += value;
        } else {
          redCp += value;
        }
      }
    }
    final blueAdvCp = blueCp - redCp;
    return _currentPlayer == PieceColor.blue ? blueAdvCp : -blueAdvCp;
  }

  int _pieceValueCp(PieceType type) {
    return PuzzleObjective.pieceValueCp(type);
  }
}
