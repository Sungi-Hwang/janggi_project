import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/board.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../theme/janggi_skin.dart';
import '../widgets/traditional_piece_widget.dart';

/// The draft uses the screenshot's orientation, as does the position editor.
class CapturedBoard {
  final Board board = Board();
  final Set<Position> uncertain = {};
  int recognized = 0;
}

class BoardCapture {
  static const _picker = MethodChannel('janggi_hansu/board_capture');
  static const _step = 96;
  static const _side = 24;

  static Future<ui.Image?> pick() async {
    final bytes = await _picker.invokeMethod<Uint8List>('pick');
    if (bytes == null) return null;
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<Uint8List> _pixels(
      ui.PictureRecorder recorder, int cols, int rows) async {
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(cols * _step, rows * _step);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  // Paint the same Hanja, font and proportions as JanggiBoardWidget. The
  // traditional and legacy-gold skins have identical glyph geometry.
  static Future<List<_Glyph>> _templates() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(2);
    const skins = [JanggiSkin.pieceTraditional, JanggiSkin.pieceReadableDisc];
    final pieces = [
      for (final skin in skins)
        for (final color in PieceColor.values)
          for (final type in PieceType.values)
            (skin, Piece(type: type, color: color)),
    ];
    for (var i = 0; i < pieces.length; i++) {
      final (skin, piece) = pieces[i];
      final size = 48 * .9 * (skin == JanggiSkin.pieceReadableDisc ? .93 : .85);
      canvas.save();
      canvas.translate((i % 7) * 48.0, (i ~/ 7) * 48.0);
      TraditionalPiecePainter(piece: piece, size: size, skin: skin)
          .paint(canvas, const ui.Size.square(48));
      canvas.restore();
    }
    final pixels = await _pixels(recorder, 7, 4);
    return [
      for (var i = 0; i < pieces.length; i++)
        _Glyph(pieces[i].$2, _sample(pixels, 7, i % 7, i ~/ 7).$2),
    ];
  }

  // Extract only red / blue glyph ink. Ignore warm wood, shadows, dark
  // grid lines and the perimeter of each piece. Bin around the ink centroid
  // to tolerate small errors in alignment at the two user-selected corners.
  static (PieceColor?, List<double>, int) _sample(
      Uint8List pixels, int columns, int col, int row) {
    final red = <(int, int)>[];
    final blue = <(int, int)>[];
    for (var y = -22; y <= 22; y++) {
      for (var x = -22; x <= 22; x++) {
        if (x * x + y * y > 22 * 22) continue;
        final i = (((row * _step + _step ~/ 2 + y) * columns + col) * _step +
                _step ~/ 2 +
                x) *
            4;
        final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
        if (b - r > 20 && b - g > 12 && g < 164) blue.add((x, y));
        if (r - g > 59 && b + 20 >= g && g < 147) red.add((x, y));
      }
    }
    final ink = red.length > blue.length ? red : blue;
    final color = identical(ink, red) ? PieceColor.red : PieceColor.blue;
    final bins = List<double>.filled(_side * _side, 0);
    if (ink.length < 14) return (null, bins, ink.length);
    final dx = ink.fold<int>(0, (n, p) => n + p.$1) / ink.length;
    final dy = ink.fold<int>(0, (n, p) => n + p.$2) / ink.length;
    for (final p in ink) {
      final sx = (p.$1 - dx) / 2 + 11.5;
      final sy = (p.$2 - dy) / 2 + 11.5;
      final x = sx.floor(), y = sy.floor();
      if (x < 0 || y < 0 || x >= _side - 1 || y >= _side - 1) continue;
      final wx = sx - x, wy = sy - y;
      final i = y * _side + x;
      bins[i] += (1 - wx) * (1 - wy);
      bins[i + 1] += wx * (1 - wy);
      bins[i + _side] += (1 - wx) * wy;
      bins[i + _side + 1] += wx * wy;
    }
    final norm = math.sqrt(bins.fold<double>(0, (n, v) => n + v * v));
    if (norm == 0) return (null, bins, ink.length);
    return (color, bins.map((v) => v / norm).toList(), ink.length);
  }

  /// [grid] joins the two outermost intersections, not the image edges.
  static Future<CapturedBoard> read(ui.Image photo, ui.Rect grid) async {
    if (!grid.isFinite ||
        grid.width < 8 * 24 ||
        grid.height < 9 * 24 ||
        grid.left < 0 ||
        grid.top < 0 ||
        grid.right > photo.width ||
        grid.bottom > photo.height ||
        ((grid.width / 8) / (grid.height / 9) - 1).abs() > .08) {
      throw const FormatException(
          '모서리의 교차점을 정확히 맞춰 주세요. 작은 캡처는 원본으로 다시 시도하세요.');
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final scaleX = 8 * _step / grid.width, scaleY = 9 * _step / grid.height;
    canvas.translate(
        _step / 2 - grid.left * scaleX, _step / 2 - grid.top * scaleY);
    canvas.scale(scaleX, scaleY);
    canvas.drawImage(photo, ui.Offset.zero,
        ui.Paint()..filterQuality = ui.FilterQuality.medium);
    final pixels = await _pixels(recorder, 9, 10);
    final templates = await _templates();
    final draft = CapturedBoard();
    for (var row = 0; row < 10; row++) {
      for (var col = 0; col < 9; col++) {
        final (color, bins, count) = _sample(pixels, 9, col, row);
        if (count < 14) continue;
        final pos = Position(file: col, rank: 9 - row);
        final scores = <Piece, double>{};
        for (final glyph in templates) {
          if (glyph.piece.color != color) continue;
          var score = 0.0;
          for (var i = 0; i < bins.length; i++) {
            score += bins[i] * glyph.mask[i];
          }
          scores[glyph.piece] = math.max(scores[glyph.piece] ?? 0, score);
        }
        final ranked = scores.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        if (ranked.isEmpty ||
            ranked.first.value < .74 ||
            ranked.first.value - ranked[1].value < .045) {
          draft.uncertain.add(pos);
          continue;
        }
        draft.board.setPiece(pos, ranked.first.key);
        draft.recognized++;
      }
    }
    return draft;
  }
}

class _Glyph {
  final Piece piece;
  final List<double> mask;
  const _Glyph(this.piece, this.mask);
}
