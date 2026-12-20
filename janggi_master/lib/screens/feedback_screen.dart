import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

const _support = 'kisdice@gmail.com';
const _issue = 'https://github.com/Sungi-Hwang/janggi_project/issues/1';

bool _english(BuildContext context) =>
    View.of(context).platformDispatcher.locale.languageCode == 'en';

class FeedbackTile extends StatelessWidget {
  const FeedbackTile({super.key});

  @override
  Widget build(BuildContext context) {
    final en = _english(context);
    return ListTile(
      leading: const Icon(Icons.feedback_outlined, color: Colors.brown),
      title: Text(en ? 'Feedback' : '문제 신고 및 건의'),
      subtitle: Text(en
          ? 'Support email and puzzle hint feedback'
          : '지원 이메일 · 묘수풀이 힌트 의견 모집'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const FeedbackScreen()),
      ),
    );
  }
}

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key, this.open});

  final Future<bool> Function(Uri)? open;

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _message = TextEditingController();
  bool _issueReport = true;
  String? _review;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _copy(String text, bool en) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _notice(en ? 'Copied. Nothing sent.' : '복사했어요. 아직 전송되지 않았습니다.');
    } on PlatformException {
      _notice(en ? 'Select the text to copy it.' : '텍스트를 길게 눌러 직접 복사해 주세요.');
    }
  }

  Future<void> _open(Uri uri, bool en) async {
    try {
      final launch = widget.open;
      if (await (launch != null
          ? launch(uri)
          : launchUrl(uri, mode: LaunchMode.externalApplication))) {
        return;
      }
    } on Exception {
      // Keep the reviewed draft on screen for manual copy.
    }
    _notice(en
        ? 'Cannot open the app. Copy the text or link instead.'
        : '앱을 열지 못했어요. 내용이나 주소를 복사해 주세요.');
  }

  @override
  Widget build(BuildContext context) {
    final en = _english(context);
    final bug = en ? 'Report a problem' : '문제 신고';
    final idea = en ? 'Suggestion' : '개선 건의';
    final category = _issueReport ? bug : idea;
    final review = _review;
    final title = en ? 'Feedback' : '문제 신고 및 건의';
    const heading = TextStyle(
        fontWeight: FontWeight.bold, color: Colors.brown, fontSize: 17);
    return Scaffold(
      appBar: AppBar(
          title: Text(title),
          backgroundColor: const Color(0xFF3E2723),
          foregroundColor: Colors.white),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(en ? 'Email support' : '개발팀에 이메일로 의견 보내기', style: heading),
            const SelectableText(_support),
            const SizedBox(height: 12),
            Text(en
                ? 'Leave out names, phone numbers, email addresses and account details. No logs or game records are attached.'
                : '이름, 전화번호, 이메일, 계정 정보는 적지 마세요. 앱 로그나 기보는 첨부되지 않습니다.'),
            const SizedBox(height: 12),
            if (review == null) ...[
              Wrap(spacing: 8, children: [
                ChoiceChip(
                    label: Text(bug),
                    selected: _issueReport,
                    onSelected: (_) => setState(() => _issueReport = true)),
                ChoiceChip(
                    label: Text(idea),
                    selected: !_issueReport,
                    onSelected: (_) => setState(() => _issueReport = false)),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _message,
                minLines: 4,
                maxLines: 8,
                maxLength: 500,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: category,
                  alignLabelWithHint: true,
                  hintText: _issueReport
                      ? (en
                          ? 'Which screen were you on? What happened?'
                          : '어느 화면에서 무엇을 눌렀을 때 어떤 문제가 생겼나요?')
                      : (en
                          ? 'What would make playing easier?'
                          : '어떤 점을 바꾸면 더 편하게 둘 수 있을까요?'),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _message,
                builder: (_, value, __) => FilledButton(
                  onPressed: value.text.trim().isEmpty
                      ? null
                      : () {
                          final text = value.text.trim();
                          if (RegExp(r'@|(?:\d[ .()-]*){9}').hasMatch(text)) {
                            _notice(en
                                ? 'Remove email addresses or long numbers first.'
                                : '이메일 주소나 긴 번호를 지운 뒤 다시 확인해 주세요.');
                            return;
                          }
                          FocusScope.of(context).unfocus();
                          setState(() => _review =
                              '[${en ? "Janggi Hansu" : "장기 한수"}] $category\n\n$text');
                        },
                  child: Text(en ? 'Review draft' : '내용 검토하기'),
                ),
              ),
            ] else ...[
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(review))),
              const SizedBox(height: 8),
              Text(en
                  ? 'Check for personal details. Your email app shows your sender address. Only you can press Send there.'
                  : '개인정보가 없는지 확인하세요. 이메일 앱에서 직접 전송하면 발신 주소가 개발팀에 표시됩니다.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.mail_outline),
                label: Text(en ? 'Open email draft' : '이메일 앱에서 초안 열기'),
                onPressed: () => _open(
                    Uri(
                        scheme: 'mailto',
                        path: _support,
                        query:
                            'subject=${Uri.encodeComponent(review.split('\n').first)}&body=${Uri.encodeComponent(review)}'),
                    en),
              ),
              Wrap(alignment: WrapAlignment.center, children: [
                TextButton(
                    onPressed: () => _copy(review, en),
                    child: Text(en ? 'Copy draft' : '내용 복사')),
                TextButton(
                    onPressed: () => setState(() => _review = null),
                    child: Text(en ? 'Edit' : '수정하기')),
              ]),
            ],
            const Divider(height: 36),
            Text(en ? 'Puzzle hints · Public discussion' : '묘수풀이 힌트 공개 의견 모집',
                style: heading),
            const SizedBox(height: 6),
            Text(en
                ? 'Discuss puzzle hints only. Send other feedback by email. GitHub comments and usernames are public. Your draft stays here.'
                : '묘수풀이 힌트에 관한 의견만 남겨 주세요. 그 외 문의는 위 이메일로 부탁드립니다. GitHub 댓글과 사용자 이름은 모두에게 공개됩니다. 위에서 작성한 내용은 옮겨지지 않습니다.'),
            const SizedBox(height: 10),
            OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new),
                onPressed: () => _open(Uri.parse(_issue), en),
                label:
                    Text(en ? 'View GitHub discussion' : 'GitHub 의견 모집글 열기')),
            TextButton(
                onPressed: () => _copy(_issue, en),
                child: Text(en ? 'Copy link' : '모집글 링크 복사')),
          ],
        ),
      ),
    );
  }
}
