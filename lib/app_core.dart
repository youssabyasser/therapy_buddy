// =============================================================================
// TherapyBuddy — app_core.dart
// Design tokens, localization, theme, security/math/date helpers and all data models.
// (Verbatim split of the original single-file lib/main.dart.)
// =============================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'app_services.dart';
import 'main.dart';

/// Admin identity. ONLY this account may approve therapists (therapistInvites) and sees the
/// "Manage Approved Therapists" card. Keep it identical to the e-mail in firestore.rules.
const String kAdminEmail = 'youssabyasser3@gmail.com';

// =============================================================================
// SECURITY HELPERS: input sanitising, rate limits, friendly errors
// =============================================================================

/// Minimum gap between two AI calls (chat / voice coach) and between two session writes.
const Duration kAiCooldown = Duration(milliseconds: 2500);
const Duration kSessionWriteGap = Duration(seconds: 10);
const int kMaxChatLen = 2000;
const int kMaxNoteLen = 1000;

/// Strips HTML/script tags, control characters and invisible direction overrides,
/// normalises whitespace and enforces [maxLen]. Set [keepNewlines] for multi-line text
/// (chat messages that may contain code); otherwise all whitespace collapses to one space.
String sanitizeInput(String raw, {int maxLen = 1000, bool keepNewlines = false}) {
  String t = raw
      .replaceAll(RegExp(r'<script[\s\S]*?</script\s*>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style\s*>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<\/?[a-zA-Z!][^>]*>'), ' ')
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F]'), '')
      .replaceAll(RegExp(r'[\u202A-\u202E\u2066-\u2069]'), '');
  if (keepNewlines) {
    t = t
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[ \t\u00A0]+'), ' ')
        .replaceAll(RegExp(r' ?\n ?'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  } else {
    t = t.replaceAll(RegExp(r'\s+'), ' ');
  }
  t = t.trim();
  if (maxLen > 0 && t.runes.length > maxLen) {
    t = String.fromCharCodes(t.runes.take(maxLen)).trim();
  }
  return t;
}

/// Thrown by client-side cooldowns (never shown raw: [friendlyError] returns [message]).
class RateLimitException implements Exception {
  RateLimitException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Logs the technical details with debugPrint and returns a short, clean bilingual message
/// that is safe to show to a user (no stack traces, no Firestore / HTTP internals).
String friendlyError(Object? e, {String where = ''}) {
  debugPrint('[TherapyBuddy]${where.isEmpty ? '' : ' $where'}: $e');
  if (e is RateLimitException) return e.message;
  final String code = e is FirebaseException ? e.code.toLowerCase() : '';
  final String low = e.toString().toLowerCase();
  if (code == 'permission-denied' || low.contains('permission-denied') || low.contains('insufficient permissions')) {
    return trG('You do not have permission to do that.', 'ليس لديك صلاحية للقيام بذلك.');
  }
  if (e is GeminiException) {
    if (low.contains('http 401') || low.contains('http 403')) {
      return trG('The AI service is not available right now.', 'خدمة الذكاء الاصطناعي غير متاحة حالياً.');
    }
    if (low.contains('http 429')) {
      return trG('The AI service is busy. Please wait a moment and try again.',
          'خدمة الذكاء الاصطناعي مشغولة. انتظر قليلاً ثم حاول مرة أخرى.');
    }
    return trG('The AI could not answer right now. Please try again.', 'تعذّر على الذكاء الاصطناعي الرد الآن. حاول مرة أخرى.');
  }
  if (e is TimeoutException ||
      code == 'unavailable' ||
      code == 'deadline-exceeded' ||
      low.contains('socketexception') ||
      low.contains('failed to fetch') ||
      low.contains('clientexception') ||
      low.contains('network') ||
      low.contains('timeout')) {
    return trG('Connection problem. Check your internet and try again.', 'مشكلة في الاتصال. تحقق من الإنترنت وحاول مرة أخرى.');
  }
  return trG('Something went wrong. Please try again.', 'حدث خطأ ما. حاول مرة أخرى.');
}

// =============================================================================
// DESIGN TOKENS
// =============================================================================

const Color kNavy = Color(0xFF0B3D91);
const Color kPrimary = Color(0xFF1565C0);
const Color kBlue = Color(0xFF1E88E5);
const Color kSky = Color(0xFF90CAF9);
Color kIce = const Color(0xFFEAF3FE);
Color kBgTop = const Color(0xFFE3EFFC);
Color kBgBottom = const Color(0xFFC6DCF5);
Color kBorder = const Color(0xFFD3E3F6);
Color kInk = const Color(0xFF0F1E36);
Color kMuted = const Color(0xFF5A6B85);
const Color kGreen = Color(0xFF16A34A);
const Color kGreenBright = Color(0xFF22C55E);
const Color kRed = Color(0xFFDC2626);
const Color kRedBright = Color(0xFFEF4444);
const Color kAmber = Color(0xFFF59E0B);
const Color kAmberText = Color(0xFFB45309);
const Color kOrange = Color(0xFFEA580C);
const Color kCyan = Color(0xFF22D3EE);
const Color kViolet = Color(0xFF7C3AED);
const Color kViewport = Color(0xFF0A1424);

const Widget kGap = SizedBox(height: 20);


// ---- runtime UI state shared by all widgets (kept in sync by AppState) ----
bool kDark = false;
bool kArabic = false;

Color kPanelBg = Colors.white;
Color kBarBg = const Color(0xFF0B3D91);
Color kAccent = const Color(0xFF0B3D91);
Color kSoft = const Color(0xFFF7FAFF);
Color kSoftRed = const Color(0xFFFFEBEE);
Color kSoftAmber = const Color(0xFFFFF7E6);
Color kSoftGreen = const Color(0xFFECFDF3);

/// Switches every dynamic colour token between the light theme and the
/// high-contrast black & white dark theme.
void applyPalette(bool dark) {
  kDark = dark;
  if (dark) {
    kBgTop = const Color(0xFF0A0A0A);
    kBgBottom = const Color(0xFF0A0A0A);
    kBorder = const Color(0xFF2E2E2E);
    kInk = const Color(0xFFFFFFFF);
    kMuted = const Color(0xFFA3A3A3);
    kIce = const Color(0xFF1F1F1F);
    kPanelBg = const Color(0xFF161616);
    kBarBg = const Color(0xFF161616);
    kAccent = const Color(0xFFFFFFFF);
    kSoft = const Color(0xFF1F1F1F);
    kSoftRed = const Color(0xFF241313);
    kSoftAmber = const Color(0xFF241D0E);
    kSoftGreen = const Color(0xFF0F2016);
  } else {
    kBgTop = const Color(0xFFE3EFFC);
    kBgBottom = const Color(0xFFC6DCF5);
    kBorder = const Color(0xFFD3E3F6);
    kInk = const Color(0xFF0F1E36);
    kMuted = const Color(0xFF5A6B85);
    kIce = const Color(0xFFEAF3FE);
    kPanelBg = Colors.white;
    kBarBg = const Color(0xFF0B3D91);
    kAccent = const Color(0xFF0B3D91);
    kSoft = const Color(0xFFF7FAFF);
    kSoftRed = const Color(0xFFFFEBEE);
    kSoftAmber = const Color(0xFFFFF7E6);
    kSoftGreen = const Color(0xFFECFDF3);
  }
}

// ---- bilingual helpers (EN / عربي) ----
/// Translates a UI string through the Arabic dictionary (identity in English mode).
String tx(String en) => kArabic ? (kAr[en] ?? en) : en;

/// Like [tx] for templates with {0}, {1}… placeholders.
String txf(String en, List<Object?> args) {
  String s = tx(en);
  for (int i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Inline bilingual string without touching the dictionary.
String trG(String en, String ar) => kArabic ? ar : en;

/// Context-aware bilingual helper: `tr(context, 'Hello', 'مرحبا')`.
String tr(BuildContext context, String en, String ar) => AppScope.of(context).isArabic ? ar : en;

const List<String> kWeekdaysAr = <String>['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
const List<String> kMonthsAr = <String>[
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

List<String> get kWd => kArabic ? kWeekdaysAr : kWeekdays;
List<String> get kMo => kArabic ? kMonthsAr : kMonths;

/// Localised exercise name for a stored (English) exercise name.
String exNameL(String name) {
  final ExerciseDef e = exerciseByName(name);
  return e.name == name ? e.nameL : name;
}

const Map<String, String> kAr = <String, String>{
  'Loading TherapyBuddy…': 'جارٍ تحميل ثيرابي بادي…',
  'Could not load your profile.\n{0}': 'تعذّر تحميل ملفك الشخصي.\n{0}',
  'Setting up your account…': 'جارٍ إعداد حسابك…',
  'Sign out': 'تسجيل الخروج',
  'Please enter your full name.': 'من فضلك أدخل اسمك الكامل.',
  'Please enter a valid email address.': 'من فضلك أدخل بريداً إلكترونياً صحيحاً.',
  'Password must be at least 6 characters.': 'يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.',
  'Could not save your profile ({0}). Please try registering again.': 'تعذّر حفظ ملفك الشخصي ({0}). حاول التسجيل مرة أخرى.',
  'Something went wrong: {0}': 'حدث خطأ ما: {0}',
  'Enter your email above first, then tap “Forgot password?”.': 'أدخل بريدك الإلكتروني أعلاه أولاً ثم اضغط «نسيت كلمة المرور؟».',
  'Password-reset email sent to {0}.': 'تم إرسال رسالة إعادة تعيين كلمة المرور إلى {0}.',
  'Accessible AI Rehab & Progress Tracker': 'مدرّب التأهيل الذكي وتتبّع التقدم',
  'Log in': 'تسجيل الدخول',
  'Create account': 'إنشاء حساب',
  'Welcome back 👋': 'أهلاً بعودتك 👋',
  'Create your account': 'أنشئ حسابك',
  'Log in to continue your recovery programme.': 'سجّل الدخول لمتابعة برنامج تعافيك.',
  'Choose your role to get the right portal.': 'اختر دورك للوصول إلى البوابة المناسبة.',
  'Full name': 'الاسم الكامل',
  'Email': 'البريد الإلكتروني',
  'Password': 'كلمة المرور',
  'Show password': 'إظهار كلمة المرور',
  'Hide password': 'إخفاء كلمة المرور',
  'I am a…': 'أنا…',
  'Forgot password?': 'نسيت كلمة المرور؟',
  'Please wait…': 'من فضلك انتظر…',
  'AI Coach': 'المدرب الذكي',
  'Progress & Booking': 'التقدم والحجز',
  'Rehab Chat': 'المساعد الطبي',
  'Senior Mode: ON (tap to turn off)': 'وضع كبار السن: يعمل (اضغط للإيقاف)',
  'Turn on Senior-Friendly Mode': 'تشغيل وضع كبار السن',
  'Senior Mode: ON': 'وضع كبار السن: يعمل',
  'Senior Mode: OFF': 'وضع كبار السن: متوقف',
  'Log out ({0})': 'تسجيل الخروج ({0})',
  'Logout': 'خروج',
  'Doctor Dashboard · {0}': 'لوحة الطبيب · {0}',
  'Patient Portal · {0}': 'بوابة المريض · {0}',
  'Daily streak — grows each time you save a session': 'السلسلة اليومية — تزيد كل مرة تحفظ فيها جلسة',
  '🔥 Streak: {0} Days': '🔥 السلسلة: {0} أيام',
  '🎉 New Badge Unlocked!': '🎉 تم فتح شارة جديدة!',
  'Awesome!': 'رائع!',
  'Hi {0}! Pick an exercise and press Start Set — I will coach your form in real time with your webcam.': 'أهلاً {0}! اختر تمريناً واضغط «ابدأ التمرين» — سأتابع أداءك لحظة بلحظة بكاميرا الويب.',
  'Let\'s begin {0}. {1} Target: {2}°. Allow camera access if asked.': 'هيا نبدأ {0}. {1} الهدف: {2}°. اسمح بالوصول للكاميرا إذا طُلب منك.',
  'Resuming your set — rep {0} of {1}.': 'نستأنف مجموعتك — التكرار {0} من {1}.',
  'Camera unavailable. {0}': 'الكاميرا غير متاحة. {0}',
  'Camera is live. Stand 2–3 metres back so your whole body is visible, then start moving.': 'الكاميرا تعمل. قف على بعد 2–3 أمتار ليظهر جسمك كاملاً ثم ابدأ الحركة.',
  'Paused. Take a breath — press Resume Set when you are ready.': 'تم الإيقاف المؤقت. خذ نفساً — اضغط «استئناف التمرين» عندما تكون جاهزاً.',
  'Set reset. Ready when you are.': 'تمت إعادة ضبط المجموعة. جاهز عندما تكون جاهزاً.',
  'I can\'t see you — step back so your whole body is in the frame and face the camera side-on or front-on.': 'لا أراك — ابتعد قليلاً ليظهر جسمك كاملاً في الإطار وواجه الكاميرا من الجانب أو من الأمام.',
  'Hold complete. Now return slowly.': 'اكتمل الثبات. الآن عد ببطء.',
  'That movement was too small to count — move through at least half the range.': 'الحركة كانت صغيرة جداً ولم تُحتسب — تحرّك على الأقل نصف المدى.',
  'Slow down — control the movement.': 'أبطئ — تحكّم في الحركة.',
  'Hold the position for the full 2 seconds.': 'ثبّت الوضع لمدة ثانيتين كاملتين.',
  'Hold the position for the full 2 seconds to count this rep as optimal.': 'ثبّت الوضع ثانيتين كاملتين ليُحتسب هذا التكرار مثالياً.',
  'Rep {0}': 'التكرار {0}',
  'right on your {0}° target': 'على هدفك تماماً ({0}°)',
  '{0}° short of your {1}° target': 'أقل من هدفك ({1}°) بمقدار {0}°',
  '{0}° past your {1}° target': 'أعلى من هدفك ({1}°) بمقدار {0}°',
  'Excellent work.': 'عمل ممتاز.',
  'Solid effort — aim for steadier two-second holds next set.': 'مجهود جيد — حاول ثباتاً أكثر استقراراً لثانيتين في المجموعة القادمة.',
  'Keep going — slow, controlled reps with a two-second hold will build your range.': 'استمر — التكرارات البطيئة المتحكَّم بها مع ثبات ثانيتين ستحسّن مدى حركتك.',
  'Set complete, {0}! {1} of {2} reps were good. Your average peak angle was {3}°, {4}. {5} Rest timer started — rate your pain below, then save your session.': 'اكتملت المجموعة يا {0}! {1} من {2} تكرارات كانت جيدة. متوسط أقصى زاوية لك {3}°، {4}. {5} بدأ مؤقت الراحة — قيّم ألمك بالأسفل ثم احفظ جلستك.',
  '{0} selected. Target {1}°. {2}': 'تم اختيار {0}. الهدف {1}°. {2}',
  'You are already on the gentlest option for this joint. Rest now, and tell your therapist if the pain continues.': 'أنت بالفعل على أخف خيار لهذا المفصل. استرح الآن وأخبر معالجك إذا استمر الألم.',
  'Okay, I switched you to {0}, a gentler option with a {1}° target.': 'حسناً، نقلتك إلى {0}، وهو خيار أخف بهدف {1}°.',
  'Okay. After you save this session I will switch you to {0}, a gentler option.': 'حسناً. بعد حفظ هذه الجلسة سأنقلك إلى {0}، وهو خيار أخف.',
  'Speech recognition is not available in this browser — use Chrome or Edge.': 'التعرف على الصوت غير متاح في هذا المتصفح — استخدم كروم أو إيدج.',
  'Rest complete — you are ready for your next set!': 'انتهت الراحة — أنت جاهز للمجموعة التالية!',
  'Complete at least one rep with the AI Camera Coach (press Start Set) before saving.': 'أكمل تكراراً واحداً على الأقل مع المدرب الذكي بالكاميرا (اضغط «ابدأ التمرين») قبل الحفظ.',
  'Session saved. Your streak is now {0} days — fantastic consistency!': 'تم حفظ الجلسة. سلسلتك الآن {0} أيام — التزام رائع!',
  'Switched to a gentler exercise: {0}.': 'تم التحويل إلى تمرين أخف: {0}.',
  'Session saved with a RED FLAG — your therapist has been alerted ({0}/10 pain).': 'تم حفظ الجلسة مع إنذار أحمر — تم تنبيه معالجك (الألم {0}/10).',
  'Session saved! 🔥 Streak: {0} days': 'تم حفظ الجلسة! 🔥 السلسلة: {0} أيام',
  'Could not save your session: {0}': 'تعذّر حفظ جلستك: {0}',
  'Prescribed by Therapist': 'بوصفة المعالج',
  'Good morning': 'صباح الخير',
  'Good afternoon': 'مساء الخير',
  'Good evening': 'مساء الخير',
  'Smart Reminders · {0} — three short sessions keep recovery on track.': 'تذكيرات ذكية · {0} — ثلاث جلسات قصيرة تُبقي تعافيك على المسار.',
  'Muted': 'صامت',
  'Next · in {0}h {1}m': 'التالي · بعد {0}س {1}د',
  'Earlier today': 'مبكراً اليوم',
  'Upcoming': 'قادم',
  'Unmute reminder': 'إلغاء كتم التذكير',
  'Mute reminder': 'كتم التذكير',
  'Rest Timer': 'مؤقت الراحة',
  '{0}s': '{0}ث',
  'Pause': 'إيقاف مؤقت',
  'Start Rest': 'ابدأ الراحة',
  'Reset': 'إعادة ضبط',
  'Medical Exercise Library': 'مكتبة التمارين العلاجية',
  'Target: {0}°': 'الهدف: {0}°',
  '{0} · tolerance ±{1}°': '{0} · هامش ±{1}°',
  '📷 Starting camera…': '📷 جارٍ تشغيل الكاميرا…',
  '👤 Step into frame': '👤 ادخل إلى الإطار',
  '⏳ Tracking…': '⏳ جارٍ التتبع…',
  '🟢 Optimal Posture': '🟢 وضعية مثالية',
  '🔴 Adjust Posture': '🔴 عدّل وضعيتك',
  '⚪ Ready — press Start Set': '⚪ جاهز — اضغط «ابدأ التمرين»',
  '✓ Held — return slowly': '✓ تم الثبات — عد ببطء',
  'Hold: {0}s...': 'ثبّت: {0}ث...',
  'AI Camera Coach': 'المدرب الذكي بالكاميرا',
  '● LIVE': '● مباشر',
  '■ STANDBY': '■ استعداد',
  'Starting camera… allow access if your browser asks': 'جارٍ تشغيل الكاميرا… اسمح بالوصول إذا طلب المتصفح ذلك',
  'No person detected — stand 2–3 m back with your whole body in frame': 'لم يتم رصد شخص — قف على بعد 2–3 م ليظهر جسمك كاملاً في الإطار',
  '● REC · MediaPipe Pose': '● تسجيل · MediaPipe Pose',
  'MediaPipe Pose · Standby': 'MediaPipe Pose · استعداد',
  'Side: {0}': 'الجانب: {0}',
  'Left': 'يسار',
  'Right': 'يمين',
  'Too close — step back 1–2 m so your whole body fits in the frame.': 'قريب جداً — ابتعد 1–2 م ليظهر جسمك كاملاً في الإطار.',
  'Low light — turn on a light in front of you or face a window so I can track you.': 'الإضاءة ضعيفة — شغّل ضوءاً أمامك أو واجه نافذة لأتمكن من تتبعك.',
  'Target {0}° ±{1}°': 'الهدف {0}° ±{1}°',
  'REPS': 'التكرارات',
  'Optimal: {0}': 'المثالي: {0}',
  'Live feed: pose is analysed in your browser with MediaPipe. Stand 2–3 m from the camera with your whole body visible; reps are counted automatically each time you return to the starting position.': 'البث المباشر: يتم تحليل وضعيتك داخل المتصفح باستخدام MediaPipe. قف على بعد 2–3 م من الكاميرا ليظهر جسمك كاملاً؛ تُحتسب التكرارات تلقائياً كلما عدت إلى وضع البداية.',
  'Live angle': 'الزاوية الحالية',
  'Target': 'الهدف',
  'Last peak': 'آخر ذروة',
  'Form accuracy': 'دقة الأداء',
  'Pause Set': 'إيقاف مؤقت',
  'Resume Set': 'استئناف التمرين',
  'Start Set': 'ابدأ التمرين',
  'Reset Set': 'إعادة ضبط',
  'Voice Coach': 'المدرب الصوتي',
  'Listening… tap to stop': 'أستمع… اضغط للإيقاف',
  'Talk to Coach': 'تحدث مع المدرب',
  'Voice coach is on.': 'المدرب الصوتي يعمل.',
  'Coach On': 'المدرب يعمل',
  'COACH SAYS · SPOKEN + LIVE CAPTIONS': 'المدرب يقول · صوت + ترجمة مباشرة',
  'COACH MUTED': 'المدرب صامت',
  'Tap “Muted” to turn live coaching back on.': 'اضغط «صامت» لإعادة تشغيل التدريب المباشر.',
  'Listening… say “start”, “pause”, “reset”, “pain 5” or ask a question.': 'أستمع… قل «ابدأ» أو «وقف» أو «عيد» أو «الألم 5» أو اسأل سؤالاً.',
  'You said: “{0}”': 'قلتَ: «{0}»',
  'Recent cues': 'آخر التوجيهات',
  'Your pain is {0}/10 and you are already on the gentlest option for this joint. Consider resting now.': 'ألمك {0}/10 وأنت بالفعل على أخف خيار لهذا المفصل. فكّر في الراحة الآن.',
  'Your pain is {0}/10 — want to ease off? I can switch you to a gentler exercise: {1} (target {2}°).': 'ألمك {0}/10 — هل تريد التخفيف؟ يمكنني نقلك إلى تمرين أخف: {1} (الهدف {2}°).',
  'One tap, or say “yes” / “آه”, or nod your head to confirm.': 'اضغط مرة واحدة، أو قل «نعم» / «آه»، أو أومئ برأسك للتأكيد.',
  'Rest now': 'استرح الآن',
  'Yes, reduce intensity': 'نعم، خفّف الشدة',
  'Not now': 'ليس الآن',
  'No reps recorded yet — complete a set with the AI Camera Coach first.': 'لم تُسجَّل تكرارات بعد — أكمل مجموعة مع المدرب الذكي بالكاميرا أولاً.',
  'This set: {0} reps · {1} optimal · avg peak {2}° (target {3}°)': 'هذه المجموعة: {0} تكرارات · {1} مثالية · متوسط الذروة {2}° (الهدف {3}°)',
  'Post-Exercise Pain Scale': 'مقياس الألم بعد التمرين',
  'How intense is your pain right now?': 'ما شدة ألمك الآن؟',
  '1 · No pain': '1 · لا ألم',
  '5 · Moderate': '5 · متوسط',
  '10 · Worst': '10 · الأشد',
  'Queued: after you save this session you will switch to {0}.': 'في الانتظار: بعد حفظ هذه الجلسة ستنتقل إلى {0}.',
  'Symptoms (tap all that apply)': 'الأعراض (اضغط على كل ما ينطبق)',
  '⚠️ RED FLAG ALERT: Severe pain detected! Saving this session sends an urgent alert to your therapist.': '⚠️ إنذار أحمر: تم رصد ألم شديد! حفظ هذه الجلسة يرسل تنبيهاً عاجلاً إلى معالجك.',
  'Stop the exercise and rest. If you also have chest pain, sudden numbness, calf swelling or breathing difficulty, call emergency services immediately.': 'أوقف التمرين واسترح. وإذا شعرت أيضاً بألم في الصدر أو تنميل مفاجئ أو تورم في الساق أو صعوبة في التنفس فاتصل بالإسعاف فوراً.',
  '🚨 The alert is delivered in real time the moment you press “Save Session”.': '🚨 يصل التنبيه فوراً لحظة الضغط على «حفظ الجلسة».',
  'Saving…': 'جارٍ الحفظ…',
  'Save Session': 'حفظ الجلسة',
  'Post-Session Difficulty': 'مستوى صعوبة الجلسة',
  'Too Easy': 'سهلة جداً',
  'Just Right': 'مناسبة',
  'Too Hard': 'صعبة جداً',
  'Your next session plan is adjusted automatically based on your pain and difficulty ratings.': 'يتم تعديل خطة جلستك القادمة تلقائياً بناءً على تقييمك للألم والصعوبة.',
  'Go a little further': 'ارفع شوية كمان',
  'One...': 'واحد...',
  'Two...': 'اتنين...',
  'Saving adds +1 to your 🔥 streak (currently {0}), checks for new reward badges and syncs your data to the cloud.': 'الحفظ يضيف +1 إلى 🔥 سلسلتك (حالياً {0})، ويتحقق من شارات المكافآت الجديدة ويزامن بياناتك مع السحابة.',
  'That slot was just taken — please choose another time.': 'تم حجز هذا الموعد للتو — اختر وقتاً آخر.',
  'Booked {0} at {1} — sent to your therapist\'s schedule.': 'تم الحجز {0} الساعة {1} — وأُرسل إلى جدول معالجك.',
  'Could not book the appointment: {0}': 'تعذّر حجز الموعد: {0}',
  'Baseline vs. Current ROM': 'مدى الحركة: البداية مقابل الحالي',
  'Save a session to see how far your range of motion has improved since your very first one.': 'احفظ جلسة لترى مقدار تحسّن مدى حركتك منذ أول جلسة لك.',
  'ROM % = average peak angle as a share of the target. Baseline = first-ever session for that joint.': 'نسبة المدى % = متوسط أقصى زاوية كنسبة من الهدف. البداية = أول جلسة للمفصل.',
  'Only one session so far — keep training to see your gain.': 'جلسة واحدة فقط حتى الآن — واصل التدرب لترى تحسّنك.',
  '{0}{1}% vs. your baseline · {2} sessions': '{0}{1}% مقارنة ببدايتك · {2} جلسات',
  'My Recovery Snapshot': 'ملخص تعافيّ',
  'Day streak': 'أيام متتالية',
  'Sessions logged': 'الجلسات المسجلة',
  'Optimal-form reps': 'تكرارات بأداء مثالي',
  'Badges unlocked': 'الشارات المفتوحة',
  'Achievement Badges': 'شارات الإنجاز',
  'UNLOCKED': 'مفتوحة',
  'LOCKED': 'مقفلة',
  'Weekly Range of Motion': 'مدى الحركة الأسبوعي',
  'Last 7 days': 'آخر 7 أيام',
  'No data yet': 'لا بيانات بعد',
  'Best {0}% of {1}°': 'الأفضل {0}% من {1}°',
  'No session': 'لا جلسة',
  '{0}% of target': '{0}% من الهدف',
  'Today': 'اليوم',
  'Yesterday': 'أمس',
  'Tomorrow': 'غداً',
  'Book a Clinic Appointment': 'احجز موعداً في العيادة',
  'Synced live with your therapist\'s schedule · clinic closed on Fridays.': 'متزامن مباشرة مع جدول معالجك · العيادة مغلقة أيام الجمعة.',
  '1 · Choose a day': '1 · اختر يوماً',
  '2 · Choose a time': '2 · اختر وقتاً',
  '{0} · Booked': '{0} · محجوز',
  '3 · Visit type': '3 · نوع الزيارة',
  'Booking…': 'جارٍ الحجز…',
  'Select a time slot to book': 'اختر موعداً للحجز',
  'Book {0} · {1}': 'احجز {0} · {1}',
  'My Upcoming Appointments': 'مواعيدي القادمة',
  'No appointments booked yet. Book a follow-up above to unlock the 📅 Planner badge.': 'لا مواعيد محجوزة بعد. احجز متابعة بالأعلى لفتح شارة 📅 المخطِّط.',
  '{0} with your therapist': '{0} مع معالجك',
  '✔ Confirmed by clinic': '✔ مؤكد من العيادة',
  '⏳ Awaiting clinic confirmation': '⏳ بانتظار تأكيد العيادة',
  'Could not cancel: {0}': 'تعذّر الإلغاء: {0}',
  'Cancel': 'إلغاء',
  'My Recent Sessions': 'جلساتي الأخيرة',
  'No sessions yet — complete a set in the AI Coach tab and press Save Session.': 'لا جلسات بعد — أكمل مجموعة في تبويب المدرب الذكي واضغط «حفظ الجلسة».',
  '{0} {1} · {2} reps · ROM {3}% · {4}% form': '{0} {1} · {2} تكرارات · المدى {3}% · الأداء {4}%',
  'RED FLAG': 'إنذار أحمر',
  'Hello {0}! I\'m your TherapyBuddy rehab assistant. Ask me about your exercises, pain, ice vs heat or appointments — or tap one of the quick questions below.': 'أهلاً {0}! أنا مساعد ثيرابي بادي للتأهيل. اسألني عن تمارينك أو الألم أو الثلج مقابل الحرارة أو المواعيد — أو اضغط على أحد الأسئلة السريعة بالأسفل.',
  'AI Rehab Assistant': 'مساعد التأهيل الذكي',
  'Powered by Groq · GPT-OSS 20B · not a substitute for your clinician': 'يعمل بواسطة Groq · GPT-OSS 20B · لا يغني عن معالجك',
  'Offline guidance mode · add a Groq API key to enable AI answers': 'وضع الإرشاد دون اتصال · أضف مفتاح Groq لتفعيل إجابات الذكاء الاصطناعي',
  'Ask about pain, exercises, ice vs heat, appointments…': 'اسأل عن الألم أو التمارين أو الثلج والحرارة أو المواعيد…',
  'Send': 'إرسال',
  'TherapyBuddy is typing…': 'ثيرابي بادي يكتب…',
  'Summary generated but could not be saved: {0}': 'تم إنشاء الملخص لكن تعذّر حفظه: {0}',
  'Seeded 6 demo sessions for {0}.': 'تمت إضافة 6 جلسات تجريبية لـ {0}.',
  'Could not seed demo history: {0}': 'تعذّر إضافة السجل التجريبي: {0}',
  'Medical report for {0} is ready (PDF).': 'التقرير الطبي لـ {0} جاهز (PDF).',
  'Could not create the PDF: {0}': 'تعذّر إنشاء ملف PDF: {0}',
  'Active patients': 'المرضى النشطون',
  'Sessions (7 days)': 'الجلسات (7 أيام)',
  'Critical red flags': 'إنذارات حمراء حرجة',
  '{0} unacknowledged': '{0} غير مُستلَمة',
  'Avg pain (7 days)': 'متوسط الألم (7 أيام)',
  'Avg ROM (7 days)': 'متوسط المدى (7 أيام)',
  'Upcoming appointments': 'المواعيد القادمة',
  'Clinician Dashboard · live sync · {0}': 'لوحة الأخصائي · مزامنة مباشرة · {0}',
  '🚨 {0} open alert{1}': '🚨 {0} تنبيهات مفتوحة',
  '✔ No open alerts': '✔ لا تنبيهات مفتوحة',
  'Urgent Red-Flag Alerts ({0})': 'تنبيهات الإنذار الأحمر العاجلة ({0})',
  '{0} reported {1}/10 pain during {2} · {3} {4}': '{0} أبلغ عن ألم {1}/10 أثناء {2} · {3} {4}',
  'Could not acknowledge: {0}': 'تعذّر الاستلام: {0}',
  'Acknowledge': 'استلمت',
  '+ {0} more open alerts': '+ {0} تنبيهات مفتوحة أخرى',
  'Recovery Progress Charts': 'رسوم تقدّم التعافي',
  'No patients have registered yet. Patients appear here as soon as they create an account.': 'لم يسجل أي مريض بعد. يظهر المرضى هنا فور إنشاء حساباتهم.',
  '{0} · {1} · {2} session{3} · 🔥 {4}-day streak': '{0} · {1} · {2} جلسات · 🔥 سلسلة {4} أيام',
  'No sessions recorded yet.': 'لا جلسات مسجلة بعد.',
  'ROM (% of target angle, left axis)': 'المدى (% من الزاوية المستهدفة، المحور الأيسر)',
  'Pain score 0–10 (right axis)': 'درجة الألم 0–10 (المحور الأيمن)',
  'Red flag (pain ≥ 8)': 'إنذار أحمر (ألم ≥ 8)',
  'Target ROM': 'المدى المستهدف',
  'AI Clinical Summary': 'الملخص السريري بالذكاء الاصطناعي',
  'Analyzing sessions…': 'جارٍ تحليل الجلسات…',
  'Generate AI Clinical Summary': 'إنشاء الملخص السريري بالذكاء الاصطناعي',
  'Building PDF…': 'جارٍ إنشاء PDF…',
  'Export Medical Report (PDF)': 'تصدير التقرير الطبي (PDF)',
  'Seeding…': 'جارٍ الإضافة…',
  'Seed Demo History': 'إضافة سجل تجريبي',
  'Automated draft generated from logged session data — clinician review required before acting.': 'مسودة آلية من بيانات الجلسات المسجلة — يلزم مراجعة الأخصائي قبل التصرف.',
  'Saved Clinical Notes': 'الملاحظات السريرية المحفوظة',
  'Could not load notes: {0}': 'تعذّر تحميل الملاحظات: {0}',
  'No saved notes yet — generate an AI Clinical Summary and it is stored here automatically.': 'لا ملاحظات محفوظة بعد — أنشئ ملخصاً سريرياً بالذكاء الاصطناعي وسيُحفظ هنا تلقائياً.',
  'Appointment Schedule': 'جدول المواعيد',
  '{0} upcoming': '{0} قادمة',
  'No upcoming appointments.': 'لا مواعيد قادمة.',
  '✔ Confirmed': '✔ مؤكد',
  '⏳ Pending confirmation': '⏳ بانتظار التأكيد',
  'Could not confirm: {0}': 'تعذّر التأكيد: {0}',
  'Confirm': 'تأكيد',
  'Cohort Comparison': 'مقارنة المرضى',
  'Range-of-motion gain vs. pain reduction since each patient\'s first logged session': 'تحسّن مدى الحركة مقابل انخفاض الألم منذ أول جلسة لكل مريض',
  'No patients yet.': 'لا مرضى بعد.',
  'No sessions yet': 'لا جلسات بعد',
  'ROM {0}{1} pts': 'المدى {0}{1} نقطة',
  'Pain −{0}': 'الألم −{0}',
  'Pain ±0': 'الألم ±0',
  'Pain +{0}': 'الألم +{0}',
  'Patient Session Log': 'سجل جلسات المرضى',
  'All sessions ({0})': 'كل الجلسات ({0})',
  'Critical only ({0})': 'الحرجة فقط ({0})',
  'No sessions match this filter.': 'لا جلسات تطابق هذا الفلتر.',
  'CRITICAL RED FLAG': 'إنذار أحمر حرج',
  '{0} · {1} reps ({2} optimal, {3}% form) · ROM {4}% · peak {5}°/{6}°': '{0} · {1} تكرارات ({2} مثالية، الأداء {3}%) · المدى {4}% · الذروة {5}°/{6}°',
  'Pain {0}/10 · {1} · {2} {3}': 'الألم {0}/10 · {1} · {2} {3}',
  'Plan saved for {0} — applied in their AI Coach.': 'تم حفظ الخطة لـ {0} — وتُطبَّق في المدرب الذكي الخاص به.',
  'Could not save the plan: {0}': 'تعذّر حفظ الخطة: {0}',
  'Back to the library default.': 'عادت إلى القيمة الافتراضية للمكتبة.',
  'Could not reset: {0}': 'تعذّرت إعادة الضبط: {0}',
  'Note cleared.': 'تم مسح الملاحظة.',
  'Note sent to the patient.': 'تم إرسال الملاحظة إلى المريض.',
  'Could not send the note: {0}': 'تعذّر إرسال الملاحظة: {0}',
  'Custom Rehab Plan & Therapist Note': 'خطة تأهيل مخصصة وملاحظة المعالج',
  'Therapist Instruction Note': 'ملاحظة توجيهات المعالج',
  'Write an instruction for {0} — it appears as a banner on their AI Coach tab.': 'اكتب توجيهاً لـ {0} — يظهر كشريط أعلى تبويب المدرب الذكي لديه.',
  'Sending…': 'جارٍ الإرسال…',
  'Send Note to Patient': 'إرسال الملاحظة للمريض',
  'Last sent {0}': 'آخر إرسال {0}',
  'Prescribed Target Angle & Reps per Set': 'الزاوية المستهدفة وعدد التكرارات في المجموعة',
  'Saved values replace the library defaults for this patient and are tagged “Prescribed by Therapist”.': 'القيم المحفوظة تحل محل الإعدادات الافتراضية لهذا المريض وتظهر بوسم «بوصفة المعالج».',
  'Default {0}°': 'الافتراضي {0}°',
  'Prescribed': 'موصوف',
  'Target angle': 'الزاوية المستهدفة',
  'Reps per set': 'التكرارات/المجموعة',
  'Apply to patient': 'تطبيق على المريض',
  'Reset to default': 'إعادة للافتراضي',
  'All': 'الكل',
  'Neck': 'الرقبة',
  'Spine': 'العمود الفقري',
  'Shoulder': 'الكتف',
  'Knee': 'الركبة',
  'Hand': 'اليد',
  'Elbow': 'الكوع',
  'Follow-up': 'متابعة',
  'Tele-rehab video': 'تأهيل عن بُعد بالفيديو',
  'Reassessment': 'إعادة تقييم',
  'Stiffness': 'تيبّس',
  'Swelling': 'تورّم',
  'Sharp pain': 'ألم حاد',
  'Numbness / tingling': 'تنميل / وخز',
  'Clicking': 'طقطقة',
  'Muscle fatigue': 'إجهاد عضلي',
  'Instability': 'عدم ثبات',
  'First Step': 'الخطوة الأولى',
  'Save your first rehab session': 'احفظ أول جلسة تأهيل لك',
  'Streak Champion': 'بطل السلسلة',
  'Reach a 5-day training streak': 'حقق سلسلة تدريب 5 أيام',
  'Mobility Hero': 'بطل الحركة',
  'Log 50 reps in the optimal range': 'سجّل 50 تكراراً في المدى المثالي',
  'Perfect Form': 'أداء مثالي',
  'Save a set of 5+ reps with 100% optimal form': 'احفظ مجموعة من 5+ تكرارات بأداء مثالي 100%',
  'Pain Warrior': 'محارب الألم',
  'Complete a session with pain ≤ 3/10': 'أكمل جلسة بألم ≤ 3/10',
  'Planner': 'المخطِّط',
  'Book a follow-up appointment': 'احجز موعد متابعة',
  'Consistency Pro': 'محترف الانتظام',
  'Log 10 sessions in total': 'سجّل 10 جلسات إجمالاً',
  'Morning mobility': 'حركة الصباح',
  'Strength set': 'مجموعة تقوية',
  'Evening stretch': 'إطالة المساء',
  'How often should I do my exercises?': 'كم مرة أمارس تمارين؟',
  'Is pain normal after exercise?': 'هل الألم بعد التمرين طبيعي؟',
  'Should I use ice or heat?': 'هل أستخدم الثلج أم الحرارة؟',
  'How do I know if I\'m overdoing it?': 'كيف أعرف أنني أبالغ في التمرين؟',
  'How should I warm up?': 'كيف أقوم بالإحماء؟',
  'When can I return to sport?': 'متى أعود للرياضة؟',
  'How do I improve my knee bend?': 'كيف أحسّن ثني ركبتي؟',
  'What are red-flag symptoms?': 'ما هي أعراض الخطر؟',
  'Minimal discomfort 🙂': 'انزعاج بسيط 🙂',
  'Mild pain 🙂': 'ألم خفيف 🙂',
  'Moderate pain 😐': 'ألم متوسط 😐',
  'Severe pain 😣': 'ألم شديد 😣',
  'Very severe pain 😫 — red flag': 'ألم شديد جداً 😫 — إنذار أحمر',
  'That email address is not valid.': 'عنوان البريد الإلكتروني غير صحيح.',
  'Incorrect email or password.': 'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
  'An account with this email already exists. Try logging in.': 'يوجد حساب بهذا البريد بالفعل. جرّب تسجيل الدخول.',
  'Password is too weak — use at least 6 characters.': 'كلمة المرور ضعيفة — استخدم 6 أحرف على الأقل.',
  'This account has been disabled.': 'تم تعطيل هذا الحساب.',
  'Too many attempts. Please wait a moment and try again.': 'محاولات كثيرة. انتظر قليلاً ثم حاول مرة أخرى.',
  'Network error — check your internet connection.': 'خطأ في الشبكة — تحقق من اتصالك بالإنترنت.',
  'Email/password sign-in is not enabled in the Firebase console.': 'تسجيل الدخول بالبريد وكلمة المرور غير مفعّل في Firebase.',
  'Patient': 'مريض',
  'Therapist': 'أخصائي',
  'Exercise, track & book': 'تمرّن، تابع واحجز',
  'Monitor patients': 'تابع المرضى',
  'Baseline': 'البداية',
  'Current': 'الحالي',
  'Switch to Light Mode': 'التبديل إلى الوضع الفاتح',
  'Switch to Dark Mode': 'التبديل إلى الوضع الداكن',
  'Light Mode': 'وضع فاتح',
  'Dark Mode': 'وضع داكن',
};


/// [compact] = phone-sized screen (< 600 px): Senior Mode buttons use tighter horizontal padding so the
/// enlarged text never overflows or clips inside a button.
ThemeData buildTheme(bool senior, {bool dark = false, bool compact = false}) {
  final RoundedRectangleBorder buttonShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final Size minSize = senior ? (compact ? const Size(52, 54) : const Size(64, 58)) : const Size(44, 46);
  final EdgeInsets padding = senior
      ? (compact
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 16)
          : const EdgeInsets.symmetric(horizontal: 26, vertical: 18))
      : (compact
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
          : const EdgeInsets.symmetric(horizontal: 18, vertical: 12));
  final TextStyle buttonText = TextStyle(
    fontSize: senior ? (compact ? 15 : 16) : 14,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
  );

  // Buttons: solid black / white text (light) -> solid white / bold black text (dark).
  final Color btnBg = dark ? Colors.white : Colors.black;
  final Color btnFg = dark ? Colors.black : Colors.white;
  final Color disabledBg = dark ? const Color(0xFF3A3A3A) : const Color(0xFF4B5563);
  final Color disabledFg = dark ? const Color(0xFF8A8A8A) : const Color(0xFFD1D5DB);
  final Color panel = dark ? const Color(0xFF161616) : Colors.white;
  final Color border = dark ? const Color(0xFF2E2E2E) : const Color(0xFFD3E3F6);
  final Color inkColor = dark ? Colors.white : const Color(0xFF0F1E36);

  ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: kPrimary,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: dark ? Colors.white : kPrimary,
    secondary: dark ? Colors.white : kBlue,
    surface: panel,
  );
  if (dark) {
    scheme = scheme.copyWith(
      onPrimary: Colors.black,
      onSurface: Colors.white,
      onSurfaceVariant: const Color(0xFFA3A3A3),
      outline: const Color(0xFF2E2E2E),
      outlineVariant: const Color(0xFF2E2E2E),
    );
  }

  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF0A0A0A) : const Color(0xFFE3EFFC),
    canvasColor: panel,
    cardColor: panel,
    dividerColor: border,
    iconTheme: IconThemeData(size: senior ? 30 : 24, color: dark ? Colors.white : kNavy),
    // ---- ALL buttons: solid black / white text (light) or solid white / black text (dark) ----
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: btnBg,
        foregroundColor: btnFg,
        disabledBackgroundColor: disabledBg,
        disabledForegroundColor: disabledFg,
        minimumSize: minSize,
        padding: padding,
        shape: buttonShape,
        textStyle: buttonText,
        elevation: 2,
        shadowColor: Colors.black54,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: btnBg,
        foregroundColor: btnFg,
        disabledBackgroundColor: disabledBg,
        disabledForegroundColor: disabledFg,
        minimumSize: minSize,
        padding: padding,
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: btnBg,
        foregroundColor: btnFg,
        minimumSize: minSize,
        padding: padding,
        shape: buttonShape,
        textStyle: buttonText,
        side: BorderSide(color: btnBg),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        backgroundColor: btnBg,
        foregroundColor: btnFg,
        minimumSize: minSize,
        padding: padding,
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        backgroundColor: btnBg,
        foregroundColor: btnFg,
        disabledBackgroundColor: disabledBg,
        minimumSize: senior ? const Size(54, 54) : const Size(40, 40),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: btnBg,
      foregroundColor: btnFg,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: panel,
      selectedColor: dark ? Colors.white : kPrimary,
      side: BorderSide(color: border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: EdgeInsets.symmetric(
        horizontal: senior ? 12 : 8,
        vertical: senior ? 10 : 6,
      ),
      labelStyle: TextStyle(color: inkColor, fontWeight: FontWeight.w600),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: senior ? 10 : 6,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: senior ? 15 : 11),
      valueIndicatorColor: dark ? Colors.white : kNavy,
      valueIndicatorTextStyle: TextStyle(color: dark ? Colors.black : Colors.white),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: panel,
      indicatorColor: dark ? const Color(0xFF2E2E2E) : const Color(0xFFCFE3FB),
      height: senior ? 90 : 72,
      elevation: 8,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}


// =============================================================================
// MATH & FORMAT HELPERS
// =============================================================================

const double kPi = 3.141592653589793;

/// Taylor-series sine with range reduction; accurate to < 1e-9 on [-pi, pi].
double tbSin(double x) {
  double v = x % (2 * kPi);
  if (v > kPi) {
    v -= 2 * kPi;
  }
  double term = v;
  double sum = v;
  final double v2 = v * v;
  for (int n = 1; n <= 11; n++) {
    term *= -v2 / ((2 * n) * (2 * n + 1));
    sum += term;
  }
  return sum;
}

double tbCos(double x) => tbSin(x + kPi / 2);

double degToRad(double degrees) => degrees * kPi / 180.0;

/// Vector of [length] pointing at [degrees] (screen coords: 0 = right, 90 = down).
Offset polar(double degrees, double length) {
  final double r = degToRad(degrees);
  return Offset(tbCos(r) * length, tbSin(r) * length);
}

double clampD(double v, double lo, double hi) => v < lo ? lo : (v > hi ? hi : v);

int clampI(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

const List<String> kWeekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> kMonths = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String two(int n) => n.toString().padLeft(2, '0');

String fmtDay(DateTime d) => kArabic
    ? '${kWeekdaysAr[d.weekday - 1]} ${d.day} ${kMonthsAr[d.month - 1]}'
    : '${kWeekdays[d.weekday - 1]} ${d.day} ${kMonths[d.month - 1]}';

String fmtTime(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

String fmtDateTime(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)} ${fmtTime(d)}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Sortable key used for Firestore appointment queries, e.g. "2026-03-07".
String dateKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// A streak is only alive if the last session was today or yesterday; otherwise it is 0.
int effectiveStreakOf(int streakDays, String lastSessionDate, [DateTime? at]) {
  final DateTime now = at ?? DateTime.now();
  final String today = dateKey(now);
  final String yesterday = dateKey(DateTime(now.year, now.month, now.day - 1));
  if (lastSessionDate == today || lastSessionDate == yesterday) return streakDays;
  return 0;
}

String relDay(DateTime d) {
  final int diff = (dateOnly(d).difference(dateOnly(DateTime.now())).inHours / 24).round();
  if (diff == 0) return tx('Today');
  if (diff == -1) return tx('Yesterday');
  if (diff == 1) return tx('Tomorrow');
  return fmtDay(d);
}

/// Next [count] clinic days starting tomorrow (clinic closed on Fridays).
List<DateTime> clinicDays(int count) {
  final List<DateTime> days = <DateTime>[];
  DateTime d = dateOnly(DateTime.now());
  while (days.length < count) {
    d = DateTime(d.year, d.month, d.day + 1);
    if (d.weekday != DateTime.friday) {
      days.add(d);
    }
  }
  return days;
}

Color painColor(int pain) {
  if (pain <= 3) return kGreen;
  if (pain <= 5) return const Color(0xFFD97706);
  if (pain <= 7) return kOrange;
  return kRed;
}

String painDescriptor(int pain) {
  if (pain <= 2) return tx('Minimal discomfort 🙂');
  if (pain <= 4) return tx('Mild pain 🙂');
  if (pain <= 6) return tx('Moderate pain 😐');
  if (pain == 7) return tx('Severe pain 😣');
  return tx('Very severe pain 😫 — red flag');
}

// =============================================================================
// DOMAIN MODELS
// =============================================================================

enum ExerciseKind { knee, shoulder, elbow, spine, neck, hand }

class ExerciseDef {
  const ExerciseDef({
    required this.id,
    required this.name,
    required this.joint,
    required this.measure,
    required this.kind,
    required this.target,
    required this.rest,
    required this.tolerance,
    required this.icon,
    required this.description,
    required this.setupCue,
    required this.goodCue,
    required this.underCue,
    required this.overCue,
    this.origTarget,
  });

  final String id;
  final String name;
  final String joint;
  final String measure;
  final ExerciseKind kind;
  final double target;
  final double rest;
  final double tolerance;
  final IconData icon;
  final String description;
  final String setupCue;
  final String goodCue;
  final String underCue;
  final String overCue;

  /// Library default target when [target] was overridden by a therapist prescription.
  final double? origTarget;
}

const List<ExerciseDef> kExercises = <ExerciseDef>[
  ExerciseDef(
    id: 'neck_tilt',
    name: 'Cervical Lateral Tilt',
    joint: 'Neck',
    measure: 'Cervical side-bend',
    kind: ExerciseKind.neck,
    target: 35,
    rest: 0,
    tolerance: 7,
    icon: Icons.face,
    description:
        'Slow side-bending of the head toward the shoulder with the opposite shoulder kept down. Restores lateral cervical mobility and eases upper-trapezius tension.',
    setupCue: 'Sit or stand tall, face the camera, shoulders relaxed and level.',
    goodCue: 'Nice tilt — shoulders stay level. Hold, then return slowly to centre.',
    underCue: 'Tilt a little further — ear toward your shoulder, aiming for 35°.',
    overCue: 'Too far — stop at 35° and keep your shoulder down.',
  ),
  ExerciseDef(
    id: 'neck_stretch',
    name: 'Deep Neck Stretch',
    joint: 'Neck',
    measure: 'Cervical side-bend (deep)',
    kind: ExerciseKind.neck,
    target: 45,
    rest: 0,
    tolerance: 7,
    icon: Icons.face,
    description:
        'A deeper, controlled lateral cervical stretch for the upper trapezius and scalenes once gentle tilts feel comfortable.',
    setupCue: 'Sit tall facing the camera, hold the edge of the chair with the opposite hand to keep the shoulder down.',
    goodCue: 'Good deep stretch — breathe slowly while you hold.',
    underCue: 'Ease a little deeper — aim for 45° without forcing it.',
    overCue: 'Too deep — back off to 45° and never push into pain.',
  ),
  ExerciseDef(
    id: 'neck_align',
    name: 'Cervical Alignment Hold',
    joint: 'Neck',
    measure: 'Cervical alignment tilt',
    kind: ExerciseKind.neck,
    target: 15,
    rest: 0,
    tolerance: 5,
    icon: Icons.face,
    description:
        'Small, precise head-position control to retrain neutral cervical alignment and deep neck flexor endurance.',
    setupCue: 'Stand against a wall or sit tall, chin gently tucked, eyes level, facing the camera.',
    goodCue: 'Excellent control — head stays aligned. Hold steady.',
    underCue: 'Tilt just a little further — the target is 15°.',
    overCue: 'That is past the target — keep the movement small and precise (15°).',
  ),
  ExerciseDef(
    id: 'spine_gentle',
    name: 'Gentle Lumbar Tilt',
    joint: 'Spine',
    measure: 'Hip–trunk angle (gentle)',
    kind: ExerciseKind.spine,
    target: 175,
    rest: 155,
    tolerance: 6,
    icon: Icons.self_improvement,
    description:
        'A small pelvic and lumbar tilt from a slight forward lean to upright. Ideal for early rehab or flare-ups of low-back stiffness.',
    setupCue: 'Stand side-on to the camera, hands on hips, a slight forward lean to start.',
    goodCue: 'Smooth gentle tilt — now hold tall and tighten your core.',
    underCue: 'Stand a little taller — open the hips toward 175°.',
    overCue: 'Avoid arching backwards — stop at neutral (175°).',
  ),
  ExerciseDef(
    id: 'spine',
    name: 'Standing Lumbar Extension',
    joint: 'Spine',
    measure: 'Hip–trunk extension',
    kind: ExerciseKind.spine,
    target: 175,
    rest: 130,
    tolerance: 7,
    icon: Icons.self_improvement,
    description:
        'Standing hinge-to-upright extension that restores neutral spinal alignment and trunk control.',
    setupCue: 'Hands on hips, soft knees, hinge forward slowly from the hips.',
    goodCue: 'Neutral spine achieved — squeeze your glutes and stand tall.',
    underCue: 'Come up taller — open the hips fully to reach 175°.',
    overCue: 'Avoid arching backwards — stop at neutral (175°).',
  ),
  ExerciseDef(
    id: 'spine_hinge',
    name: 'Deep Hip & Lumbar Hinge',
    joint: 'Spine',
    measure: 'Hip–trunk extension (deep hinge)',
    kind: ExerciseKind.spine,
    target: 175,
    rest: 110,
    tolerance: 8,
    icon: Icons.self_improvement,
    description:
        'A deep hip hinge to upright. Builds posterior-chain strength and lumbar control through a larger range.',
    setupCue: 'Feet hip-width, soft knees, push the hips back and keep a long, flat spine as you hinge.',
    goodCue: 'Strong hinge — drive the hips forward and stand tall.',
    underCue: 'Drive the hips through — stand fully upright to 175°.',
    overCue: 'Do not lean back past neutral — finish at 175°.',
  ),
  ExerciseDef(
    id: 'shoulder_early',
    name: 'Early Rehab Shoulder Abduction',
    joint: 'Shoulder',
    measure: 'Shoulder abduction (early range)',
    kind: ExerciseKind.shoulder,
    target: 60,
    rest: 0,
    tolerance: 8,
    icon: Icons.accessibility_new,
    description:
        'Gentle arm raise out to the side to shoulder-blade level. Protects healing tissue while restoring early range of motion.',
    setupCue: 'Stand tall facing the camera, thumb up, shoulders relaxed away from your ears.',
    goodCue: 'Good controlled lift — shoulder blade stays down. Lower slowly.',
    underCue: 'Lift a little higher — aim for 60°.',
    overCue: 'Stop at 60° for now — no shrugging.',
  ),
  ExerciseDef(
    id: 'shoulder',
    name: 'Full Shoulder Abduction',
    joint: 'Shoulder',
    measure: 'Shoulder abduction',
    kind: ExerciseKind.shoulder,
    target: 120,
    rest: 0,
    tolerance: 10,
    icon: Icons.accessibility_new,
    description:
        'Raise the arm out to the side with the thumb pointing up while keeping the shoulder blade set. Restores overhead reach.',
    setupCue: 'Stand tall, thumb up, shoulders relaxed away from your ears.',
    goodCue: 'Excellent lift — shoulder blade stays down. Lower slowly over three seconds.',
    underCue: 'Lift a little higher — your target is 120°.',
    overCue: 'Too high — avoid shrugging and stop at 120°.',
  ),
  ExerciseDef(
    id: 'knee_quarter',
    name: 'Quarter Squat (Early Knee Rehab)',
    joint: 'Knee',
    measure: 'Knee flexion (quarter squat)',
    kind: ExerciseKind.knee,
    target: 45,
    rest: 0,
    tolerance: 8,
    icon: Icons.airline_seat_legroom_extra,
    description:
        'A shallow, supported squat that loads the quadriceps gently while protecting the knee joint in early rehabilitation.',
    setupCue: 'Feet hip-width apart, hold a counter for balance, weight through your heels.',
    goodCue: 'Nice shallow squat — knees tracking over toes. Rise slowly.',
    underCue: 'Bend the knees a little more — aim for 45°.',
    overCue: 'That is deeper than needed — stay at about 45°.',
  ),
  ExerciseDef(
    id: 'knee',
    name: 'Standard Knee Squat / Flexion',
    joint: 'Knee',
    measure: 'Knee flexion',
    kind: ExerciseKind.knee,
    target: 90,
    rest: 0,
    tolerance: 10,
    icon: Icons.airline_seat_legroom_extra,
    description:
        'Supported squat with knees tracking over the second toe. Builds quadriceps strength and restores knee flexion range.',
    setupCue: 'Feet hip-width apart, chest up, weight through your heels.',
    goodCue: 'Great depth — knees tracking over toes. Hold for one second, then rise slowly.',
    underCue: 'Sit back a little deeper — aim for 90° at the knee.',
    overCue: 'Too deep — stop at 90° and control the descent.',
  ),
  ExerciseDef(
    id: 'elbow_mid',
    name: 'Mid-Range Elbow Flexion',
    joint: 'Elbow',
    measure: 'Elbow flexion (mid-range)',
    kind: ExerciseKind.elbow,
    target: 90,
    rest: 0,
    tolerance: 8,
    icon: Icons.fitness_center,
    description:
        'A controlled curl to a right angle with the upper arm fixed at your side. A comfortable mid-range step for early elbow rehab.',
    setupCue: 'Upper arm tucked to your side, palm facing up.',
    goodCue: 'Smooth curl to 90° — lower slowly and straighten.',
    underCue: 'Bend a little further — bring the forearm up to a right angle (90°).',
    overCue: 'Ease off — stop at 90° and keep the upper arm still.',
  ),
  ExerciseDef(
    id: 'elbow',
    name: 'Full Elbow Flexion / Extension',
    joint: 'Elbow',
    measure: 'Elbow flexion',
    kind: ExerciseKind.elbow,
    target: 140,
    rest: 0,
    tolerance: 10,
    icon: Icons.fitness_center,
    description:
        'Controlled curl followed by full straightening, with the upper arm fixed at your side. Restores functional elbow range.',
    setupCue: 'Upper arm tucked to your side, palm facing up.',
    goodCue: 'Smooth curl — now straighten fully on the way down.',
    underCue: 'Bend further — bring your hand toward your shoulder (140°).',
    overCue: 'Ease off — keep the upper arm still, no swinging.',
  ),
  ExerciseDef(
    id: 'hand_grip',
    name: 'Full Fist / Grip Flexion',
    joint: 'Hand',
    measure: 'Finger flexion (open hand to closed fist)',
    kind: ExerciseKind.hand,
    target: 150,
    rest: 15,
    tolerance: 15,
    icon: Icons.pan_tool,
    description:
        'Slowly close all four fingers into a full fist, then open the hand flat again. Restores finger flexion, grip strength and tendon glide after injury or surgery.',
    setupCue: 'Hold one hand up with the palm facing the camera, fingers open and relaxed, about 40 cm away in good light.',
    goodCue: 'Great fist — squeeze gently, then open your hand fully.',
    underCue: 'Close your fingers further — curl them toward your palm (150°).',
    overCue: 'Ease off — a firm, comfortable fist is enough, never force it.',
  ),
  ExerciseDef(
    id: 'hand_half_grip',
    name: 'Gentle Half-Fist (Early Hand Rehab)',
    joint: 'Hand',
    measure: 'Finger flexion (gentle half-fist)',
    kind: ExerciseKind.hand,
    target: 90,
    rest: 15,
    tolerance: 12,
    icon: Icons.pan_tool,
    description:
        'A gentle half-closed fist that keeps the fingers curled only part-way. Used early in hand rehabilitation to restore comfortable finger movement without stressing healing tissue.',
    setupCue: 'Hold one hand up with the palm facing the camera, fingers open and relaxed, about 40 cm away in good light.',
    goodCue: 'Nice gentle curl — hold it softly, then open your hand again.',
    underCue: 'Curl your fingers a little more — aim for a relaxed half-fist (90°).',
    overCue: 'Too much — keep it a gentle half-fist (90°) and relax your fingers.',
  ),
];


/// Copy of this exercise with a therapist-prescribed target angle.
extension ExerciseRx on ExerciseDef {
  ExerciseDef withTarget(double newTarget) {
    return ExerciseDef(
      id: id,
      name: name,
      joint: joint,
      measure: measure,
      kind: kind,
      target: newTarget,
      rest: rest,
      tolerance: tolerance,
      icon: icon,
      description: description,
      setupCue: setupCue,
      goodCue: goodCue,
      underCue: underCue,
      overCue: overCue,
      origTarget: origTarget ?? target,
    );
  }
}

/// Localised (EN / عربي) exercise texts. Cue numbers follow the prescribed target.
extension ExerciseL10n on ExerciseDef {
  String _fix(String s) {
    final double? o = origTarget;
    if (o == null || o == target) return s;
    return s.replaceAll('${o.round()}°', '${target.round()}°');
  }

  String _ar(String field, String fallback) {
    if (!kArabic) return fallback;
    final Map<String, String>? m = kExAr[id];
    return m == null ? fallback : (m[field] ?? fallback);
  }

  String get nameL => _ar('name', name);
  String get measureL => _ar('measure', measure);
  String get descriptionL => _ar('description', description);
  String get setupCueL => _fix(_ar('setup', setupCue));
  String get goodCueL => _fix(_ar('good', goodCue));
  String get underCueL => _fix(_ar('under', underCue));
  String get overCueL => _fix(_ar('over', overCue));
}

const Map<String, Map<String, String>> kExAr = <String, Map<String, String>>{
  'neck_tilt': <String, String>{
    'name': 'ميل الرقبة الجانبي',
    'measure': 'الانحناء الجانبي لعنق الرقبة',
    'description': 'إمالة الرأس ببطء نحو الكتف مع إبقاء الكتف المقابل لأسفل. تستعيد مرونة الرقبة الجانبية وتخفف شد العضلة شبه المنحرفة العلوية.',
    'setup': 'اجلس أو قف معتدلاً وواجه الكاميرا مع إرخاء الكتفين واستوائهما.',
    'good': 'ميل ممتاز — الكتفان مستويان. ثبّت ثم عد ببطء إلى المنتصف.',
    'under': 'أمِل رأسك أكثر قليلاً — الأذن نحو الكتف للوصول إلى 35°.',
    'over': 'أكثر من اللازم — توقف عند 35° وابقِ كتفك لأسفل.',
  },
  'neck_stretch': <String, String>{
    'name': 'إطالة الرقبة العميقة',
    'measure': 'الانحناء الجانبي العميق للرقبة',
    'description': 'إطالة جانبية أعمق ومتحكَّم بها لعضلات الرقبة العلوية بعد أن تصبح الإمالات الخفيفة مريحة.',
    'setup': 'اجلس معتدلاً وواجه الكاميرا، وأمسك حافة الكرسي باليد المقابلة لإبقاء الكتف لأسفل.',
    'good': 'إطالة عميقة جيدة — تنفّس ببطء أثناء الثبات.',
    'under': 'انزل أعمق قليلاً — الهدف 45° دون إجبار.',
    'over': 'عميق جداً — ارجع إلى 45° ولا تضغط أبداً على الألم.',
  },
  'neck_align': <String, String>{
    'name': 'تثبيت محاذاة الرقبة',
    'measure': 'ميل محاذاة الرقبة',
    'description': 'تحكم دقيق وصغير في وضع الرأس لإعادة تدريب المحاذاة الطبيعية للرقبة وتحمّل العضلات العميقة.',
    'setup': 'قف مسنداً ظهرك إلى الحائط أو اجلس معتدلاً، الذقن مثنية برفق، العينان للأمام، وواجه الكاميرا.',
    'good': 'تحكم ممتاز — رأسك متوازن. ثبّت.',
    'under': 'أمِل قليلاً أكثر — الهدف 15°.',
    'over': 'تجاوزت الهدف — اجعل الحركة صغيرة ودقيقة (15°).',
  },
  'spine_gentle': <String, String>{
    'name': 'ميل أسفل الظهر الخفيف',
    'measure': 'زاوية الورك والجذع (خفيف)',
    'description': 'ميل خفيف للحوض وأسفل الظهر من انحناء بسيط للأمام إلى الوقوف المعتدل. مناسب للمراحل المبكرة أو عند تيبّس أسفل الظهر.',
    'setup': 'قف جانبياً للكاميرا، اليدان على الوركين، مع انحناء بسيط للأمام في البداية.',
    'good': 'ميل خفيف سلس — الآن ثبّت معتدلاً وشدّ عضلات البطن.',
    'under': 'قف أكثر اعتدالاً — افتح الوركين نحو 175°.',
    'over': 'تجنب تقوّس الظهر للخلف — توقف عند الوضع المحايد (175°).',
  },
  'spine': <String, String>{
    'name': 'تمديد أسفل الظهر وقوفاً',
    'measure': 'تمديد الورك والجذع',
    'description': 'انحناء من الوركين ثم العودة للوقوف المعتدل لاستعادة استقامة العمود الفقري والتحكم بالجذع.',
    'setup': 'اليدان على الوركين، الركبتان مرنتان، انحنِ ببطء للأمام من الوركين.',
    'good': 'استقامة العمود الفقري ممتازة — شدّ عضلات المؤخرة وقف معتدلاً.',
    'under': 'ارتفع أكثر — افتح الوركين تماماً للوصول إلى 175°.',
    'over': 'تجنب تقوّس الظهر للخلف — توقف عند الوضع المحايد (175°).',
  },
  'spine_hinge': <String, String>{
    'name': 'ثني الورك وأسفل الظهر العميق',
    'measure': 'تمديد الورك والجذع (ثني عميق)',
    'description': 'ثني عميق من الورك ثم العودة للوقوف. يبني قوة السلسلة الخلفية والتحكم في أسفل الظهر عبر مدى أكبر.',
    'setup': 'القدمان بعرض الوركين، الركبتان مرنتان، ادفع الوركين للخلف وحافظ على ظهر طويل ومستقيم أثناء الانحناء.',
    'good': 'ثني قوي — ادفع الوركين للأمام وقف معتدلاً.',
    'under': 'ادفع بالوركين — قف بالكامل حتى 175°.',
    'over': 'لا تميل للخلف أكثر من الوضع المحايد — أنهِ عند 175°.',
  },
  'shoulder_early': <String, String>{
    'name': 'رفع الكتف الجانبي (مرحلة مبكرة)',
    'measure': 'إبعاد الكتف (مدى مبكر)',
    'description': 'رفع لطيف للذراع جانباً حتى مستوى لوح الكتف. يحمي النسيج الملتئم ويستعيد المدى المبكر للحركة.',
    'setup': 'قف معتدلاً وواجه الكاميرا، الإبهام لأعلى، والكتفان مرتخيان بعيداً عن الأذنين.',
    'good': 'رفع متحكَّم جيد — لوح الكتف يبقى لأسفل. أنزل ببطء.',
    'under': 'ارفع أعلى قليلاً — الهدف 60°.',
    'over': 'توقف عند 60° حالياً — بدون رفع الكتف للأعلى.',
  },
  'shoulder': <String, String>{
    'name': 'رفع الكتف الجانبي الكامل',
    'measure': 'إبعاد الكتف',
    'description': 'ارفع الذراع جانباً والإبهام لأعلى مع تثبيت لوح الكتف. يستعيد القدرة على الوصول لما فوق الرأس.',
    'setup': 'قف معتدلاً، الإبهام لأعلى، والكتفان مرتخيان بعيداً عن الأذنين.',
    'good': 'رفع ممتاز — لوح الكتف يبقى لأسفل. أنزل ببطء خلال ثلاث ثوانٍ.',
    'under': 'ارفع أعلى قليلاً — هدفك 120°.',
    'over': 'عالٍ جداً — تجنب رفع الكتف وتوقف عند 120°.',
  },
  'knee_quarter': <String, String>{
    'name': 'ربع قرفصاء (تأهيل الركبة المبكر)',
    'measure': 'ثني الركبة (ربع قرفصاء)',
    'description': 'قرفصاء خفيفة بدعم تحمّل عضلات الفخذ الأمامية برفق مع حماية مفصل الركبة في التأهيل المبكر.',
    'setup': 'القدمان بعرض الوركين، أمسك سطحاً ثابتاً للتوازن، ووزنك على الكعبين.',
    'good': 'قرفصاء خفيفة جيدة — الركبتان فوق أصابع القدم. انهض ببطء.',
    'under': 'اثنِ الركبتين أكثر قليلاً — الهدف 45°.',
    'over': 'هذا أعمق من اللازم — ابقَ عند حوالي 45°.',
  },
  'knee': <String, String>{
    'name': 'قرفصاء / ثني الركبة القياسي',
    'measure': 'ثني الركبة',
    'description': 'قرفصاء بدعم مع بقاء الركبتين فوق إصبع القدم الثاني. تقوّي عضلات الفخذ وتستعيد مدى ثني الركبة.',
    'setup': 'القدمان بعرض الوركين، الصدر مرتفع، ووزنك على الكعبين.',
    'good': 'عمق رائع — الركبتان فوق أصابع القدم. ثبّت ثانية ثم انهض ببطء.',
    'under': 'اجلس للخلف أعمق قليلاً — الهدف 90° عند الركبة.',
    'over': 'عميق جداً — توقف عند 90° وتحكّم في النزول.',
  },
  'elbow_mid': <String, String>{
    'name': 'ثني الكوع متوسط المدى',
    'measure': 'ثني الكوع (متوسط المدى)',
    'description': 'ثني متحكَّم به إلى زاوية قائمة مع تثبيت العضد بجانبك. خطوة مريحة متوسطة المدى في تأهيل الكوع المبكر.',
    'setup': 'العضد ملتصق بجانبك والكف للأعلى.',
    'good': 'ثني سلس إلى 90° — أنزل ببطء ومدّ الذراع.',
    'under': 'اثنِ أكثر قليلاً — ارفع الساعد إلى زاوية قائمة (90°).',
    'over': 'خفف — توقف عند 90° وأبقِ العضد ثابتاً.',
  },
  'elbow': <String, String>{
    'name': 'ثني ومدّ الكوع الكامل',
    'measure': 'ثني الكوع',
    'description': 'ثني متحكَّم به يتبعه مدّ كامل للذراع مع تثبيت العضد بجانبك. يستعيد مدى الكوع الوظيفي.',
    'setup': 'العضد ملتصق بجانبك والكف للأعلى.',
    'good': 'ثني سلس — الآن مدّ الذراع بالكامل أثناء النزول.',
    'under': 'اثنِ أكثر — قرّب يدك من كتفك (140°).',
    'over': 'خفف — أبقِ العضد ثابتاً بدون تأرجح.',
  },
  'hand_grip': <String, String>{
    'name': 'القبضة الكاملة / ثني الأصابع',
    'measure': 'ثني الأصابع (من اليد المفتوحة إلى القبضة المغلقة)',
    'description': 'أغلق الأصابع الأربعة ببطء في قبضة كاملة ثم افتح اليد بشكل مسطح. تستعيد ثني الأصابع وقوة القبضة وانزلاق الأوتار بعد الإصابة أو الجراحة.',
    'setup': 'ارفع يداً واحدة وراحتها نحو الكاميرا والأصابع مفتوحة ومرتخية على بعد نحو 40 سم وفي إضاءة جيدة.',
    'good': 'قبضة ممتازة — اضغط برفق ثم افتح يدك بالكامل.',
    'under': 'أغلق أصابعك أكثر — اثنِها نحو راحة يدك (150°).',
    'over': 'خفف — قبضة ثابتة ومريحة تكفي، لا تجبر يدك.',
  },
  'hand_half_grip': <String, String>{
    'name': 'نصف قبضة لطيفة (تأهيل اليد المبكر)',
    'measure': 'ثني الأصابع (نصف قبضة لطيفة)',
    'description': 'قبضة نصف مغلقة لطيفة تثني الأصابع جزئياً فقط. تُستخدم في بداية تأهيل اليد لاستعادة حركة الأصابع المريحة دون إجهاد الأنسجة أثناء الالتئام.',
    'setup': 'ارفع يداً واحدة وراحتها نحو الكاميرا والأصابع مفتوحة ومرتخية على بعد نحو 40 سم وفي إضاءة جيدة.',
    'good': 'ثني لطيف جميل — ثبّته برفق ثم افتح يدك مرة أخرى.',
    'under': 'اثنِ أصابعك قليلاً أكثر — استهدف نصف قبضة مريحة (90°).',
    'over': 'أكثر من اللازم — اجعلها نصف قبضة لطيفة (90°) وأرخِ أصابعك.',
  },
};

/// Default / fallback exercise (the standard knee squat, as in earlier app versions).
ExerciseDef get kDefaultExercise => kExercises.firstWhere((e) => e.id == 'knee', orElse: () => kExercises.first);

const List<String> kJointFilters = <String>['All', 'Neck', 'Spine', 'Shoulder', 'Knee', 'Elbow', 'Hand'];

ExerciseDef exerciseById(String id) => kExercises.firstWhere((e) => e.id == id, orElse: () => kDefaultExercise);

/// Names used by earlier app versions, so old Firestore sessions still resolve correctly.
const Map<String, String> kLegacyExerciseNames = <String, String>{
  'Knee Squat / Flexion': 'knee',
  'Shoulder Abduction / Flexion': 'shoulder',
  'Elbow Flexion / Extension': 'elbow',
  'Spine / Back Extension': 'spine',
};

ExerciseDef exerciseByName(String name) {
  for (final ExerciseDef e in kExercises) {
    if (e.name == name) return e;
  }
  final String? legacy = kLegacyExerciseNames[name];
  return legacy == null ? kDefaultExercise : exerciseById(legacy);
}

/// The signed-in user's Firestore profile (users/{uid}).

/// Defaults for the optional dosage fields of a prescription.
const int kDefaultHoldSeconds = 2;
const int kDefaultSets = 3;
const int kDefaultRestSeconds = 60;

/// A therapist-prescribed override for one exercise (users/{patientId}.rehabPlan.{exerciseId}).
class RehabRx {
  const RehabRx({
    this.target,
    this.reps,
    this.holdSeconds,
    this.maxSafeAngle,
    this.sets,
    this.restSeconds,
    this.adaptReason,
    this.adaptField,
    this.adaptFrom,
    this.adaptTo,
    this.adaptAt,
  });
  final double? target;
  final int? reps;

  /// Isometric hold at the target (0..10 s, 0 = no hold required). null = default (2 s).
  final int? holdSeconds;

  /// Optional hard safety ceiling above the target; reaching it stops the rep with a warning.
  final double? maxSafeAngle;

  /// Sets (1..10) and rest between sets (15..180 s). null = defaults (3 sets, 60 s).
  final int? sets;
  final int? restSeconds;

  /// Set by the Adaptive Plan Engine when it changed this prescription automatically
  /// ('high_pain' | 'too_hard' | 'too_easy'), with the field ('reps' | 'target'), old/new value and time.
  final String? adaptReason;
  final String? adaptField;
  final double? adaptFrom;
  final double? adaptTo;
  final DateTime? adaptAt;

  bool get isAutoAdjusted => adaptReason != null && adaptFrom != null && adaptTo != null;
}

Map<String, RehabRx> parseRehabPlan(dynamic raw) {
  final Map<String, RehabRx> out = <String, RehabRx>{};
  if (raw is Map) {
    raw.forEach((dynamic k, dynamic v) {
      if (v is Map) {
        final dynamic t = v['target'];
        final dynamic r = v['reps'];
        final dynamic hold = v['holdSeconds'];
        final dynamic maxA = v['maxSafeAngle'];
        final dynamic sets = v['sets'];
        final dynamic rest = v['restSeconds'];
        final dynamic from = v['adaptFrom'];
        final dynamic to = v['adaptTo'];
        final dynamic at = v['adaptAt'];
        final dynamic reason = v['adaptReason'];
        final dynamic field = v['adaptField'];
        out[k.toString()] = RehabRx(
          target: t is num ? t.toDouble() : null,
          reps: r is num ? r.toInt() : null,
          holdSeconds: hold is num ? clampI(hold.toInt(), 0, 10) : null,
          maxSafeAngle: maxA is num && maxA > 0 ? maxA.toDouble() : null,
          sets: sets is num ? clampI(sets.toInt(), 1, 10) : null,
          restSeconds: rest is num ? clampI(rest.toInt(), 15, 180) : null,
          adaptReason: reason is String ? reason : null,
          adaptField: field is String ? field : null,
          adaptFrom: from is num ? from.toDouble() : null,
          adaptTo: to is num ? to.toDouble() : null,
          adaptAt: at is Timestamp ? at.toDate() : null,
        );
      }
    });
  }
  return out;
}

String rehabPlanSignature(Map<String, RehabRx> plan) => plan.entries
    .map((MapEntry<String, RehabRx> e) =>
        '${e.key}:${e.value.target}:${e.value.reps}:${e.value.holdSeconds}:${e.value.maxSafeAngle}:${e.value.sets}:${e.value.restSeconds}')
    .join(',');

/// users/{uid}.healthyBaselines = { exerciseId: average peak angle of the healthy side }.
Map<String, double> parseBaselines(dynamic raw) {
  final Map<String, double> out = <String, double>{};
  if (raw is Map) {
    raw.forEach((dynamic k, dynamic v) {
      if (v is num && v.isFinite && v > 0) out[k.toString()] = v.toDouble();
    });
  }
  return out;
}

String baselinesSignature(Map<String, double> b) =>
    b.entries.map((MapEntry<String, double> e) => '${e.key}=${e.value.toStringAsFixed(1)}').join(',');

class UserProfile {
  const UserProfile({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    required this.streakDays,
    required this.badges,
    this.rehabPlan = const <String, RehabRx>{},
    this.therapistNote = '',
    this.therapistNoteBy = '',
    this.therapistNoteAt,
    this.lastSessionDate = '',
    this.healthyBaselines = const <String, double>{},
  });

  final String uid;
  final String name;
  final String email;
  final String role; // 'patient' | 'therapist'
  final int streakDays;
  final Set<String> badges;
  final Map<String, RehabRx> rehabPlan;
  final String therapistNote;
  final String therapistNoteBy;
  final DateTime? therapistNoteAt;
  final String lastSessionDate; // 'YYYY-MM-DD' of the last saved session ('' = never)
  final Map<String, double> healthyBaselines; // exerciseId -> healthy-side average peak angle (for the LSI)

  /// Streak that is still alive (last session today or yesterday), else 0.
  int get effectiveStreak => effectiveStreakOf(streakDays, lastSessionDate);

  String get planSig => '$therapistNote|$therapistNoteBy|${rehabPlanSignature(rehabPlan)}|${baselinesSignature(healthyBaselines)}';

  bool get isTherapist => role == 'therapist';
  bool get isAdmin => email.trim().toLowerCase() == kAdminEmail.trim().toLowerCase();

  /// Same profile with a different e-mail (used to force the admin identity from the signed-in Auth account).
  UserProfile withEmail(String newEmail) => UserProfile(
        uid: uid,
        name: name,
        email: newEmail,
        role: role,
        streakDays: streakDays,
        badges: badges,
        rehabPlan: rehabPlan,
        therapistNote: therapistNote,
        therapistNoteBy: therapistNoteBy,
        therapistNoteAt: therapistNoteAt,
        lastSessionDate: lastSessionDate,
        healthyBaselines: healthyBaselines,
      );
  String get firstName {
    final List<String> parts = name.trim().split(' ').where((w) => w.isNotEmpty).toList();
    return parts.isEmpty ? 'there' : parts.first;
  }

  factory UserProfile.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
    return UserProfile(
      uid: doc.id,
      name: (d['name'] as String?) ?? 'User',
      email: (d['email'] as String?) ?? '',
      role: (d['role'] as String?) ?? 'patient',
      streakDays: ((d['streakDays'] as num?) ?? 0).toInt(),
      badges: ((d['badges'] as List<dynamic>?) ?? <dynamic>[]).map((dynamic e) => e.toString()).toSet(),
      rehabPlan: parseRehabPlan(d['rehabPlan']),
      therapistNote: (d['therapistNote'] as String?) ?? '',
      therapistNoteBy: (d['therapistNoteBy'] as String?) ?? '',
      therapistNoteAt: (d['therapistNoteAt'] as Timestamp?)?.toDate(),
      lastSessionDate: (d['lastSessionDate'] as String?) ?? '',
      healthyBaselines: parseBaselines(d['healthyBaselines']),
    );
  }
}

const List<Color> kPatientColors = <Color>[
  Color(0xFF1E88E5), Color(0xFF8E24AA), Color(0xFF00897B), Color(0xFFF4511E), Color(0xFF6D4C41), Color(0xFF3949AB),
];

/// A patient as seen by the therapist (users with role == 'patient').
class Patient {
  const Patient({
    required this.id,
    required this.name,
    required this.email,
    required this.streakDays,
    this.rehabPlan = const <String, RehabRx>{},
    this.therapistNote = '',
    this.therapistNoteAt,
    this.lastSessionDate = '',
    this.healthyBaselines = const <String, double>{},
  });

  final String lastSessionDate;
  final Map<String, double> healthyBaselines;
  int get effectiveStreak => effectiveStreakOf(streakDays, lastSessionDate);
  final Map<String, RehabRx> rehabPlan;
  final String therapistNote;
  final DateTime? therapistNoteAt;
  final String id;
  final String name;
  final String email;
  final int streakDays;

  Color get color => kPatientColors[id.codeUnits.fold<int>(0, (int a, int b) => a + b) % kPatientColors.length];
  String get initials {
    final String s = name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join();
    return s.isEmpty ? '?' : s.toUpperCase();
  }

  factory Patient.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data();
    return Patient(
      id: doc.id,
      name: (d['name'] as String?) ?? 'Patient',
      email: (d['email'] as String?) ?? '',
      streakDays: ((d['streakDays'] as num?) ?? 0).toInt(),
      rehabPlan: parseRehabPlan(d['rehabPlan']),
      therapistNote: (d['therapistNote'] as String?) ?? '',
      therapistNoteAt: (d['therapistNoteAt'] as Timestamp?)?.toDate(),
      lastSessionDate: (d['lastSessionDate'] as String?) ?? '',
      healthyBaselines: parseBaselines(d['healthyBaselines']),
    );
  }
}

// ---------------------------------------------------------- adaptive plan model
/// Post-session difficulty ratings (stored as these exact English strings in Firestore).
const String kDiffTooEasy = 'Too Easy';
const String kDiffJustRight = 'Just Right';
const String kDiffTooHard = 'Too Hard';
const List<String> kDifficulties = <String>[kDiffTooEasy, kDiffJustRight, kDiffTooHard];

/// Unknown / missing values (older Firestore docs) safely fall back to "Just Right".
String normalizeDifficulty(dynamic v) => (v is String && kDifficulties.contains(v)) ? v : kDiffJustRight;

/// One automatic change the Adaptive Plan Engine made to a prescribed exercise.
class PlanAdjustment {
  const PlanAdjustment({
    required this.exerciseId,
    required this.field, // 'reps' | 'target'
    required this.from,
    required this.to,
    required this.reason, // 'high_pain' | 'too_hard' | 'too_easy'
  });

  final String exerciseId;
  final String field;
  final double from;
  final double to;
  final String reason;

  /// True when the plan became easier (load reduced).
  bool get isEasier => to < from;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'exerciseId': exerciseId,
        'field': field,
        'from': from,
        'to': to,
        'reason': reason,
      };

  static PlanAdjustment? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final dynamic f = raw['from'];
    final dynamic t = raw['to'];
    if (f is! num || t is! num) return null;
    return PlanAdjustment(
      exerciseId: (raw['exerciseId'] ?? '').toString(),
      field: raw['field'] == 'target' ? 'target' : 'reps',
      from: f.toDouble(),
      to: t.toDouble(),
      reason: (raw['reason'] ?? '').toString(),
    );
  }

  /// Human readable sentence. [arabic] defaults to the current UI language.
  String describe({bool? arabic}) {
    final bool ar = arabic ?? kArabic;
    final bool reps = field == 'reps';
    String v(double x) => reps ? '${x.round()}' : '${x.round()}°';
    final String what = reps ? (ar ? 'التكرارات' : 'repetitions') : (ar ? 'زاوية الهدف' : 'target angle');
    final String why;
    switch (reason) {
      case 'high_pain':
        why = ar ? 'الألم كان مرتفعاً' : 'pain was high';
        break;
      case 'too_hard':
        why = ar ? 'قيّمتَ الجلسة بأنها صعبة جداً' : 'you rated the session too hard';
        break;
      default:
        why = ar
            ? 'الألم منخفض والمدى ممتاز وقيّمتَ الجلسة بأنها سهلة جداً'
            : 'low pain, excellent range of motion and you rated it too easy';
    }
    if (ar) {
      return '${isEasier ? 'تم تقليل' : 'تمت زيادة'} $what من ${v(from)} إلى ${v(to)} ($why).';
    }
    return '${isEasier ? 'Reduced' : 'Increased'} $what from ${v(from)} to ${v(to)} ($why).';
  }
}

