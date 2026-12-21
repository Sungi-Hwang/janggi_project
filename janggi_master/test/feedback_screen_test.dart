import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:janggi_master/screens/feedback_screen.dart';

void main() {
  testWidgets('settings feedback opens without sending or leaving the app',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('ko');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: FeedbackTile())));
    await tester.tap(find.byType(FeedbackTile));
    await tester.pumpAndSettle();
    expect(find.byType(FeedbackScreen), findsOneWidget);
    expect(find.text('kisdice@gmail.com'), findsOneWidget);
    expect(find.text('묘수풀이 힌트 공개 의견 모집'), findsOneWidget);
  });

  Future<void> setup(WidgetTester tester, List<Uri> opened,
      {bool success = true, String language = 'ko'}) async {
    tester.platformDispatcher.localeTestValue = Locale(language);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await tester.pumpWidget(MaterialApp(home: FeedbackScreen(open: (uri) async {
      opened.add(uri);
      return success;
    })));
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'draft stays local until the user opens an email, editing preserves input',
      (tester) async {
    final opened = <Uri>[];
    await setup(tester, opened);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tap(tester, '개선 건의');
    const message = '표시 확대 & 축소 + 10% #장기';
    await tester.enterText(find.byType(TextField), message);
    await tap(tester, '내용 검토하기');
    expect(find.text('[장기 한수] 개선 건의\n\n$message'), findsOneWidget);
    await tap(tester, '수정하기');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        message);
    await tap(tester, '내용 검토하기');
    expect(opened, isEmpty);
    await tap(tester, '이메일 앱에서 초안 열기');
    expect(opened.single.scheme, 'mailto');
    expect(opened.single.path, 'kisdice@gmail.com');
    expect(opened.single.queryParameters, {
      'subject': '[장기 한수] 개선 건의',
      'body': '[장기 한수] 개선 건의\n\n$message',
    });
  });

  testWidgets('contact data blocked and public hint issue never receives text',
      (tester) async {
    final opened = <Uri>[];
    await setup(tester, opened);
    for (final input in ['example@example.org', '010-1234-5678']) {
      await tester.enterText(find.byType(TextField), input);
      await tap(tester, '내용 검토하기');
      expect(find.text('이메일 앱에서 초안 열기'), findsNothing);
    }
    expect(opened, isEmpty);
    await tap(tester, 'GitHub 의견 모집글 열기');
    expect(opened.single.toString(),
        'https://github.com/Sungi-Hwang/janggi_project/issues/1');
  });

  testWidgets('manual copy remains available without a mail app',
      (tester) async {
    final opened = <Uri>[];
    await setup(tester, opened, success: false, language: 'en');
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.enterText(find.byType(TextField), 'The puzzle freezes');
    await tap(tester, 'Review draft');
    expect(clipboard, isNull);
    await tap(tester, 'Open email draft');
    expect(find.textContaining('Cannot open'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, 'Copy draft');
    expect(clipboard, '[Janggi Hansu] Report a problem\n\nThe puzzle freezes');
    expect(opened, hasLength(1));
  });
}
