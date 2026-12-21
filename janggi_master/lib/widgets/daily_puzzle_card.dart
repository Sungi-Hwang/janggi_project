import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/puzzle_practice.dart';
import '../screens/puzzle_game_screen.dart';
import '../services/daily_puzzle.dart';
import '../services/puzzle_progress_service.dart';
import '../services/puzzle_recall.dart';
import 'puzzle_recall_panel.dart';

class DailyPuzzleCard extends StatefulWidget {
  const DailyPuzzleCard({super.key});

  @override
  State<DailyPuzzleCard> createState() => _DailyPuzzleCardState();
}

class _DailyPuzzleCardState extends State<DailyPuzzleCard>
    with WidgetsBindingObserver {
  static const _gold = Color(0xffffd37c);
  late Future<List<Map<String, dynamic>>> _catalog;
  late Future<PuzzlePractice> _practice;
  late Future<List<PuzzleRecall>> _reviews;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _catalog = DailyPuzzle.loadCatalog();
    _practice = PuzzleProgressService.loadPractice();
    _reviews = PuzzleRecall.load();
    PuzzleRecall.changes.addListener(_refresh);
    WidgetsBinding.instance.addObserver(this);
    PuzzleProgressService.changes.addListener(_refresh);
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    _midnight?.cancel();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), _refresh);
  }

  void _refresh() {
    _scheduleRefresh();
    setState(() {
      _practice = PuzzleProgressService.loadPractice();
      _reviews = PuzzleRecall.load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    PuzzleProgressService.changes.removeListener(_refresh);
    PuzzleRecall.changes.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _copy(DailyPuzzle puzzle) async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: puzzle.invitation));
      message = '문제 번호를 복사했어요. 친구에게 붙여넣어 보세요.';
    } catch (_) {
      message = '복사할 수 없어요. 묘수풀이의 3수 외통 #${puzzle.number}을 알려 주세요.';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 320,
      child: Material(
        color: const Color(0xf51e1712),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xffbf9755)),
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _catalog,
          builder: (context, snapshot) {
            if (snapshot.hasError || snapshot.data?.isEmpty == true) {
              return TextButton(
                onPressed: () => setState(() {
                  _catalog = DailyPuzzle.loadCatalog();
                }),
                child: const Text('오늘의 3수 다시 불러오기',
                    style: TextStyle(color: _gold)),
              );
            }
            if (!snapshot.hasData) {
              return const SizedBox(height: 116);
            }
            final puzzle = DailyPuzzle.forDay(snapshot.data!, DateTime.now());
            return FutureBuilder<PuzzlePractice>(
              future: _practice,
              builder: (context, progress) => _body(puzzle, progress.data),
            );
          },
        ),
      ),
    );
  }

  Widget _body(DailyPuzzle puzzle, PuzzlePractice? practice) {
    final today = practiceDay(puzzle.date);
    final last = practice?.snapshot.entryFor(puzzle.id).lastSolvedAt;
    final solved = last != null && practiceDay(last) == today;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PuzzleGameScreen(game: puzzle.game),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '오늘의 3수  #${puzzle.number}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                          color: _gold,
                        ),
                      ),
                      Text(
                        solved ? '오늘 성공 · 다시 풀기  ›' : '외통 도전하기  ›',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '오늘의 3수 공유 문구 복사',
              icon: const Icon(Icons.share_outlined, color: _gold),
              onPressed: () => _copy(puzzle),
            ),
            const SizedBox(width: 4),
          ],
        ),
        if (practice != null) ...[
          const Divider(color: Colors.white24, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '연속 풀이 ${practice.streak(today)}일  ·  누적 ${practice.snapshot.solvedPuzzleCount}문제',
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                const SizedBox(height: 6),
                Semantics(
                  label: '최근 7일 중 풀이 성공일, 오늘이 마지막 칸',
                  child: Row(
                    children: [
                      for (final done in practice.weekEnding(today))
                        Expanded(
                          child: Container(
                            height: 5,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              color: done ? _gold : Colors.white24,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '최근 7일 중 ${practice.activeDays(today)}일 성공  ·  이전 7일 중 ${practice.activeDays(today - 7)}일',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
          ),
        ],
        FutureBuilder<List<PuzzleRecall>>(
          future: _reviews,
          builder: (context, state) => PuzzleRecallPanel(
            today: today,
            items: state.data ?? const [],
          ),
        ),
      ],
    );
  }
}