class SessionLog {
  const SessionLog({
    this.id = '',
    required this.patientId,
    required this.patientName,
    required this.exerciseId,
    required this.exerciseName,
    required this.joint,
    required this.reps,
    required this.goodReps,
    required this.peakAngle,
    required this.target,
    required this.romPercent,
    required this.pain,
    required this.symptoms,
    required this.time,
    this.difficulty = kDiffJustRight,
    this.adaptation,
    this.painAngles = const <double>[],
  });

  final String id;
  final String patientId;
  final String patientName;
  final String exerciseId;
  final String exerciseName;
  final String joint;
  final int reps;
  final int goodReps;
  final double peakAngle;
  final double target;
  final double romPercent;
  final int pain;
  final List<String> symptoms;
  final DateTime time;
  final String difficulty; // 'Too Easy' | 'Just Right' | 'Too Hard'
  final PlanAdjustment? adaptation; // plan change the Adaptive Plan Engine made after this session
  final List<double> painAngles; // joint angles (deg) at which the patient reported pain during the set

  SessionLog withAdaptation(PlanAdjustment? a) => SessionLog(
        id: id,
        patientId: patientId,
        patientName: patientName,
        exerciseId: exerciseId,
        exerciseName: exerciseName,
        joint: joint,
        reps: reps,
        goodReps: goodReps,
        peakAngle: peakAngle,
        target: target,
        romPercent: romPercent,
        pain: pain,
        symptoms: symptoms,
        time: time,
        difficulty: difficulty,
        adaptation: a,
        painAngles: painAngles,
      );

