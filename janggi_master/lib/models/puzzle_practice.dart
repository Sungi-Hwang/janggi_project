import 'puzzle_progress.dart';

/// Calendar ordinals use local dates, including across daylight saving changes.
int practiceDay(DateTime instant) {
  final local = instant.toLocal();
  return DateTime.utc(local.year, local.month, local.day)
      .difference(DateTime.utc(1970))
      .inDays;
}

class PuzzlePractice {
  PuzzlePractice({
    required this.snapshot,
    required Set<int> storedDays,
  }) : solvedDays = Set.unmodifiable(<int>{
          ...storedDays,
          // Earlier versions kept only the first and last solve of each puzzle.
          // Do not infer visits in between or dates for undated legacy records.
          for (final entry in snapshot.entries.values)
            if (entry.isSolved) ...[
              if (entry.firstSolvedAt != null)
                practiceDay(entry.firstSolvedAt!),
              if (entry.lastSolvedAt != null) practiceDay(entry.lastSolvedAt!),
            ],
        });

  final PuzzleProgressSnapshot snapshot;
  final Set<int> solvedDays;

  int streak(int today) {
    // Yesterday's streak remains alive until the end of today.
    final last = solvedDays.contains(today) ? today : today - 1;
    var count = 0;
    while (solvedDays.contains(last - count)) {
      count++;
    }
    return count;
  }

  List<bool> weekEnding(int day) => List.generate(
        7,
        (index) => solvedDays.contains(day - 6 + index),
        growable: false,
      );

  int activeDays(int day) => weekEnding(day).where((done) => done).length;
}
