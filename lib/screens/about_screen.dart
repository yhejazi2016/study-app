import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../ui.dart';

/// What the app does, what happens to the student's pages, and who made it.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  /// Opens [uri], or copies [value] where no app can open it.
  Future<void> _open(BuildContext context, Uri uri, String value) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) showMessage(context, 'تعذّر فتحه، فنُسخ لك: $value');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget contact(IconData icon, String value, String label, [Uri? uri]) => ListTile(
      leading: CircleAvatar(child: Icon(icon, color: theme.colorScheme.onPrimaryContainer)),
      title: Text(value, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
      subtitle: Text(label),
      trailing: uri == null ? null : const Icon(Icons.chevron_right),
      onTap: uri == null ? null : () => _open(context, uri, value),
    );
    Widget point(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.6))),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('عن التطبيق')),
      body: PageList(
        children: [
          const SizedBox(height: 8),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Image.asset('web/icons/Icon-192.png', width: 88, height: 88, excludeFromSemantics: true),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            appName,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(appTagline, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 28),
          point(
            Icons.auto_stories_outlined,
            'يساعد طلاب المدارس والجامعات على المذاكرة من موادهم: ملف PDF أو صور أو نص يصبح أسئلة اختيار '
            'وبطاقات وخريطة ذهنية مشروحة، مع دفتر يجمع أخطاءك لتعيدها.',
          ),
          point(
            Icons.lock_outline,
            'دروسك وتقدمك محفوظة على جهازك. تُرسل الصفحات التي تختارها وحدها إلى الذكاء الاصطناعي لإعداد الدرس، '
            'ولا يحتفظ بها خادم التطبيق.',
          ),
          point(Icons.fact_check_outlined, 'الذكاء الاصطناعي قد يخطئ، فراجع المهم مع كتابك أو معلمك.'),
          const SizedBox(height: 12),
          Text('مطوّر التطبيق', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                contact(Icons.person_outline, developerName, 'المطوّر'),
                const Divider(height: 1),
                contact(
                  Icons.email_outlined,
                  developerEmail,
                  'البريد الإلكتروني',
                  Uri(scheme: 'mailto', path: developerEmail),
                ),
                const Divider(height: 1),
                contact(
                  Icons.chat_outlined,
                  developerWhatsApp,
                  'واتساب',
                  Uri.https('wa.me', developerWhatsApp.substring(1)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