  bool get isCritical => pain >= 8;
  int get formScore => reps == 0 ? 0 : (goodReps * 100 / reps).round();

  Map<String, dynamic> toMap() => <String, dynamic>{
        'patientId': patientId,
        'patientName': patientName,
        'exerciseId': exerciseId,
        'exerciseName': exerciseName.length > 120 ? exerciseName.substring(0, 120) : exerciseName,
        'joint': joint,
        // Values are clamped to the same ranges firestore.rules enforces on create.
        'reps': clampI(reps, 1, 100),
        'goodReps': clampI(goodReps, 0, clampI(reps, 1, 100)),
        'peakAngle': peakAngle,
        'target': target,
        'romPercent': clampD(romPercent, 0, 150),
        'pain': clampI(pain, 1, 10),
        'symptoms': symptoms,
        'difficulty': difficulty,
        if (painAngles.isNotEmpty) 'painAngles': painAngles.take(50).toList(),
        if (adaptation != null) 'adaptation': adaptation!.toMap(),
        'timestamp': Timestamp.fromDate(time),
      };

  factory SessionLog.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> j = doc.data();
    final String exName = (j['exerciseName'] as String?) ?? kDefaultExercise.name;
    final ExerciseDef ex = exerciseByName(exName);
    return SessionLog(
      id: doc.id,
      patientId: (j['patientId'] as String?) ?? '',
      patientName: (j['patientName'] as String?) ?? 'Patient',
      exerciseId: (j['exerciseId'] as String?) ?? ex.id,
      exerciseName: exName,
      joint: (j['joint'] as String?) ?? ex.joint,
      reps: ((j['reps'] as num?) ?? 0).toInt(),
      goodReps: ((j['goodReps'] as num?) ?? 0).toInt(),
      peakAngle: ((j['peakAngle'] as num?) ?? 0).toDouble(),
      target: ((j['target'] as num?) ?? ex.target).toDouble(),
      romPercent: ((j['romPercent'] as num?) ?? 0).toDouble(),
      pain: ((j['pain'] as num?) ?? 0).toInt(),
      symptoms: ((j['symptoms'] as List<dynamic>?) ?? <dynamic>[]).map((dynamic e) => e.toString()).toList(),
      time: (j['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      difficulty: normalizeDifficulty(j['difficulty']),
      adaptation: PlanAdjustment.tryParse(j['adaptation']),
      painAngles: ((j['painAngles'] as List<dynamic>?) ?? <dynamic>[])
          .whereType<num>()
          .map((num e) => e.toDouble())
          .toList(),
    );
  }
}

class Appointment {
  const Appointment({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.date,
    required this.slot,
    required this.type,
    required this.confirmed,
  });

