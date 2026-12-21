import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/models/board.dart';
import 'package:janggi_master/models/piece.dart';
import 'package:janggi_master/screens/custom_puzzle_editor_screen.dart';
import 'package:janggi_master/providers/settings_provider.dart';
import 'package:janggi_master/services/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:janggi_master/models/position.dart';
import 'package:janggi_master/services/board_capture.dart';
import 'package:janggi_master/screens/board_capture_screen.dart';
import 'package:janggi_master/theme/janggi_skin.dart';
import 'package:janggi_master/widgets/janggi_board_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader(JanggiSkin.displayFontFamily)
      ..addFont(rootBundle.load('assets/fonts/NotoSerifCJKkr-Regular.otf'));
    await loader.load();
  });
  for (final skin in [
    JanggiSkin.pieceTraditional,
    JanggiSkin.pieceReadableDisc,
    JanggiSkin.pieceLegacyGold
  ]) {
    testWidgets('read Flutter board $skin', (tester) async {
      final board = Board()..setupInitialPosition();
      final key = GlobalKey();
      final flip = skin == JanggiSkin.pieceLegacyGold;
      await tester.pumpWidget(MaterialApp(
          home: Center(
              child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: 390,
                    height: 432,
                    child: JanggiBoardWidget(
                        board: board, pieceSkin: skin, flipBoard: flip),
                  )))));
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final errors = <String>[];
      await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage(pixelRatio: 2.5);
        try {
          final draft = await BoardCapture.read(
              image, const Rect.fromLTWH(87.5, 92.5, 800, 900));
          for (var x = 0; x < 9; x++) {
            for (var y = 0; y < 10; y++) {
              final expected = board.getPiece(
                  Position(file: flip ? 8 - x : x, rank: flip ? 9 - y : y));
              final actual = draft.board.getPiece(Position(file: x, rank: y));
              if (expected != actual) {
                errors.add('($x,$y) $expected != $actual');
              }
            }
          }
          if (draft.uncertain.isNotEmpty) {
            errors.add('uncertain ${draft.uncertain}');
          }
          final offset = await BoardCapture.read(
              image, const Rect.fromLTWH(89.5, 90.5, 800, 900));
          for (var x = 0; x < 9; x++) {
            for (var y = 0; y < 10; y++) {
              final pos = Position(file: x, rank: y);
              final piece = offset.board.getPiece(pos);
              if (piece != draft.board.getPiece(pos) &&
                  !offset.uncertain.contains(pos)) {
                errors.add('unflagged wrong position $pos');
              }
            }
          }
          if (offset.recognized < 28) {
            errors.add('offset count ${offset.recognized}');
          }
        } finally {
          image.dispose();
        }
      });
      expect(errors, isEmpty);
    });
  }

  testWidgets('rejects unreadable input and requires checking ambiguous cells',
      (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: RepaintBoundary(
      key: key,
      child: SizedBox(
          width: 390,
          height: 434,
          child: Stack(children: [
            Positioned.fill(
                child:
                    JanggiBoardWidget(board: Board()..setupInitialPosition())),
            const Positioned(
                left: 188,
                top: 190,
                width: 14,
                height: 14,
                child: ColoredBox(color: Color(0xFF993333))),
          ])),
    ))));
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    late Uint8List png;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        await expectLater(
            BoardCapture.read(image, Rect.zero), throwsFormatException);
        final draft = await BoardCapture.read(
            image, const Rect.fromLTWH(70, 74, 640, 720));
        expect(draft.uncertain, contains(const Position(file: 4, rank: 5)));
        expect(draft.recognized, 32);
        png = (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    });

    const channel = MethodChannel('janggi_hansu/board_capture');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      expect(call.method, 'pick');
      return png;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    CapturedBoard? applied;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                    body: TextButton(
                  onPressed: () async {
                    applied = await Navigator.push<CapturedBoard>(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const BoardCaptureScreen()));
                  },
                  child: const Text('import'),
                )))));
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(f, findsOneWidget);
    }

    await tester.tap(find.text('import'));
    await tester.pump();
    await waitFor(find.text('배치 읽기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('배치 읽기'));
    await waitFor(find.text('?'));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.tap(find.text('원본 보기'));
    await tester.pumpAndSettle();
    expect(find.text('?'), findsNothing);
    await tester.tap(find.text('초안 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('빈칸으로 확인'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('배치에 적용'));
    await tester.pumpAndSettle();
    expect(applied?.recognized, 32);
    expect(applied?.uncertain, isEmpty);
  });

  testWidgets('cancel preserves the editor, sparse board imports after review',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    final board = Board()
      ..setPiece(const Position(file: 4, rank: 8),
          const Piece(type: PieceType.general, color: PieceColor.red))
      ..setPiece(const Position(file: 4, rank: 1),
          const Piece(type: PieceType.general, color: PieceColor.blue))
      ..setPiece(const Position(file: 6, rank: 4),
          const Piece(type: PieceType.chariot, color: PieceColor.blue))
      ..setPiece(const Position(file: 4, rank: 5),
          const Piece(type: PieceType.cannon, color: PieceColor.red));
    await tester.pumpWidget(MaterialApp(
        home: Center(
            child: RepaintBoundary(
                key: key,
                child: SizedBox(
                    width: 390,
                    height: 434,
                    child: JanggiBoardWidget(board: board))))));
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    late Uint8List png;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        png = (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    });
    const channel = MethodChannel('janggi_hansu/board_capture');
    var cancelled = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel, (call) async => cancelled ? null : png);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsService();
    await settings.init();
    await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => SettingsProvider(settings),
        child: const MaterialApp(
            home: CustomPuzzleEditorScreen(
                mode: CustomPuzzleEditorMode.aiContinue))));
    await tester.pumpAndSettle();
    final start = find.textContaining('캡처에서 배치 읽기 · 실험');
    final initialChariots = find.text('車').evaluate().length;
    expect(initialChariots, greaterThanOrEqualTo(4));
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(find.text('車'), findsNWidgets(initialChariots));
    cancelled = false;
    await tester.tap(start);
    await tester.pump();
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(f, findsOneWidget);
    }

    await waitFor(find.text('배치 읽기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('배치 읽기'));
    await waitFor(find.text('배치에 적용'));
    expect(find.textContaining('기물 4개'), findsOneWidget);
    await tester.tap(find.text('배치에 적용'));
    await tester.pumpAndSettle();
    expect(find.textContaining('초안을 적용했어요'), findsOneWidget);
    expect(find.text('車'), findsNWidgets(initialChariots - 3));
  });
}
