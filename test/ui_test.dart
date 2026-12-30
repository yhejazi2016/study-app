import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:study_app/config.dart';
import 'package:study_app/models.dart';
import 'package:study_app/screens/home_screen.dart';
import 'package:study_app/screens/quiz_screen.dart';
import 'package:study_app/screens/set_screen.dart';
import 'package:study_app/store.dart';
import 'package:study_app/ui.dart';

const rtl = TextDirection.rtl, ltr = TextDirection.ltr;

void main() {
  test('a text is read in the direction of its language', () {
    for (final (text, direction) in [
      ('What does print() do?', ltr),
      ('ما وظيفة print("Hello world!") في لغة بايثون؟', rtl),
      ('ATP هو حامل الطاقة', rtl),
      ('Which word means كتاب in English?', ltr),
      ('x = 5', ltr),
      ('ق(س) = س^٢', rtl),
    ]) {
      expect(textDirectionOf(text), direction, reason: text);
    }
    expect(textDirectionOf('ATP وNADPH', like: 'ما نواتج التفاعلات الضوئية؟'), rtl);
  });

  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: rtl,
        child: Material(child: child),
      ),
    ),
  );

  testWidgets('a number stands on the side of its question, and code keeps its own', (tester) async {
    await show(tester, const StudyText('4', like: 'كم عدد الخيارات؟'));
    expect(tester.widget<Text>(find.byType(Text)).textAlign, TextAlign.right);
    await show(tester, const StudyText('4', like: 'How many?'));
    expect(tester.widget<Text>(find.byType(Text)).textAlign, TextAlign.left);
    await show(tester, const StudyText('ما ناتج هذا البرنامج؟\nx = 5\nprint(x)'));
    final parts = tester.widgetList<Text>(find.byType(Text)).toList();
    expect([for (final p in parts) p.textAlign], [TextAlign.right, TextAlign.left]);
    expect(parts.last.data, 'x = 5\nprint(x)');
  });

  testWidgets('the lesson screen starts with the quiz and folds the answers away', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    final set = StudySet(
      id: newId(),
      title: 'Python',
      subject: '',
      createdAt: DateTime(2026),
      questions: [
        Question(id: newId(), text: 'What is x?', options: const ['a name', 'a loop'], answer: 0),
      ],
      cards: const [],
    );
    await Store.instance.add(set);
    await show(tester, SetScreen(id: set.id));
    expect(find.text('What is x?'), findsNothing);
    expect(find.textContaining('أعد أخطاءك'), findsNothing);

    await Store.instance.record(set.questions.single.id, false);
    await tester.pump();
    expect(find.textContaining('أعد أخطاءك'), findsOneWidget);

    await tester.tap(find.text('اختبرني'));
    await tester.pumpAndSettle();
    expect(find.byType(QuizScreen), findsOneWidget);
    // Letters and sides follow the question's language.
    expect(tester.getCenter(find.text('A')).dx, lessThan(tester.getCenter(find.text('a name')).dx));
  });

  testWidgets('the home screen leads to the app and its developer', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    await show(tester, const HomeScreen());
    await tester.tap(find.byTooltip('عن التطبيق'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(developerWhatsApp), 200);
    expect(find.text(developerName), findsOneWidget);
    expect(find.text(developerEmail), findsOneWidget);
  });
}
