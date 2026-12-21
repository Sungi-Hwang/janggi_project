import 'package:flutter/material.dart';

import '../screens/puzzle_game_screen.dart';
import '../services/puzzle_recall.dart';

/// Within the home card. The parent owns day changes and app-resume events.
class PuzzleRecallPanel extends StatelessWidget {
  const PuzzleRecallPanel(
      {super.key, required this.today, required this.items});

  final int today;
  final List<PuzzleRecall> items;

  Future<void> _open(BuildContext context) async {
    final selected = await showModalBottomSheet<PuzzleRecall>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xfffff9ef),
      showDragHandle: true,
      builder: (_) => _PracticeSheet(items: items, today: today),
    );
    if (selected == null || !context.mounted) return;
    await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => PuzzleGameScreen.review(selected),
        ));
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    const gold = Color(0xffffd37c);
    final due = items.where((e) => e.due <= today).length;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const Divider(color: Colors.white24, height: 1),
      ListTile(
        leading: const Icon(Icons.history_edu, color: gold),
        trailing: const Icon(Icons.chevron_right, color: gold),
        title: Text(due > 0 ? '오늘의 복습 $due개' : '내 복습 노트',
            style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
        subtitle: Text(
            due > 0 ? '막혔던 자리에서 다시 두기' : '다음 복습 · ${items.first.when(today)}',
            style: const TextStyle(color: Colors.white)),
        onTap: () => _open(context),
      ),
    ]);
  }
}

class _PracticeSheet extends StatefulWidget {
  const _PracticeSheet({required this.items, required this.today});

  final List<PuzzleRecall> items;
  final int today;

  @override
  State<_PracticeSheet> createState() => _PracticeSheetState();
}

class _PracticeSheetState extends State<_PracticeSheet> {
  int filter = 0;

  @override
  Widget build(BuildContext context) {
    final options = <String, List<PuzzleRecall>>{
      '전체': widget.items,
      '오답': widget.items.where((e) => e.misses > 0).toList(),
      '힌트': widget.items.where((e) => e.hinted).toList(),
      for (var turn = 1; turn <= 3; turn++)
        if (widget.items.any((e) => e.turn == turn))
          '$turn번째 수': widget.items.where((e) => e.turn == turn).toList(),
    }..removeWhere((_, value) => value.isEmpty);
    final visible = options.values.elementAt(filter);

    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .84,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('내 복습 노트', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            const Text('기본 묘수풀이에서 틀렸거나 힌트를 본 자리를 이 기기에 저장해요. '
                '다음 날부터 힌트 없이 풀 때마다 복습 간격이 3일, 7일, 21일로 늘어나요.'),
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (int i = 0; i < options.length; i++)
                ChoiceChip(
                  label: Text(
                      '${options.keys.elementAt(i)} ${options.values.elementAt(i).length}'),
                  selected: filter == i,
                  onSelected: (_) => setState(() => filter = i),
                ),
            ]),
            const SizedBox(height: 12),
            const Text('오늘 다시 풀 문제 중 자주 틀린 수부터 추천해요. 미리 맞혀도 복습일은 그대로예요.'),
            const Divider(),
            for (final entry in visible)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${entry.game['title']} · ${entry.turn}번째 수'),
                subtitle: Text([
                  if (entry.prefix.isNotEmpty)
                    '직전 응수 ${entry.prefix.last.toUpperCase()}',
                  entry.reason,
                  entry.when(widget.today),
                ].join(' · ')),
                trailing: const Icon(Icons.play_circle_outline),
                onTap: () => Navigator.pop(context, entry),
              ),
          ],
        ),
      ),
    );
  }
}
