import 'package:material_ui/material_ui.dart';

String _count(int n, String one, String two, String few, String many) => switch (n) {
  1 => one,
  2 => two,
  _ when n % 100 >= 3 && n % 100 <= 10 => '$n $few',
  _ => '$n $many',
};

String questionsCount(int n) => _count(n, 'سؤال واحد', 'سؤالان', 'أسئلة', 'سؤالاً');
String cardsCount(int n) => _count(n, 'بطاقة واحدة', 'بطاقتان', 'بطاقات', 'بطاقة');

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

/// Text with no Arabic letters, such as an English question or a formula,
/// is laid out left to right.
TextDirection textDirectionOf(String text) => _arabic.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr;

/// A question, option or card in its own direction.
class StudyText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? align;
  const StudyText(this.text, {super.key, this.style, this.align});

  @override
  Widget build(BuildContext context) =>
      Text(bidiProse(text), style: style, textAlign: align, textDirection: textDirectionOf(text));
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
