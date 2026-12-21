import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../models/piece.dart';
import '../models/position.dart';
import '../services/board_capture.dart';

class BoardCaptureScreen extends StatefulWidget {
  const BoardCaptureScreen({super.key});

  @override
  State<BoardCaptureScreen> createState() => _BoardCaptureScreenState();
}

class _BoardCaptureScreenState extends State<BoardCaptureScreen> {
  ui.Image? _image;
  Rect _grid = Rect.zero;
  CapturedBoard? _draft;
  bool _busy = false;
  bool _original = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _pick();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final image = await BoardCapture.pick();
      if (!mounted) {
        image?.dispose();
        return;
      }
      if (image == null) {
        Navigator.pop(context);
        return;
      }
      final step = math.min(image.width / 9.75, image.height / 10.8);
      setState(() {
        _image = image;
        _grid = Rect.fromCenter(
            center: Offset(image.width / 2, image.height / 2),
            width: step * 8,
            height: step * 9);
        _busy = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              '사진을 열 수 없어요. 12MB·1,200만 화소 이하의 PNG, JPEG, WebP 캡처를 선택해 주세요.';
        });
      }
    }
  }

  Future<void> _read() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final draft = await BoardCapture.read(_image!, _grid);
      if (!mounted) return;
      setState(() {
        if (draft.recognized == 0) {
          _error = '읽힌 기물이 없어요. 양쪽 점을 다시 맞추거나 한자 기물이 보이는 캡처를 사용하세요.';
        } else {
          _draft = draft;
        }
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '캡처를 읽지 못했어요. 다른 사진을 선택해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(Position position) async {
    final draft = _draft!;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
          child: SingleChildScrollView(
              child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('이 자리에 놓을 기물을 선택하세요'),
          for (final color in PieceColor.values)
            Padding(
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final type in PieceType.values)
                      TextButton(
                          onPressed: () => Navigator.pop(
                              context, Piece(type: type, color: color)),
                          child: Text(
                              '${color == PieceColor.blue ? '초' : '한'} ${Piece(type: type, color: color).character}',
                              style: TextStyle(
                                  fontSize: 18,
                                  color: color == PieceColor.blue
                                      ? Colors.blue.shade900
                                      : Colors.red.shade900))),
                  ],
                )),
          TextButton.icon(
              onPressed: () => Navigator.pop(context, false),
              icon: const Icon(Icons.clear),
              label: const Text('빈칸으로 확인')),
        ],
      ))),
    );
    if (!mounted || choice == null) return;
    setState(() {
      final before = draft.board.getPiece(position);
      final piece = choice is Piece ? choice : null;
      if (before == null && piece != null) draft.recognized++;
      if (before != null && piece == null) draft.recognized--;
      draft.board.setPiece(position, piece);
      draft.uncertain.remove(position);
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final image = _image;
    return Scaffold(
      backgroundColor: const Color(0xFFF5E6D3),
      appBar: AppBar(
        title: Text(draft == null ? '캡처에서 배치 읽기' : '배치 초안 확인'),
        backgroundColor: const Color(0xFF3E2723),
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(draft == null
                      ? '장기 한수 한자 기물 전용 · 기기에서만 처리\n두 점을 왼쪽 위와 오른쪽 아래 끝 교차점에 맞춰 주세요.'
                      : '기물 ${draft.recognized}개 · 확인할 곳 ${draft.uncertain.length}개\n놓친 기물과 물음표를 눌러 수정하세요. 적용하면 기존 배치가 바뀝니다.'),
                  const SizedBox(height: 8),
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: Colors.red.shade900)),
                  Expanded(
                      child: _busy
                          ? const Center(child: CircularProgressIndicator())
                          : image == null
                              ? const SizedBox.shrink()
                              : LayoutBuilder(
                                  builder: (context, limits) => draft == null
                                      ? _align(image, limits)
                                      : _review(image, limits, draft))),
                  if (!_busy && image == null)
                    FilledButton(
                        onPressed: _pick, child: const Text('다른 사진 선택')),
                  if (!_busy && image != null && draft == null)
                    FilledButton(onPressed: _read, child: const Text('배치 읽기')),
                  if (draft != null) ...[
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          TextButton(
                              onPressed: () => setState(() {
                                    _draft = null;
                                    _original = false;
                                  }),
                              child: const Text('범위 다시 맞추기')),
                          TextButton(
                              onPressed: () =>
                                  setState(() => _original = !_original),
                              child: Text(_original ? '초안 보기' : '원본 보기')),
                        ]),
                    FilledButton(
                        onPressed: draft.uncertain.isNotEmpty ||
                                draft.recognized == 0 ||
                                _original
                            ? null
                            : () => Navigator.pop(context, draft),
                        child: Text(draft.uncertain.isEmpty
                            ? '배치에 적용'
                            : '물음표를 먼저 확인해 주세요')),
                  ],
                ],
              ))),
    );
  }

  Widget _align(ui.Image image, BoxConstraints limits) {
    const margin = 22.0;
    final scale = math.min((limits.maxWidth - 2 * margin) / image.width,
        (limits.maxHeight - 2 * margin) / image.height);
    if (scale <= 0) return const SizedBox.shrink();
    final rect =
        Rect.fromPoints(_grid.topLeft * scale, _grid.bottomRight * scale);
    Widget handle(bool first) {
      final point = first ? rect.topLeft : rect.bottomRight;
      return Positioned(
        left: point.dx,
        top: point.dy,
        width: 2 * margin,
        height: 2 * margin,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            final original = first ? _grid.topLeft : _grid.bottomRight;
            final next = original + details.delta / scale;
            final x = next.dx.clamp(first ? 0.0 : _grid.left + 80,
                first ? _grid.right - 80 : image.width.toDouble());
            final y = next.dy.clamp(first ? 0.0 : _grid.top + 90,
                first ? _grid.bottom - 90 : image.height.toDouble());
            setState(() {
              _grid = first
                  ? Rect.fromPoints(Offset(x, y), _grid.bottomRight)
                  : Rect.fromPoints(_grid.topLeft, Offset(x, y));
              _error = null;
            });
          },
          child: Center(
              child: Container(
                  width: 21,
                  height: 21,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(
                            color: Colors.blue,
                            blurRadius: 4,
                            spreadRadius: 1,
                            blurStyle: BlurStyle.outer)
                      ]))),
        ),
      );
    }

    return Center(
        child: SizedBox(
            width: image.width * scale + 2 * margin,
            height: image.height * scale + 2 * margin,
            child: Stack(children: [
              Positioned.fill(
                  left: margin,
                  top: margin,
                  right: margin,
                  bottom: margin,
                  child: RawImage(image: image, fit: BoxFit.fill)),
              for (var i = 0; i < 9; i++)
                Positioned(
                    left: margin + rect.left + i * rect.width / 8,
                    top: margin + rect.top,
                    width: 1,
                    height: rect.height,
                    child: const ColoredBox(color: Color(0xAA008AFF))),
              for (var i = 0; i < 10; i++)
                Positioned(
                    top: margin + rect.top + i * rect.height / 9,
                    left: margin + rect.left,
                    height: 1,
                    width: rect.width,
                    child: const ColoredBox(color: Color(0xAA008AFF))),
              handle(true),
              handle(false),
            ])));
  }

  Widget _review(ui.Image image, BoxConstraints limits, CapturedBoard draft) {
    final step = math.min(limits.maxWidth / 9, limits.maxHeight / 10);
    final sx = step * 8 / _grid.width, sy = step * 9 / _grid.height;
    return Center(
        child: SizedBox(
            width: step * 9,
            height: step * 10,
            child: Stack(children: [
              Positioned(
                  left: step / 2 - _grid.left * sx,
                  top: step / 2 - _grid.top * sy,
                  width: image.width * sx,
                  height: image.height * sy,
                  child: RawImage(image: image, fit: BoxFit.fill)),
              if (!_original)
                ...List.generate(90, (index) {
                  final x = index % 9, y = index ~/ 9;
                  final pos = Position(file: x, rank: 9 - y);
                  final piece = draft.board.getPiece(pos);
                  final unknown = draft.uncertain.contains(pos);
                  return Positioned(
                      left: x * step,
                      top: y * step,
                      width: step,
                      height: step,
                      child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _edit(pos),
                          child: piece == null && !unknown
                              ? null
                              : Center(
                                  child: Container(
                                  alignment: Alignment.center,
                                  width: step * .88,
                                  height: step * .88,
                                  decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: unknown
                                          ? Colors.amber
                                          : piece?.color == PieceColor.blue
                                              ? Colors.blue.shade900
                                              : Colors.red.shade900),
                                  child: FittedBox(
                                      child: Text(
                                          unknown ? '?' : piece!.character,
                                          style: TextStyle(
                                              color: unknown
                                                  ? Colors.black
                                                  : Colors.white,
                                              fontSize: step * .6))),
                                ))));
                }),
            ])));
  }
}