  final String id;
  final String patientId;
  final String patientName;
  final DateTime date;
  final String slot;
  final String type;
  final bool confirmed;

  factory Appointment.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data();
    return Appointment(
      id: doc.id,
      patientId: (d['patientId'] as String?) ?? '',
      patientName: (d['patientName'] as String?) ?? 'Patient',
      date: (d['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
      slot: (d['slot'] as String?) ?? '',
      type: (d['type'] as String?) ?? 'Follow-up',
      confirmed: d['confirmed'] == true,
    );
  }
}

class PainAlert {
  const PainAlert({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.pain,
    required this.exerciseName,
    required this.time,
    required this.acknowledged,
  });

  final String id;
  final String patientId;
  final String patientName;
  final int pain;
  final String exerciseName;
  final DateTime time;
  final bool acknowledged;

  factory PainAlert.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data();
    return PainAlert(
      id: doc.id,
      patientId: (d['patientId'] as String?) ?? '',
      patientName: (d['patientName'] as String?) ?? 'Patient',
      pain: ((d['pain'] as num?) ?? 0).toInt(),
      exerciseName: (d['exerciseName'] as String?) ?? '',
      time: (d['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
      acknowledged: d['isAcknowledged'] == true,
    );
  }
}

class BadgeDef {
  const BadgeDef({required this.id, required this.emoji, required this.title, required this.description});
  final String id;
  final String emoji;
  final String title;
  final String description;
}

const List<BadgeDef> kBadges = <BadgeDef>[
  BadgeDef(id: 'first_session', emoji: '🥇', title: 'First Step', description: 'Save your first rehab session'),
  BadgeDef(id: 'streak_champion', emoji: '🏅', title: 'Streak Champion', description: 'Reach a 5-day training streak'),
  BadgeDef(id: 'mobility_hero', emoji: '💪', title: 'Mobility Hero', description: 'Log 50 reps in the optimal range'),
  BadgeDef(id: 'perfect_form', emoji: '🎯', title: 'Perfect Form', description: 'Save a set of 5+ reps with 100% optimal form'),
  BadgeDef(id: 'pain_warrior', emoji: '🧘', title: 'Pain Warrior', description: 'Complete a session with pain ≤ 3/10'),
  BadgeDef(id: 'planner', emoji: '📅', title: 'Planner', description: 'Book a follow-up appointment'),
  BadgeDef(id: 'week_warrior', emoji: '🗓️', title: 'Consistency Pro', description: 'Log 10 sessions in total'),
];

class ReminderSlot {
  const ReminderSlot(this.hour, this.minute, this.title);
  final int hour;
  final int minute;
  final String title;
  String get label => '${two(hour)}:${two(minute)}';
}

const List<ReminderSlot> kReminders = <ReminderSlot>[
  ReminderSlot(8, 0, 'Morning mobility'),
  ReminderSlot(13, 30, 'Strength set'),
  ReminderSlot(19, 30, 'Evening stretch'),
];

const List<String> kTimeSlots = <String>['09:00', '10:30', '12:00', '14:00', '15:30', '17:00'];
const List<String> kVisitTypes = <String>['Follow-up', 'Tele-rehab video', 'Reassessment'];
const List<String> kSymptoms = <String>[
  'Stiffness', 'Swelling', 'Sharp pain', 'Numbness / tingling', 'Clicking', 'Muscle fatigue', 'Instability',
];

const String kTherapistLabel = 'your therapist';

// ---------------------------------------------------------------- list helpers

List<SessionLog> sessionsOf(List<SessionLog> all, String patientId) {
  final List<SessionLog> list = all.where((s) => s.patientId == patientId).toList();
  list.sort((a, b) => a.time.compareTo(b.time));
  return list;
}

int optimalRepsOf(List<SessionLog> mine) => mine.fold<int>(0, (int sum, SessionLog s) => sum + s.goodReps);

List<PainAlert> openAlertsOf(List<PainAlert> all) {
  final List<PainAlert> list = all.where((a) => !a.acknowledged).toList();
  list.sort((a, b) => b.time.compareTo(a.time));
  return list;
}

List<Appointment> upcomingOf(List<Appointment> all) {
  final DateTime today = dateOnly(DateTime.now());
  final List<Appointment> list = all.where((a) => !dateOnly(a.date).isBefore(today)).toList();
  list.sort((a, b) {
    final int byDate = a.date.compareTo(b.date);
    return byDate != 0 ? byDate : a.slot.compareTo(b.slot);
  });
  return list;
}

/// Rolling 7-day best ROM (% of target) per exercise. Index 6 = today.
Map<String, List<double>> weeklyRomFrom(List<SessionLog> mine) {
  final Map<String, List<double>> out = <String, List<double>>{};
  for (final SessionLog s in mine) {
    final int ago = (dateOnly(DateTime.now()).difference(dateOnly(s.time)).inHours / 24).round();
    if (ago < 0 || ago > 6) continue;
    final List<double> week = out.putIfAbsent(s.exerciseId, () => List<double>.filled(7, 0));
    final int idx = 6 - ago;
    if (s.romPercent > week[idx]) week[idx] = s.romPercent;
  }
  return out;
}

/// Pure badge rules. [sessions] must already include the latest session.
Set<String> computeBadges({
  required List<SessionLog> sessions,
  required int streakDays,
  required bool hasAppointment,
  SessionLog? latest,
}) {
  final Set<String> earned = <String>{};
  if (sessions.isNotEmpty) earned.add('first_session');
  if (streakDays >= 5) earned.add('streak_champion');
  if (optimalRepsOf(sessions) >= 50) earned.add('mobility_hero');
  if (sessions.length >= 10) earned.add('week_warrior');
  if (hasAppointment) earned.add('planner');
  if (latest != null) {
    if (latest.reps >= 5 && latest.goodReps == latest.reps) earned.add('perfect_form');
    if (latest.pain <= 3) earned.add('pain_warrior');
  }
  return earned;
}

// ---------------------------------------------------------------- LSI (limb symmetry)
/// Joints where a healthy opposite side exists to compare with.
const Set<ExerciseKind> kUnilateralKinds = <ExerciseKind>{
  ExerciseKind.knee,
  ExerciseKind.shoulder,
  ExerciseKind.elbow,
  ExerciseKind.hand,
};

/// LSI % = injured peak / healthy baseline * 100, clamped to 0..120. null without a baseline.
double? lsiPercent(double? healthyBaseline, double injuredPeak) {
  if (healthyBaseline == null || healthyBaseline <= 0) return null;
  return clampD(injuredPeak / healthyBaseline * 100, 0, 120);
}

/// Latest LSI % per exercise id (only exercises that have BOTH a baseline and a saved session).
/// [sessionsAsc] must be sorted oldest to newest.
Map<String, double> lsiByExercise(Map<String, double> baselines, List<SessionLog> sessionsAsc) {
  final Map<String, double> out = <String, double>{};
  baselines.forEach((String id, double base) {
    for (int i = sessionsAsc.length - 1; i >= 0; i--) {
      if (sessionsAsc[i].exerciseId != id) continue;
      final double? v = lsiPercent(base, sessionsAsc[i].peakAngle);
      if (v != null) out[id] = v;
      break;
    }
  });
  return out;
}

/// "Symmetry (LSI): 88% of healthy side" (EN) / Arabic equivalent.
String lsiText(double v, {bool? arabic}) {
  final bool ar = arabic ?? kArabic;
  return ar ? 'التماثل (LSI): ${v.round()}% من الجانب السليم' : 'Symmetry (LSI): ${v.round()}% of healthy side';
}

/// Painful-arc text for one session, e.g. "85°, 92°" ('' when none).
String painAnglesText(List<double> a) => a.map((double e) => '${e.round()}°').join(', ');

// ---------------------------------------------------------------- PROMs
/// One item of a short functional questionnaire (0-4 Likert: 0 = no difficulty ... 4 = extreme / unable).
class PromQuestion {
  const PromQuestion(this.en, this.ar);
  final String en;
  final String ar;
  String get text => kArabic ? ar : en;
}

class PromDef {
  const PromDef({required this.instrument, required this.instrumentAr, required this.questions});
  final String instrument;
  final String instrumentAr;
  final List<PromQuestion> questions;
  String get name => kArabic ? instrumentAr : instrument;
}

/// 0-4 answer labels (same scale for every questionnaire).
const List<String> kPromScaleEn = <String>['None', 'Mild', 'Moderate', 'Severe', 'Extreme / unable'];
const List<String> kPromScaleAr = <String>['لا يوجد', 'خفيف', 'متوسط', 'شديد', 'شديد جداً / لا أستطيع'];

const List<PromQuestion> _quickDashItems = <PromQuestion>[
  PromQuestion('Difficulty opening a tight or new jar', 'صعوبة في فتح برطمان محكم أو جديد'),
  PromQuestion('Difficulty doing heavy household chores (washing floors or walls)', 'صعوبة في أعمال المنزل الشاقة (غسل الأرضيات أو الجدران)'),
  PromQuestion('Difficulty carrying a shopping bag or briefcase', 'صعوبة في حمل كيس مشتريات أو حقيبة'),
  PromQuestion('Difficulty placing an object on a shelf above your head', 'صعوبة في وضع شيء على رف فوق مستوى الرأس'),
  PromQuestion('Arm, shoulder or hand pain limiting your daily activities', 'ألم الذراع أو الكتف أو اليد يحد من أنشطتك اليومية'),
];

/// Compact 5-item functional check-ins, keyed by the joint filter name. Score 0-100% (100% = full function).
const Map<String, PromDef> kProms = <String, PromDef>{
  'Knee': PromDef(
    instrument: 'KOOS-JR (Short)',
    instrumentAr: 'KOOS-JR (مختصر)',
    questions: <PromQuestion>[
      PromQuestion('Difficulty going up or down stairs', 'صعوبة في صعود أو نزول الدرج'),
      PromQuestion('Difficulty rising from sitting', 'صعوبة في النهوض من وضع الجلوس'),
      PromQuestion('Difficulty standing upright', 'صعوبة في الوقوف منتصباً'),
      PromQuestion('Difficulty walking on a flat surface', 'صعوبة في المشي على سطح مستو'),
      PromQuestion('Difficulty straightening your knee fully', 'صعوبة في فرد الركبة بالكامل'),
    ],
  ),
  'Shoulder': PromDef(instrument: 'QuickDASH (Short)', instrumentAr: 'QuickDASH (مختصر)', questions: _quickDashItems),
  'Elbow': PromDef(instrument: 'QuickDASH (Short)', instrumentAr: 'QuickDASH (مختصر)', questions: _quickDashItems),
  'Hand': PromDef(instrument: 'QuickDASH (Short)', instrumentAr: 'QuickDASH (مختصر)', questions: _quickDashItems),
  'Spine': PromDef(
    instrument: 'ODI (Short)',
    instrumentAr: 'ODI (مختصر)',
    questions: <PromQuestion>[
      PromQuestion('Back pain intensity right now', 'شدة ألم الظهر الآن'),
      PromQuestion('Difficulty lifting objects from the floor', 'صعوبة في رفع الأشياء من الأرض'),
      PromQuestion('Difficulty walking longer distances', 'صعوبة في المشي لمسافات أطول'),
      PromQuestion('Difficulty sitting for a long time', 'صعوبة في الجلوس لفترة طويلة'),
      PromQuestion('Sleep disturbed by back pain', 'اضطراب النوم بسبب ألم الظهر'),
    ],
  ),
  'Neck': PromDef(
    instrument: 'NDI (Short)',
    instrumentAr: 'NDI (مختصر)',
    questions: <PromQuestion>[
      PromQuestion('Neck pain intensity right now', 'شدة ألم الرقبة الآن'),
      PromQuestion('Difficulty lifting objects', 'صعوبة في رفع الأشياء'),
      PromQuestion('Difficulty reading or looking at a screen', 'صعوبة في القراءة أو النظر إلى الشاشة'),
      PromQuestion('Difficulty driving or turning your head', 'صعوبة في القيادة أو تدوير الرأس'),
      PromQuestion('Sleep disturbed by neck pain', 'اضطراب النوم بسبب ألم الرقبة'),
    ],
  ),
};

const List<String> kPromJoints = <String>['Knee', 'Shoulder', 'Elbow', 'Hand', 'Spine', 'Neck'];

/// Score 0-100% from 0-4 answers: 100% = no difficulty at all (full function).
double promScore(List<int> answers) {
  if (answers.isEmpty) return 0;
  final int sum = answers.fold<int>(0, (int a, int b) => a + clampI(b, 0, 4));
  return clampD(100 - sum / (answers.length * 4) * 100, 0, 100);
}

/// users/{uid}/proms/{promId}
class PromEntry {
  const PromEntry({
    required this.id,
    required this.joint,
    required this.instrument,
    required this.score,
    required this.time,
  });

  final String id;
  final String joint;
  final String instrument;
  final double score; // 0-100, 100 = full function
  final DateTime time;

  factory PromEntry.fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data();
    return PromEntry(
      id: doc.id,
      joint: (d['joint'] as String?) ?? '',
      instrument: (d['instrument'] as String?) ?? '',
      score: ((d['score'] as num?) ?? 0).toDouble(),
      time: (d['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}

/// Newest first.
List<PromEntry> sortedProms(List<PromEntry> all) {
  final List<PromEntry> l = <PromEntry>[...all]..sort((PromEntry a, PromEntry b) => b.time.compareTo(a.time));
  return l;
}


TextDirection textDirFor(String s) {
  for (final int r in s.runes) {
    if ((r >= 0x0600 && r <= 0x06FF) || (r >= 0x0750 && r <= 0x077F)) return TextDirection.rtl;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) return TextDirection.ltr;
  }
  return kArabic ? TextDirection.rtl : TextDirection.ltr;
}