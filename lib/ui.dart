import 'package:material_ui/material_ui.dart';

String _count(int n, String one, String two, String few, String many) => switch (n) {
  1 => one,
  2 => two,
  _ when n % 100 >= 3 && n % 100 <= 10 => '$n $few',
  _ => '$n $many',
};

String questionsCount(int n) => _count(n, 'سؤال واحد', 'سؤالان', 'أسئلة', 'سؤالاً');
String cardsCount(int n) => _count(n, 'بطاقة واحدة', 'بطاقتان', 'بطاقات', 'بطاقة');

String lessonsCount(int n) => _count(n, 'درس واحد', 'درسين', 'دروس', 'درساً');

Color gradeColor(double percent) => percent >= 80
    ? Colors.green.shade700
    : percent >= 50
    ? Colors.orange.shade800
    : Colors.red.shade700;

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;
  const EmptyState(this.icon, this.text, {super.key, this.action});

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.7)),
          if (action != null) ...[const SizedBox(height: 24), action!],
        ],
      ),
    ),
  );
}

/// Keeps pages readable on a wide computer window.
class PageList extends StatelessWidget {
  final List<Widget> children;
  final double bottom;
  const PageList({super.key, required this.children, this.bottom = 24});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final side = c.maxWidth > 752 ? (c.maxWidth - 720) / 2 : 16.0;
      return ListView(padding: EdgeInsets.fromLTRB(side, 16, side, bottom), children: children);
    },
  );
}

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

final _arabic = RegExp(r'[\u0600-\u06FF]');
final _arabicWord = RegExp(r'[\u0620-\u064A]+');
final _latinWord = RegExp('[A-Za-z]+');
final _letter = RegExp(r'[A-Za-z\u0620-\u064A]');

/// The direction [text] is read in. An Arabic sentence may start with a foreign
/// word and an English one may quote an Arabic word, so when both are there the
/// first letter decides if it is Arabic, then the text it belongs to ([like], such
/// as the question of an option), then the larger number of words.
TextDirection textDirectionOf(String text, {String? like}) {
  if (!_arabic.hasMatch(text)) return TextDirection.ltr;
  final first = _letter.firstMatch(text)?[0];
  if (first == null || _arabic.hasMatch(first)) return TextDirection.rtl;
  if (like != null && _letter.hasMatch(like)) return textDirectionOf(like);
  return _arabicWord.allMatches(text).length >= _latinWord.allMatches(text).length
      ? TextDirection.rtl
      : TextDirection.ltr;
}

/// [text] ready to be laid out in its own direction.
String studyProse(String text, {String? like}) =>
    textDirectionOf(text, like: like) == TextDirection.rtl ? bidiProse(text) : text;

/// A question, option or card in its own direction. A number or a sign alone
/// is placed like the text it belongs to, given in [like]. Lines of code under
/// an Arabic question keep their own direction.
class StudyText extends StatelessWidget {
  final String text;
  final String? like;
  final TextStyle? style;
  final TextAlign? align;
  const StudyText(this.text, {super.key, this.like, this.style, this.align});

  @override
  Widget build(BuildContext context) {
    final parts = <String>[];
    TextDirection? last;
    for (final line in text.split('\n')) {
      final direction = _letter.hasMatch(line) ? textDirectionOf(line, like: like ?? text) : last;
      if (parts.isNotEmpty && direction == last) {
        parts.last += '\n$line';
      } else {
        parts.add(line);
      }
      last = direction;
    }
    if (parts.length == 1) return _part(context, text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [for (final p in parts) _part(context, p)],
    );
  }

  Widget _part(BuildContext context, String part) {
    final direction = textDirectionOf(part, like: like);
    final beside = like != null && _letter.hasMatch(like!)
        ? textDirectionOf(like!)
        : _letter.hasMatch(part)
        ? direction
        : Directionality.of(context);
    return Text(
      studyProse(part, like: like),
      style: style,
      textAlign: align ?? (beside == TextDirection.rtl ? TextAlign.right : TextAlign.left),
      textDirection: direction,
    );
  }
}

final _proseRun = RegExp(r'[^\u0600-\u06FF\s][^\u0600-\u06FF\n]*[^\u0600-\u06FF\s]|[^\u0600-\u06FF\s]');
// Greek letters and signs alone, as in جا(π ÷ ٦), belong to an Arabic formula.
final _hasLatin = RegExp('[A-Za-z0-9]');
const _edgePunct = ' ().,،؛:!?؟«»"\'-';

/// Keeps formulas and foreign words in their written order inside an Arabic
/// sentence, by isolating each run as left-to-right text. Punctuation
/// and brackets at the edges of a run stay with the Arabic sentence, so "(أ)."
/// and "(ص 12)" keep their right-to-left shape.
String bidiProse(String text) => text.replaceAllMapped(_proseRun, (m) {
  var s = m[0]!;
  var start = 0, end = s.length;
  int count(String c, int a, int b) => s.substring(a, b).split(c).length - 1;
  while (start < end &&
      _edgePunct.contains(s[start]) &&
      !(s[start] == '(' && count('(', start, end) <= count(')', start, end))) {
    start++;
  }
  while (end > start &&
      _edgePunct.contains(s[end - 1]) &&
      !(s[end - 1] == ')' && count(')', start, end) <= count('(', start, end))) {
    end--;
  }
  final core = s.substring(start, end);
  if (!_hasLatin.hasMatch(core)) return s;
  return '${s.substring(0, start)}\u202A$core\u202C${s.substring(end)}';
});
