import 'package:flutter/material.dart';

import '../game/game_state.dart';
import '../models/board.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../models/rule_mode.dart';
import '../theme/janggi_skin.dart';
import '../widgets/janggi_board_widget.dart';
import 'game_screen.dart' show GameMode;

// The same one-based coordinates are used in the instructions and on the board.
Position _square(String name) => Position(
      file: name.codeUnitAt(0) - 65,
      rank: int.parse(name.substring(1)) - 1,
    );

class _Lesson {
  const _Lesson(
      this.type, this.title, this.from, this.to, this.task, this.rule);

  final PieceType type;
  final String title;
  final String from;
  final String to;
  final String task;
  final String rule;

  Board position() {
    final board = Board();
    void put(String square, PieceType piece,
        [PieceColor side = PieceColor.blue]) {
      board.setPiece(_square(square), Piece(type: piece, color: side));
    }

    put('E2', PieceType.general);
    put('F9', PieceType.general, PieceColor.red);
    put(from, type);
    if (type == PieceType.guard) {
      put('E6', PieceType.chariot, PieceColor.red);
    } else if (type != PieceType.general) {
      put(to, PieceType.soldier, PieceColor.red);
    }
    if (type == PieceType.cannon) put('B5', PieceType.soldier);
    return board;
  }
}

const _lessons = [
  _Lesson(PieceType.soldier, '졸 · 옆으로 한 칸', 'C4', 'D4',
      '오른쪽에 있는 빨간 병(兵)을 잡아 보세요.', '졸은 앞으로 또는 옆으로 한 칸 가요. 뒤로는 갈 수 없어요.'),
  _Lesson(PieceType.chariot, '차 · 곧게 달리기', 'B4', 'B7', '같은 줄의 빨간 병(兵)을 잡아 보세요.',
      '차는 가로나 세로로 멀리 가지만 다른 말을 뛰어넘을 수 없어요.'),
  _Lesson(
      PieceType.horse,
      '마 · 한 번 꺾기',
      'C4',
      'D6',
      '위로 한 칸, 오른쪽 위 대각선으로 한 칸 가서 병(兵)을 잡으세요.',
      '마는 처음 한 칸을 가로막는 말이 있으면 그쪽으로 갈 수 없어요.'),
  _Lesson(
      PieceType.elephant,
      '상 · 대각선으로 두 칸',
      'C4',
      'E7',
      '위로 한 칸, 오른쪽 위 대각선으로 두 칸 가서 병(兵)을 잡으세요.',
      '상은 도착하기 전에 지나가는 두 자리 모두 비어 있어야 해요.'),
  _Lesson(
      PieceType.cannon,
      '포 · 한 말 넘기',
      'B3',
      'B7',
      '파란 졸(卒)을 뛰어넘어 빨간 병(兵)을 잡으세요.',
      '포는 말 하나를 꼭 넘어야 해요. 다른 포를 넘거나 잡을 수는 없어요.'),
  _Lesson(PieceType.general, '궁 · 궁성의 대각선', 'E2', 'D3',
      '궁성 안의 선을 따라 왼쪽 위 모서리로 가 보세요.', '궁과 사는 자기 궁성 안에서 선을 따라 한 칸씩 움직여요.'),
  _Lesson(
      PieceType.guard,
      '사 · 장군 막기',
      'D3',
      'E3',
      '장군! 빨간 차(車)가 내 궁을 노려요. 사로 그 사이를 막으세요.',
      '사가 차와 궁 사이에 섰어요. 장군을 받으면 먼저 궁을 안전하게 지켜야 해요.'),
];

/// Seven independent, untimed exercises. They never change game or puzzle records.
class BeginnerScreen extends StatefulWidget {
  const BeginnerScreen({
    super.key,
    required this.ruleMode,
    this.boardSkin = JanggiSkin.boardKoreanWood,
    this.pieceSkin = JanggiSkin.pieceTraditional,
  });

  final RuleMode ruleMode;
  final String boardSkin;
  final String pieceSkin;

  @override
  State<BeginnerScreen> createState() => _BeginnerScreenState();
}

