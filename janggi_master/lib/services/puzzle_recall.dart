import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/puzzle_practice.dart';
import 'puzzle_alternatives.dart';

/// A review is a position in the bundled catalog, not a second puzzle solve.
/// Distinct continuations of a puzzle can each have their own schedule.
class PuzzleRecall {
  const PuzzleRecall._({
    required this.game,
    required this.prefix,
    required this.misses,
    required this.hinted,
    required this.due,
    required this.level,
  });

  final Map<String, dynamic> game;
  final List<String> prefix;
  final int misses;
  final bool hinted;
  final int due;
  final int level;

  static const _gaps = [1, 3, 7, 21];
  int get turn => prefix.length ~/ 2 + 1;
  String get key => _key(game, prefix);
  String get reason => [
        if (misses > 0) '오답 $misses회',
        if (hinted) '힌트 사용',
      ].join(' · ');

  String when(int today) {
    if (due <= today) return '오늘 복습';
    return due == today + 1 ? '내일' : '${due - today}일 뒤';
  }

  static String _key(Map game, List<String> prefix) =>
      '${game['id']}:${prefix.join(' ')}';

  // Bind a saved position to the exact public catalog version. No imported
  // board, private game record, generated feed or answer is copied into prefs.
  String get _position => '${game['fen']}|${game['toMove']}';

  static bool _validPrefix(Map<String, dynamic> game, List<String> prefix) {
    final main = List<String>.from(game['solution'] as List);
    if (prefix.length.isOdd || prefix.length >= main.length) return false;
    if (prefix.isEmpty) return true;
    final line = alternativeMateLine(
          fen: game['fen'],
          primary: main,
          opening: prefix.first,
        ) ??
        main;
    return listEquals(prefix, line.take(prefix.length).toList());
  }

  static const _prefsKey = 'built_in_puzzle_recall_v1';
  static final _changes = ValueNotifier(0);
  static Listenable get changes => _changes;

  static Future<Map<String, Map<String, dynamic>>> _catalog() =>
      rootBundle.loadStructuredData('assets/puzzles/puzzles.json', (raw) async {
        final rows = jsonDecode(raw)['puzzles'] as List;
        return {
          for (final row in rows.whereType<Map<String, dynamic>>())
            if (row['id'] is String && row['solution'] is List)
              row['id'] as String: row,
        };
      });

  static Map<String, PuzzleRecall> _read(
    SharedPreferences prefs,
    Map<String, Map<String, dynamic>> catalog,
  ) {
    final items = <String, PuzzleRecall>{};
    final raw = prefs.get(_prefsKey);
    if (raw is! String) return items;
    dynamic saved;
    try {
      saved = jsonDecode(raw);
    } on FormatException {
      return items;
    }
    if (saved is! List) return items;
    for (final data in saved.whereType<Map>()) {
      final game = catalog[data['id']];
      final prefix = data['prefix'];
      if (game == null ||
          prefix is! List ||
          prefix.any((v) => v is! String) ||
          data['due'] is! int ||
          data['misses'] is! int ||
          data['misses'] < 0 ||
          data['hinted'] is! bool ||
          data['level'] is! int ||
          data['level'] < 0 ||
          data['level'] >= _gaps.length) {
        continue;
      }
      final entry = PuzzleRecall._(
        game: game,
        prefix: List<String>.unmodifiable(prefix),
        misses: data['misses'],
        hinted: data['hinted'],
        due: data['due'],
        level: data['level'],
      );
      if (entry._position == data['position'] &&
          _validPrefix(game, entry.prefix)) {
        items[entry.key] = entry;
      }
    }
    return items;
  }

  static Future<List<PuzzleRecall>> load({DateTime? at}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey(_prefsKey)) return [];
    final items = _read(prefs, await _catalog()).values.toList();
    final today = practiceDay(at ?? DateTime.now());
    items.sort((a, b) {
      if ((a.due <= today) != (b.due <= today)) return a.due <= today ? -1 : 1;
      if (a.due > today && a.due != b.due) return a.due.compareTo(b.due);
      if (a.misses != b.misses) return b.misses.compareTo(a.misses);
      if (a.due != b.due) return a.due.compareTo(b.due);
      return a.key.compareTo(b.key);
    });
    return items;
  }

  static Future<bool> _save(
      SharedPreferences prefs, Map<String, PuzzleRecall> items) async {
    final ok = await prefs.setString(
      _prefsKey,
      jsonEncode([
        for (final item in items.values)
          {
            'id': item.game['id'],
            'position': item._position,
            'prefix': item.prefix,
            'due': item.due,
            'level': item.level,
            'hinted': item.hinted,
            'misses': item.misses,
          },
      ]),
    );
    if (ok) _changes.value++;
    return ok;
  }

  /// Record help when it is requested, including abandoning the puzzle after
  /// seeing a hint. Never derive the position from an unverified reply.
  static Future<bool> remember(
    Map<String, dynamic> game,
    List<String> prefix, {
    required bool hint,
    DateTime? at,
  }) async {
    if (game['feedType'] == 'generated' ||
        game['id'] is! String ||
        !RegExp(r'^m[1-3]_\d+$').hasMatch(game['id'])) {
      return false;
    }
    final day = practiceDay(at ?? DateTime.now());
    final catalog = await _catalog();
    final original = catalog[game['id']];
    if (original == null ||
        original['fen'] != game['fen'] ||
        original['toMove'] != game['toMove'] ||
        original['mateIn'] != game['mateIn'] ||
        !listEquals(original['solution'] as List?, game['solution'] as List?) ||
        !_validPrefix(original, prefix)) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    // No await between reading and setting the in-memory preferences cache.
    final items = _read(prefs, catalog);
    final key = _key(original, prefix);
    final old = items[key];
    items[key] = PuzzleRecall._(
      game: original,
      prefix: prefix,
      misses: (old?.misses ?? 0) + (hint ? 0 : 1),
      hinted: hint || old?.hinted == true,
      level: 0,
      due: day + _gaps.first,
    );
    return _save(prefs, items);
  }

  /// Only a clean attempt on a scheduled day advances the interval. Early
  /// practice, retries and stale dialogs cannot skip a review.
  Future<bool> advance({DateTime? at}) async {
    final day = practiceDay(at ?? DateTime.now());
    if (due > day) return false;
    final prefs = await SharedPreferences.getInstance();
    final items = _read(prefs, await _catalog());
    final current = items[key];
    if (current == null || current.due != due || current.level != level) {
      return false;
    }
    if (level + 1 == _gaps.length) {
      items.remove(key);
    } else {
      items[key] = PuzzleRecall._(
        game: game,
        prefix: prefix,
        misses: misses,
        hinted: hinted,
        level: level + 1,
        due: day + _gaps[level + 1],
      );
    }
    return _save(prefs, items);
  }
}
