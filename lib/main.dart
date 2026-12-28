import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'models.dart';
import 'screens/home_screen.dart';
import 'screens/shared_screen.dart';
import 'share.dart';
import 'store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.instance.init();
  // Read before Flutter takes over the address bar.
  final shared = decodeLink('#${Uri.base.fragment}');
  runApp(StudyApp(shared: shared, brokenLink: shared == null && Uri.base.fragment.contains('s=')));
}

class StudyApp extends StatefulWidget {
  final StudySet? shared;
  final bool brokenLink;
  const StudyApp({super.key, this.shared, this.brokenLink = false});
  @override
  State<StudyApp> createState() => _StudyAppState();
}

class _StudyAppState extends State<StudyApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.shared case final set?) _open(set);
      if (widget.brokenLink) _broken();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _open(StudySet set) =>
      _navigator.currentState?.push(MaterialPageRoute<void>(builder: (_) => SharedScreen(set: set)));

  void _broken() => _messenger.currentState?.showSnackBar(
    const SnackBar(content: Text('الرابط غير مكتمل. اطلب من صاحبه إرساله من جديد أو إرسال الملف')),
  );

  /// A shared link opened while the app is already in this browser tab.
  @override
  Future<bool> didPushRouteInformation(RouteInformation info) async {
    final set = decodeLink('#${info.uri}');
    if (set != null) _open(set);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF00796B));
    return MaterialApp(
      title: appName,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: scheme,
        fontFamily: appFont,
        appBarTheme: AppBarTheme(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, centerTitle: true),
        // Shown under the app bar, whose colour is the primary one.
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: const Color(0xFFFFB300),
          linearTrackColor: scheme.primaryContainer,
        ),
        cardTheme: const CardThemeData(margin: EdgeInsets.zero),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(64, 48))),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
      ),
      // The address after # may hold a shared set, which is not a route.
      onGenerateInitialRoutes: (_) => [MaterialPageRoute<void>(builder: (_) => const HomeScreen())],
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
    );
  }
}
