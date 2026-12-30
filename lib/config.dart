/// The display name lives here (and in web/index.html and web/manifest.json),
/// so that changing it is a small edit.
const appName = 'ذاكِر';
const appTagline = 'حوّل دروسك إلى أسئلة وبطاقات';

/// Who made the app, shown in «عن التطبيق».
const developerName = 'Yamen Hejazi';
const developerEmail = 'yhejazi2013@gmail.com';
const developerWhatsApp = '+972599306797';

/// The bundled font. Text drawn straight on a canvas must name it, because it does not inherit the theme.
const appFont = 'IBMPlexSansArabic';

/// The server that makes lessons directly (worker/), given at build time.
/// Without it only the free way through an assistant is offered.
const apiUrl = String.fromEnvironment('API_URL');
