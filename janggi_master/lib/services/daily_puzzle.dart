import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/puzzle_practice.dart';

/// One built-in challenge for the same calendar day and catalog version.
/// Leaves the separate randomized puzzle feed and its limits untouched.
class DailyPuzzle {
  const DailyPuzzle._(this.date, this.number, this._puzzle);

  final DateTime date;
  final int number;
  final Map<String, dynamic> _puzzle;

  String get id => _puzzle['id'] as String;

  static Future<List<Map<String, dynamic>>> loadCatalog() async {
    final text = await rootBundle.loadString('assets/puzzles/puzzles.json');
    final catalog = jsonDecode(text) as Map<String, dynamic>;
    return (catalog['puzzles'] as List)
        .whereType<Map<String, dynamic>>()
        .where((p) => p['mateIn'] == 3)
        .toList(growable: false);
  }

  static DailyPuzzle forDay(
    List<Map<String, dynamic>> catalog,
    DateTime date,
  ) {
    if (catalog.isEmpty) throw const FormatException('3수 목록이 비었습니다.');
    final index = practiceDay(date) % catalog.length;
    return DailyPuzzle._(date.toLocal(), index + 1, catalog[index]);
  }

  Map<String, dynamic> get game => {
        ..._puzzle,
        'solution': List<String>.from(_puzzle['solution'] as List),
        'moves': <String>[],
        'startMove': 0,
        'totalMoves': 3,
      };

  // Only public catalog coordinates. No encoded solution or personal progress.
  String get invitation =>
      '장기 한수 · ${date.year}년 ${date.month}월 ${date.day}일 오늘의 3수\n'
      '세 수 안에 외통을 만들 수 있을까요?\n'
      '묘수풀이 → 3수 → 3수 외통 #$number\n'
      'https://janggi-hansu.hwangsun.chatgpt.site/?p=$id&src=share';
}
