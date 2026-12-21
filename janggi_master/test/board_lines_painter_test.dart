import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/board.dart';
import 'package:janggi_master/widgets/janggi_board_widget.dart';
import 'package:janggi_master/widgets/puzzle_board_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final preview in [false, true]) {
    for (final flipped in [false, true]) {
      test('board markings, preview=$preview flipped=$flipped', () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..translate(.5, .5);
        final painter = preview
            ? BoardLinesPainter.preview(
                flipBoard: flipped, lineColor: Colors.black)
            : BoardLinesPainter(
                gridSpacing: 50, flipBoard: flipped, lineColor: Colors.black);
        if (!preview) canvas.translate(25, 25);
        painter.paint(
            canvas, preview ? const Size(450, 500) : const Size(400, 450));
        final picture = recorder.endRecording();
        final image = await picture.toImage(450, 500);
        final bytes = (await image.toByteData())!;
        image.dispose();
        picture.dispose();
        bool ink(int x, int y) => bytes.getUint8((450 * y + x) * 4 + 3) > 45;
        for (final y in [50, 100, 400, 450]) {
          expect(ink(200, y), isTrue);
          expect(ink(250, y), isTrue);
        }
        expect(ink(200, 250), isFalse);
        for (final centerY in [75, 425]) {
          for (final sx in [-1, 1]) {
            for (final sy in [-1, 1]) {
              expect(ink(225 + sx * 36, centerY + sy * 45), isTrue);
              expect(ink(225 + sx * 45, centerY + sy * 36), isTrue);
              expect(ink(225 + sx * 36, centerY + sy * 59), isFalse);
            }
          }
        }
        // Check both arms and the missing outside corners at every point.
        for (int f = 0; f < 9; f++) {
          for (int r = 0; r < 10; r++) {
            final marked = ((r == 2 || r == 7) && (f == 1 || f == 7)) ||
                ((r == 3 || r == 6) && f.isEven);
            for (final sx in [-1, 1]) {
              for (final sy in [-1, 1]) {
                // The second frame stroke runs just outside the playing field.
                if (r + sy < 0 || r + sy > 9) continue;
                final expected = marked && f + sx >= 0 && f + sx <= 8;
                final x = 25 + f * 50;
                final y = 25 + r * 50;
                expect(ink(x + sx * 8, y + sy * 4), expected,
                    reason: '$f,$r horizontal $sx,$sy');
                if (f + sx < 0 || f + sx > 8) continue;
                expect(ink(x + sx * 4, y + sy * 8), expected,
                    reason: '$f,$r vertical $sx,$sy');
              }
            }
          }
        }
      });
    }
  }

  test('tiny previews retain palace diagonals without corner flourishes',
      () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(5)
      ..translate(.1, .1);
    const BoardLinesPainter.preview(flipBoard: false, lineColor: Colors.black)
        .paint(canvas, const Size(90, 100));
    final picture = recorder.endRecording();
    final image = await picture.toImage(450, 500);
    final bytes = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    expect(bytes.getUint8((450 * 50 + 200) * 4 + 3), greaterThan(0));
    expect(bytes.getUint8((450 * 30 + 189) * 4 + 3), 0);
  });

  testWidgets('shared board lines in mobile board and flipped preview',
      (tester) async {
    const output = String.fromEnvironment('BOARD_RENDER');
    if (output.isNotEmpty) {
      await tester.runAsync(() async {
        final fonts = FontLoader('NotoSerifCJKkr')
          ..addFont(rootBundle.load('assets/fonts/NotoSerifCJKkr-Regular.otf'));
        await fonts.load();
      });
    }
    final board = Board()..setupInitialPosition();
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'NotoSerifCJKkr'),
        home: Scaffold(
            body: Center(
                child: RepaintBoundary(
          key: key,
          child: ColoredBox(
              color: const Color(0xfff8f4ed),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                    width: 360,
                    height: 400,
                    child: JanggiBoardWidget(board: board)),
                const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                        width: 252,
                        height: 280,
                        child: PuzzleBoardPreview(
                            fen: '9/4k4/9/9/2p6/8P/9/9/4K4/9 w - - 0 1',
                            flipBoard: true))),
              ])),
        )))));
    if (output.isNotEmpty) {
      await tester.runAsync(() => precacheImage(
          const AssetImage('assets/images/장기판.png'), key.currentContext!));
    }
    await tester.pumpAndSettle();
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<BoardLinesPainter>();
    expect(painters.map((p) => p.flipBoard), [false, true]);
    if (output.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(output).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
