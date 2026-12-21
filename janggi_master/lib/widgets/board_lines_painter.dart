import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The board is rotationally symmetric. Flipping changes labels and pieces
/// only. Each preview cell is centred on the same intersection as its token.
class BoardLinesPainter extends CustomPainter {
  const BoardLinesPainter({
    required this.gridSpacing,
    required this.flipBoard,
    required this.lineColor,
    this.lineWidth = 1.5,
  }) : _preview = false;

  const BoardLinesPainter.preview({
    required this.flipBoard,
    required this.lineColor,
  })  : gridSpacing = 0,
        lineWidth = 0.8,
        _preview = true;

  final double gridSpacing;
  final bool flipBoard;
  final Color lineColor;
  final double lineWidth;
  final bool _preview;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = _preview ? size.width / 9 : gridSpacing;
    final dy = _preview ? size.height / 10 : gridSpacing;
    final unit = math.min(dx, dy);
    if (unit <= 0) return;

    canvas.save();
    if (_preview) canvas.translate(dx / 2, dy / 2);
    final ink = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth;
    final field = Rect.fromLTWH(0, 0, 8 * dx, 9 * dy);
    final grid = Path();
    for (int i = 1; i < 8; i++) {
      grid
        ..moveTo(i * dx, 0)
        ..lineTo(i * dx, field.bottom);
    }
    for (int j = 1; j < 9; j++) {
      grid
        ..moveTo(0, j * dy)
        ..lineTo(field.right, j * dy);
    }
    canvas.drawPath(grid, ink);

    final diagonals = Path();
    final corners = Path();
    final showCorners = unit >= math.max(16, lineWidth * 14);
    for (final rank in [0, 7]) {
      diagonals
        ..moveTo(3 * dx, rank * dy)
        ..lineTo(5 * dx, (rank + 2) * dy)
        ..moveTo(5 * dx, rank * dy)
        ..lineTo(3 * dx, (rank + 2) * dy);
      if (!showCorners) continue;
      // Inset each clipped corner by a tenth of a cell. Keep the diagonal
      // continuous under the accent, just as on a printed wooden board.
      for (final sx in [-1, 1]) {
        for (final sy in [-1, 1]) {
          final x = (4 - sx) * dx;
          final y = (rank + 1 - sy) * dy;
          corners
            ..moveTo(x + sx * dx * .32, y + sy * dy * .10)
            ..lineTo(x + sx * dx * .24, y + sy * dy * .10)
            ..lineTo(x + sx * dx * .10, y + sy * dy * .24)
            ..lineTo(x + sx * dx * .10, y + sy * dy * .32);
        }
      }
    }
    canvas.drawPath(diagonals, ink..strokeWidth = lineWidth * 1.18);
    if (showCorners) {
      canvas.drawPath(corners, ink..strokeWidth = lineWidth * .92);
    }

    // On tiny thumbnails the two frame strokes would merge into a dark band.
    canvas.drawRect(field, ink..strokeWidth = lineWidth * 1.35);
    if (unit >= 18) {
      canvas.drawRect(
          field.inflate(unit * 0.092), ink..strokeWidth = lineWidth * 0.64);
    }

    // Separate the corner marks from both crossing lines, even at icon size.
    final gap = math.min(unit * .145, math.max(unit * .082, lineWidth * 1.55));
    final arm = unit * .148;
    final marks = Path();
    void mark(int file, int rank) {
      for (final sx in [-1, 1]) {
        if (file + sx < 0 || file + sx > 8) continue;
        for (final sy in [-1, 1]) {
          final x = file * dx + sx * gap;
          final y = rank * dy + sy * gap;
          marks
            ..moveTo(x + sx * arm, y)
            ..lineTo(x, y)
            ..lineTo(x, y + sy * arm);
        }
      }
    }

    for (final rank in [2, 7]) {
      mark(1, rank);
      mark(7, rank);
    }
    for (final rank in [3, 6]) {
      for (int file = 0; file <= 8; file += 2) {
        mark(file, rank);
      }
    }
    canvas.drawPath(
        marks,
        ink
          ..strokeWidth = lineWidth * 0.94
          ..strokeCap = StrokeCap.square);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BoardLinesPainter oldDelegate) =>
      _preview != oldDelegate._preview ||
      gridSpacing != oldDelegate.gridSpacing ||
      flipBoard != oldDelegate.flipBoard ||
      lineColor != oldDelegate.lineColor ||
      lineWidth != oldDelegate.lineWidth;
}
