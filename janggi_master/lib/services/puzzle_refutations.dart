import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/move.dart';

/// Only contains moves with a verified defense to the three-move mate.
/// Missing entries are never evidence of failure.
class PuzzleRefutations {
  static Map<String, dynamic>? _table;

  static Future<Map<String, dynamic>> _load() async {
    try {
      return jsonDecode(
              await rootBundle.loadString('assets/puzzles/refutations.json'))
          as Map<String, dynamic>;
    } catch (error) {
      debugPrint('Puzzle defenses unavailable: $error');
      return {};
    }
  }

  static Future<({String uci, bool bikjang, bool counterCheck})?> lookup(
    Map<String, dynamic> game,
    List<Move> history,
  ) async {
    final table = _table ??= await _load();
    final row = table[game['id']];
    if (row == null ||
        history.isEmpty ||
        history.length.isEven ||
        game['mateIn'] != 3 ||
        game['fen'] != row['fen'] ||
        game['toMove'] != row['toMove'] ||
        !listEquals(game['solution'] as List?, row['solution'] as List)) {
      return null;
    }
    final prefix =
        history.take(history.length - 1).map((m) => m.toUCI()).join(' ');
    final played = history.last.toUCI();
    final reply = row['replies'][prefix]?[played] as String?;
    if (reply == null) return null;
    return (
      uci: reply,
      bikjang: row['bikjang'][prefix]?.contains(played) == true,
      counterCheck: row['counterCheck'][prefix]?.contains(played) == true,
    );
  }
}