class _BeginnerScreenState extends State<BeginnerScreen> {
  late final GameState _game;
  int _index = 0;
  _Lesson get _lesson => _lessons[_index];
  bool get _last => _index == _lessons.length - 1;
  bool _hint = false;
  Board? _after;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _game = GameState(gameMode: GameMode.twoPlayer, ruleMode: widget.ruleMode);
    _load(0);
  }

  @override
  void dispose() {
    _game.dispose();
    super.dispose();
  }

  void _load(int index) {
    _index = index;
    _after = null;
    _feedback = null;
    _hint = false;
    _game.setPuzzlePosition(_lesson.position(), PieceColor.blue);
  }

  void _tap(Position square) {
    if (_after != null) return;
    final from = _square(_lesson.from);
    setState(() {
      if (square == from) {
        _game.onSquareTapped(square);
        _feedback = null;
      } else if (_game.selectedPosition == null) {
        _feedback = '먼저 ${_lesson.from}의 파란 말을 눌러 주세요.';
      } else if (!_game.validMoves.contains(square)) {
        _feedback = _last ? '아직 장군이에요. 차와 궁 사이로 사를 옮겨 보세요.' : _lesson.rule;
      } else if (square != _square(_lesson.to)) {
        _feedback = '갈 수 있는 칸이에요. 이번 목표는 ${_lesson.to}예요.';
      } else {
        // Preview only a move the active rules have accepted. No sounds, AI
        // replies, endgame dialogs or asynchronous turns in a single exercise.
        _after = _game.board.copy()..movePiece(from, square);
        _feedback = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final done = _after != null;
    final selected = _game.selectedPosition;
    final glyph = _game.board.getPiece(_square(_lesson.from))!.character;
    final direction = selected == null
        ? '${_lesson.from}에서 파란 말($glyph)을 누르세요.'
        : _lesson.task;
    return Scaffold(
      backgroundColor: const Color(0xfffff8ec),
      appBar: AppBar(
        title: const Text('장기 입문'),
        backgroundColor: const Color(0xff39261d),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: '처음부터',
            icon: const Icon(Icons.replay),
            onPressed: () => setState(() => _load(0)),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(
                        value: (_index + (done ? 1 : 0)) / _lessons.length),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                '${_index + 1} / ${_lessons.length}    ${_lesson.title}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 20)),
                            const SizedBox(height: 6),
                            Text(done ? _lesson.rule : direction,
                                style: const TextStyle(
                                    fontSize: 16, height: 1.45)),
                          ]),
                    ),
                    LayoutBuilder(builder: (context, constraints) {
                      final spacing = (constraints.maxWidth - 70) / 8;
                      return SizedBox(
                        height: spacing * 9 + 72,
                        child: Stack(fit: StackFit.expand, children: [
                          JanggiBoardWidget(
                            board: _after ?? _game.board,
                            boardSkin: widget.boardSkin,
                            pieceSkin: widget.pieceSkin,
                            selectedPosition: done ? null : selected,
                            validMoves: done ? const [] : _game.validMoves,
                            onSquareTapped: _tap,
                          ),
                          if (_hint && !done)
                            IgnorePointer(
                                child: CustomPaint(
                                    painter: HintArrowPainter(
                              from: _square(_lesson.from),
                              to: _square(_lesson.to),
                              margin: 35,
                              gridSpacing: spacing,
                              flipBoard: false,
                            ))),
                        ]),
                      );
                    }),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                      child: Column(children: [
                        Semantics(
                            liveRegion: true,
                            child: Text(
                              done
                                  ? (_last
                                      ? '일곱 가지 실습을 모두 마쳤어요!'
                                      : '성공! ${_lesson.from} → ${_lesson.to}')
                                  : _feedback ??
                                      (_hint
                                          ? '${_lesson.from} → ${_lesson.to}'
                                          : selected == null
                                              ? '파란 초(楚)가 내 편이에요.'
                                              : '표시된 칸으로 이동할 수 있어요.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: done
                                      ? const Color(0xff11664e)
                                      : const Color(0xff714324)),
                            )),
                        const SizedBox(height: 10),
                        Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 12,
                            children: [
                              if (_index > 0)
                                TextButton(
                                    onPressed: () =>
                                        setState(() => _load(_index - 1)),
                                    child: const Text('이전 단계')),
                              if (!done)
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.lightbulb_outline),
                                  onPressed: () => setState(() {
                                    _hint = !_hint;
                                    _feedback = null;
                                  }),
                                  label: Text(_hint ? '힌트 숨기기' : '힌트 보기'),
                                )
                              else
                                FilledButton(
                                  onPressed: _last
                                      ? () => Navigator.maybePop(context)
                                      : () => setState(() => _load(_index + 1)),
                                  child: Text(_last ? '홈으로' : '다음 단계'),
                                )
                            ]),
                      ]),
                    ),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}
