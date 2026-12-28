import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../config.dart';
import '../models.dart';
import '../share.dart';
import '../ui.dart';
import 'mindmap_view.dart' show safeFileName;

/// Sends a set, or the student's mistakes, to someone else.
Future<void> shareSet(BuildContext context, StudySet set) {
  final link = shareLink(set);
  final fits = link.length <= maxLinkLength;
  final message = 'جرّب «${set.title}» على $appName';

  Future<void> run(BuildContext sheet, Future<void> Function() action) async {
    Navigator.pop(sheet);
    try {
      await action();
    } catch (_) {
      if (context.mounted) showMessage(context, 'تعذّرت المشاركة. حاول مجدداً');
    }
  }

  Future<void> save() async {
    final saved = await FilePicker.saveFile(
      fileName: '${safeFileName(set.title)}.txt',
      bytes: Uint8List.fromList(utf8.encode('$message\n#s=${encodeSet(set)}\n')),
      mimeType: 'text/plain',
    );
    // A browser only starts a download, and returns nothing.
    if ((saved != null || kIsWeb) && context.mounted) {
      showMessage(context, 'حُفظ الملف. يفتحه زميلك من «درس جديد» ثم «افتح ملفاً شاركه زميل»');
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              fits
                  ? 'كل من يصله الرابط يستطيع فتح الأسئلة والبطاقات. لا يحتوي على ملفك ولا على إجاباتك.'
                  : 'هذا الدرس طويل على رابط، فأرسله كملف. لا يحتوي على ملفك الأصلي ولا على إجاباتك.',
              style: Theme.of(sheet).textTheme.bodyMedium?.copyWith(height: 1.6),
            ),
          ),
          if (fits) ...[
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('مشاركة الرابط'),
              onTap: () => run(sheet, () => SharePlus.instance.share(ShareParams(text: '$message\n$link'))),
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('نسخ الرابط'),
              onTap: () => run(sheet, () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (context.mounted) showMessage(context, 'نُسخ الرابط');
              }),
            ),
          ],
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('حفظ كملف'),
            onTap: () => run(sheet, save),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
