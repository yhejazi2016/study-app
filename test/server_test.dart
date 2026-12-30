import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:study_app/lesson.dart';
import 'package:study_app/server.dart';

void main() {
  Future<String> ask(MockClientHandler answer, {List<Uint8List> files = const [], String text = 'درس'}) => makeLesson(
    device: 'device-0001',
    options: const LessonOptions(count: 10),
    files: files,
    text: text,
    pages: const [41, 43],
    url: 'https://server',
    client: MockClient(answer),
  );

  test('sends the choices and reads the lesson', () async {
    late String sent;
    final body = await ask((r) async {
      sent = utf8.decode(r.bodyBytes);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'title': 'الخلية',
            'cards': [
              {'front': 'و', 'back': 'ظ', 'page': '41'},
            ],
          }),
        ),
        200,
      );
    });
    expect(sent, contains('"count":10'));
    expect(sent, contains('"pages":[41,43]'));
    expect(sent, contains('device-0001'));
    expect(readLesson(body).title, 'الخلية');
  });

  test('only a used-up budget or turn ends new lessons', () async {
    Future<DirectError> failing(String body, int status) async {
      try {
        await ask((_) async => http.Response.bytes(utf8.encode(body), status));
      } on DirectError catch (e) {
        return e;
      }
      throw StateError('no error');
    }

    final budget = await failing('{"error":"انتهت","code":"budget"}', 429);
    expect((budget.used, budget.message), (true, 'انتهت'));
    expect((await failing('{"error":"حد","code":"person"}', 429)).used, isTrue);
    expect((await failing('{"error":"كبير","code":"large"}', 413)).used, isFalse);
    expect((await failing('<html>', 503)).used, isFalse);
  });

  test('too large is refused before sending', () async {
    var asked = false;
    await expectLater(
      ask((_) async {
        asked = true;
        return http.Response('', 200);
      }, files: [Uint8List(maxUploadBytes + 1)]),
      throwsA(isA<DirectError>()),
    );
    expect(asked, isFalse);
  });

  testWidgets('a phone photo is made smaller and keeps its shape', (tester) async {
    await tester.runAsync(() async {
      final big = img.encodeJpg(img.Image(width: 3000, height: 4000));
      final small = img.decodeJpg(await shrinkPhoto(big))!;
      expect((small.width, small.height), (1200, 1600));
    });
  });
}
