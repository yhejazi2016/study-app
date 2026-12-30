import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'config.dart';
import 'lesson.dart';

/// Limits the server has too (worker/src/lesson.ts). Checked here first so that
/// nobody waits for an upload that will be refused.
const maxUploadBytes = 6000000;
const maxPhotos = 10;
const maxTextLength = 60000;

/// Why no lesson came back, in words for the student.
class DirectError implements Exception {
  final String message;

  /// Lessons are over for this student today or for everyone this month, so
  /// trying again is no use.
  final bool used;
  const DirectError(this.message, {this.used = false});
}

/// The same words as the server's.
const budgetOver = 'انتهى رصيد الدروس لهذا الشهر. تستطيع إنشاء دروس جديدة من أول الشهر القادم.';

/// Whether the server still has budget. When it cannot be asked, assume so: the
/// student finds out on trying.
Future<bool> serverIsOpen({http.Client? client}) async {
  if (apiUrl.isEmpty) return false;
  final c = client ?? http.Client();
  try {
    final r = await c.get(Uri.parse('$apiUrl/status')).timeout(const Duration(seconds: 10));
    return r.statusCode != 200 || (jsonDecode(r.body) as Map)['open'] != false;
  } catch (_) {
    return true;
  } finally {
    if (client == null) c.close();
  }
}

/// Sends the material to the server and returns the lesson as JSON for
/// `readLesson`. Give either [files] (one PDF, or photos) or [text]. [pages]
/// are the numbers of the PDF's pages in the student's own file.
Future<String> makeLesson({
  required String device,
  required LessonOptions options,
  List<Uint8List> files = const [],
  String text = '',
  List<int> pages = const [],
  http.Client? client,
  String url = apiUrl,
}) async {
  if (files.fold(0, (n, f) => n + f.length) > maxUploadBytes) {
    throw const DirectError('حجم هذه الصفحات كبير. اختر صفحات أقل');
  }
  if (text.length > maxTextLength) throw const DirectError('النص طويل. قسّمه إلى دروس أقصر');
  final request = http.MultipartRequest('POST', Uri.parse('$url/lesson'))
    ..fields['device'] = device
    ..fields['options'] = jsonEncode({
      'questions': options.questions,
      'cards': options.cards,
      'map': options.map,
      'count': options.count,
      'difficulty': options.difficulty.name,
      if (pages.isNotEmpty) 'pages': pages,
    });
  if (text.isNotEmpty) request.fields['text'] = text;
  for (final f in files) {
    request.files.add(http.MultipartFile.fromBytes('file', f, filename: 'lesson'));
  }

  final c = client ?? http.Client();
  final http.Response response;
  try {
    response = await http.Response.fromStream(await c.send(request)).timeout(const Duration(minutes: 6));
  } catch (_) {
    throw const DirectError('انقطع الاتصال قبل أن يكتمل الدرس. تأكد من الإنترنت وحاول مجدداً');
  } finally {
    if (client == null) c.close();
  }
  final body = utf8.decode(response.bodyBytes, allowMalformed: true);
  if (response.statusCode == 200) return body;
  try {
    final e = jsonDecode(body) as Map;
    throw DirectError(e['error'] as String, used: e['code'] == 'person' || e['code'] == 'budget');
  } on DirectError {
    rethrow;
  } catch (_) {
    throw const DirectError('الخدمة مشغولة الآن. حاول بعد قليل');
  }
}

/// A photo small enough to send: phone photos are several megabytes, and the
/// model does not see more detail than this anyway.
Future<Uint8List> shrinkPhoto(Uint8List bytes, {int longest = 1600}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) => w <= longest && h <= longest
        ? const ui.TargetImageSize()
        : w > h
        ? ui.TargetImageSize(width: longest)
        : ui.TargetImageSize(height: longest),
  );
  final image = (await codec.getNextFrame()).image;
  try {
    final pixels = (await image.toByteData())!;
    return img.encodeJpg(
      img.Image.fromBytes(width: image.width, height: image.height, bytes: pixels.buffer, numChannels: 4),
      quality: 80,
    );
  } finally {
    image.dispose();
    codec.dispose();
  }
}
