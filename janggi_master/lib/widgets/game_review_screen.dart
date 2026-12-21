import 'package:flutter/material.dart';
import '../services/game_review.dart';
import 'janggi_board_widget.dart';

class GameReviewScreen extends StatefulWidget {
  const GameReviewScreen(
      {super.key,
      required this.review,
      required this.flip,
      required this.boardSkin,
      required this.pieceSkin});

  final GameReview review;
  final bool flip;
  final String boardSkin;
  final String pieceSkin;

  @override
  State<GameReviewScreen> createState() => _GameReviewScreenState();
}

class _GameReviewScreenState extends State<GameReviewScreen> {
  GameReview get review => widget.review;
  late int played = review.losses.firstOrNull?.before ?? 0;
  void jump(int index) => setState(() => played = index);

  @override
  Widget build(BuildContext context) {
    final board = review.positionAt(played);
    final count = review.moves.length;
    final next = played < count ? review.moves[played] : null;
    final selected =
        review.losses.where((loss) => loss.before == played).firstOrNull;
    return Scaffold(
      backgroundColor: const Color(0xfffaf5ee),
      appBar: AppBar(title: const Text('기보 복기')),
      body: SafeArea(
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (review.losses.isNotEmpty) ...[
                      Text('기물 손실이 컸던 수',
                          style: Theme.of(context).textTheme.titleMedium),
                      Wrap(spacing: 8, children: [
                        for (final loss in review.losses)
                          ChoiceChip(
                              showCheckmark: false,
                              label: Text(
                                  '${loss.before + 1}수 · ${loss.side} −${loss.net}점'),
                              selected: loss == selected,
                              onSelected: (_) => jump(loss.before)),
                      ]),
                    ] else
                      const Text('점검할 큰 기물 손실이 없어 첫 수부터 보여 드려요.'),
                    if (selected != null)
                      Text(
                          '이 수를 두자 상대가 ${selected.side}의 ${selected.label} 기물을 잡았어요. '
                          '잃은 점수 ${selected.lost}점, 앞뒤로 얻은 점수 ${selected.recovered}점.'),
                    const SizedBox(height: 10),
                    Text(
                        next == null
                            ? '마지막 수를 둔 뒤'
                            : '${review.describe(played, board)} · 두기 전',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    AspectRatio(
                        aspectRatio: 9 / 10,
                        child: JanggiBoardWidget(
                            board: board,
                            flipBoard: widget.flip,
                            hintMove: next?.isPass == true ? null : next,
                            boardSkin: widget.boardSkin,
                            pieceSkin: widget.pieceSkin)),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                              tooltip: '처음',
                              onPressed: played > 0 ? () => jump(0) : null,
                              icon: const Icon(Icons.first_page)),
                          IconButton(
                              tooltip: '이전 수',
                              onPressed:
                                  played > 0 ? () => jump(played - 1) : null,
                              icon: const Icon(Icons.chevron_left)),
                          Flexible(child: Text('$played / $count')),
                          IconButton(
                              tooltip: '다음 수',
                              onPressed:
                                  next != null ? () => jump(played + 1) : null,
                              icon: const Icon(Icons.chevron_right)),
                          IconButton(
                              tooltip: '마지막',
                              onPressed:
                                  next != null ? () => jump(count) : null,
                              icon: const Icon(Icons.last_page)),
                        ]),
                    const Text(
                        '화살표는 실제 둔 수예요. 상대에게 잡힌 기물에서 그 직전과 직후에 잡은 기물의 점수를 빼고, 3점 이상 잃은 장면을 최대 세 곳까지 골라요. 의도한 희생수도 포함될 수 있어요.',
                        style: TextStyle(fontSize: 14, height: 1.5)),
                  ],
                ))),
      ),
    );
  }
}
