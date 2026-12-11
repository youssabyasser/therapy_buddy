// =============================================================================
// TherapyBuddy — main.dart
// Entry point, app state/scopes, auth gate, login/register (with therapist approval check) and HomeShell.
// (Verbatim split of the original single-file lib/main.dart.)
// =============================================================================



import 'dart:async';

import 'firebase_options.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app_core.dart';
import 'app_services.dart';
import 'doctor_dashboard.dart';
import 'patient_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  registerMediaPipeView();
  runApp(TherapyBuddyApp(state: AppState()));
}


// =============================================================================
// APPLICATION STATE & SCOPES
// =============================================================================

/// UI-only state (Senior Mode). All clinical data lives in Firestore.
class AppState extends ChangeNotifier {
  bool isSeniorMode = false;
  bool isDarkMode = false;
  bool isArabic = false;

  /// Bumped whenever the palette or language changes so the whole tree repaints.
  int paletteVersion = 0;

  void toggleSeniorMode() {
    isSeniorMode = !isSeniorMode;
    notifyListeners();
  }

  void toggleDarkMode() {
    isDarkMode = !isDarkMode;
    applyPalette(isDarkMode);
    paletteVersion++;
    notifyListeners();
  }

  void toggleLanguage() {
    isArabic = !isArabic;
    kArabic = isArabic;
    paletteVersion++;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  /// Subscribes the caller to state changes.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Reads the state without subscribing (for callbacks).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// Exposes the signed-in user's live profile (updates when streak/badges change).
class ProfileScope extends InheritedWidget {
  const ProfileScope({super.key, required this.profile, required super.child});

  final UserProfile profile;

  static UserProfile of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProfileScope>()!.profile;

  static UserProfile read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ProfileScope>()!.profile;

  @override
  bool updateShouldNotify(ProfileScope oldWidget) =>
      oldWidget.profile.streakDays != profile.streakDays ||
      oldWidget.profile.lastSessionDate != profile.lastSessionDate ||
      oldWidget.profile.name != profile.name ||
      oldWidget.profile.role != profile.role ||
      oldWidget.profile.badges.length != profile.badges.length ||
      oldWidget.profile.planSig != profile.planSig;
}


// =============================================================================
// APP ROOT + AUTH GATE
// =============================================================================

class TherapyBuddyApp extends StatelessWidget {
  const TherapyBuddyApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        return AppScope(
          state: state,
          child: MaterialApp(
            title: 'TherapyBuddy',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(state.isSeniorMode, dark: state.isDarkMode),
            builder: (BuildContext context, Widget? child) {
              final MediaQueryData mq = MediaQuery.of(context);
              final bool phone = mq.size.width < 600;
              // Senior Mode: 1.3x on tablet / desktop, a gentler 1.15x on phones so text never overflows or
              // clips inside buttons; phones also get tighter horizontal button padding (compact theme).
              final double scale = state.isSeniorMode ? (phone ? 1.15 : 1.3) : 1.0;
              Widget body = RepaintOnPaletteChange(
                version: state.paletteVersion,
                child: child ?? const SizedBox.shrink(),
              );
              // ALWAYS wrap (same tree shape) so toggling Senior Mode never rebuilds / resets the subtree.
              body = Theme(
                data: (phone && state.isSeniorMode)
                    ? buildTheme(true, dark: state.isDarkMode, compact: true)
                    : Theme.of(context),
                child: body,
              );
              return Directionality(
                textDirection: state.isArabic ? TextDirection.rtl : TextDirection.ltr,
                child: MediaQuery(
                  data: mq.copyWith(textScaler: TextScaler.linear(scale)),
                  child: body,
                ),
              );
            },
            home: const AuthGate(),
          ),
        );
      },
    );
  }
}

/// Forces every widget below to rebuild once when the colour palette or the
/// language changes (widgets read the palette through global tokens). Element
/// state (camera, timers, text fields…) is preserved.
class RepaintOnPaletteChange extends StatefulWidget {
  const RepaintOnPaletteChange({super.key, required this.version, required this.child});

  final int version;
  final Widget child;

  @override
  State<RepaintOnPaletteChange> createState() => _RepaintOnPaletteChangeState();
}

class _RepaintOnPaletteChangeState extends State<RepaintOnPaletteChange> {
  @override
  void didUpdateWidget(RepaintOnPaletteChange oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.version != widget.version) {
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (!mounted) return;
        void mark(Element e) {
          e.markNeedsBuild();
          e.visitChildren(mark);
        }

        (context as Element).visitChildren(mark);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Message that must survive an AuthScreen rebuild (e.g. failed profile creation).
final ValueNotifier<String?> kAuthNotice = ValueNotifier<String?>(null);

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (BuildContext context, AsyncSnapshot<User?> snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return SplashScreen(message: tx('Loading TherapyBuddy…'));
        }
        final User? user = snap.data;
        if (user == null) return const AuthScreen();
        // currentUser always carries the freshest emailVerified flag after a reload().
        final User live = FirebaseAuth.instance.currentUser ?? user;
        if (!live.emailVerified) {
          return VerifyEmailScreen(
            key: ValueKey<String>('verify-${live.uid}'),
            user: live,
            onRefreshed: () {
              if (mounted) setState(() {});
            },
          );
        }
        return ProfileLoader(key: ValueKey<String>(user.uid), uid: user.uid);
      },
    );
  }
}

/// Streams users/{uid}; the role stored there decides which portal opens.
class ProfileLoader extends StatelessWidget {
  const ProfileLoader({super.key, required this.uid});

  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: Repo.users.doc(uid).snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snap) {
        if (snap.hasError) {
          return SplashScreen(message: txf('Could not load your profile.\n{0}', <Object?>[friendlyError(snap.error, where: 'profile')]), showLogout: true, error: true);
        }
        final DocumentSnapshot<Map<String, dynamic>>? doc = snap.data;
        if (doc == null || !doc.exists) {
          return SplashScreen(message: tx('Setting up your account…'), showLogout: true);
        }
        UserProfile profile = UserProfile.fromDoc(doc);
        // The signed-in admin account is ALWAYS the admin, whatever the Firestore e-mail / role fields say.
        final String authEmail = (FirebaseAuth.instance.currentUser?.email ?? '').trim().toLowerCase();
        if (authEmail == kAdminEmail.trim().toLowerCase() && !profile.isAdmin) {
          profile = profile.withEmail(kAdminEmail);
        }
        return ProfileScope(profile: profile, child: const HomeShell());
      },
    );
  }
}

/// Shown instead of the app while the signed-in account's e-mail address is not verified.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.user, required this.onRefreshed});

  final User user;
  final VoidCallback onRefreshed;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  static const int _cooldownSeconds = 30;

  Timer? _timer;
  int _cooldown = _cooldownSeconds; // a verification e-mail was just sent (or is about to be requested)
  bool _checking = false;
  bool _sending = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _startCooldown(); // a verification e-mail was just sent (registration) or can be re-sent after the cooldown
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Restarts the resend cooldown. Call it inside setState() once the screen is built.
  void _startCooldown() {
    _timer?.cancel();
    _cooldown = _cooldownSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        if (_cooldown > 0) _cooldown--;
        if (_cooldown <= 0) t.cancel();
      });
    });
  }

  Future<void> _refresh() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    try {
      await FirebaseAuth.instance.currentUser?.reload();
      final User? fresh = FirebaseAuth.instance.currentUser;
      if (fresh != null && fresh.emailVerified) {
        // Firestore rules read the email_verified claim from the ID token: force a new token now.
        await fresh.getIdToken(true);
        widget.onRefreshed();
        return;
      }
      if (mounted) {
        setState(() {
          _messageIsError = true;
          _message = trG('Your email is not verified yet. Open the link in the email we sent, then tap this button again.',
              'لم يتم تأكيد بريدك الإلكتروني بعد. افتح الرابط في الرسالة التي أرسلناها ثم اضغط هذا الزر مرة أخرى.');
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _messageIsError = true;
          _message = authError(e);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messageIsError = true;
          _message = friendlyError(e, where: 'auth');
        });
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    if (_sending || _cooldown > 0) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    try {
      await (FirebaseAuth.instance.currentUser ?? widget.user).sendEmailVerification();
      if (mounted) {
        setState(() {
          _messageIsError = false;
          _message = trG('Verification email sent. Please check your inbox and spam folder.',
              'تم إرسال رسالة التحقق. يرجى مراجعة صندوق الوارد ومجلد الرسائل غير المرغوب فيها.');
          _startCooldown();
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() {
          _messageIsError = true;
          _message = authError(e);
          _startCooldown();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messageIsError = true;
          _message = friendlyError(e, where: 'auth');
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final String email = widget.user.email ?? '';
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[kBgTop, kBgBottom]),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: kNavy, borderRadius: BorderRadius.circular(20)),
                    child: const Icon(Icons.healing, color: Colors.white, size: 36),
                  ),
                ),
                const SizedBox(height: 18),
                Panel(
                  title: trG('Verify your email', 'تأكيد بريدك الإلكتروني'),
                  icon: Icons.mark_email_unread_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        trG('We sent a verification link to:', 'أرسلنا رابط تأكيد إلى:'),
                        style: TextStyle(color: kInk, fontSize: 14, height: 1.45),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        email,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(color: kPrimary, fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        trG('Open the email and tap the link, then come back here and press “I’ve verified my email”. If you cannot find it, check your spam / junk folder.',
                            'افتح الرسالة واضغط على الرابط، ثم عد إلى هنا واضغط «لقد أكدت بريدي». إذا لم تجدها فتحقق من مجلد الرسائل غير المرغوب فيها.'),
                        style: TextStyle(color: kMuted, fontSize: 13, height: 1.45),
                      ),
                      if (_message != null) ...<Widget>[
                        const SizedBox(height: 12),
                        Text(
                          _message!,
                          style: TextStyle(color: _messageIsError ? kRed : kGreen, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _checking ? null : _refresh,
                        icon: _checking
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                              )
                            : const Icon(Icons.refresh),
                        label: Text(trG('I’ve verified my email / Refresh', 'لقد أكدت بريدي / تحديث')),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: (_sending || _cooldown > 0) ? null : _resend,
                        icon: _sending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
                            : const Icon(Icons.send_outlined),
                        label: Text(_cooldown > 0
                            ? txf(trG('Resend verification email ({0}s)', 'إعادة إرسال رسالة التحقق ({0} ث)'), <Object?>[_cooldown])
                            : trG('Resend verification email', 'إعادة إرسال رسالة التحقق')),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => FirebaseAuth.instance.signOut(),
                        icon: const Icon(Icons.logout),
                        label: Text(tx('Sign out')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, required this.message, this.showLogout = false, this.error = false});

  final String message;
  final bool showLogout;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[kBgTop, kBgBottom]),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: kNavy, borderRadius: BorderRadius.circular(20)),
              child: const Icon(Icons.healing, color: Colors.white, size: 36),
            ),
            const SizedBox(height: 18),
            if (!error) const CircularProgressIndicator(color: kPrimary),
            const SizedBox(height: 16),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(color: error ? kRed : kInk, fontWeight: FontWeight.w700, fontSize: 15)),
            if (showLogout) ...<Widget>[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => FirebaseAuth.instance.signOut(),
                icon: const Icon(Icons.logout),
                label: Text(tx('Sign out')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Hides the character counter of length-capped text fields.
Widget? noCounter(BuildContext context, {required int currentLength, required bool isFocused, required int? maxLength}) => null;

String authError(FirebaseAuthException e) {
  switch (e.code) {
    case 'invalid-email':
      return tx('That email address is not valid.');
    case 'user-not-found':
    case 'wrong-password':
    case 'invalid-credential':
      return tx('Incorrect email or password.');
    case 'email-already-in-use':
      return tx('An account with this email already exists. Try logging in.');
    case 'weak-password':
      return trG('Password is too weak — use at least 8 characters with upper-case, lower-case and a digit.',
          'كلمة المرور ضعيفة — استخدم 8 أحرف على الأقل مع حرف كبير وحرف صغير ورقم.');
    case 'user-disabled':
      return tx('This account has been disabled.');
    case 'too-many-requests':
      return tx('Too many attempts. Please wait a moment and try again.');
    case 'network-request-failed':
      return tx('Network error — check your internet connection.');
    case 'operation-not-allowed':
      return tx('Email/password sign-in is not enabled in the Firebase console.');
    default:
      debugPrint('[TherapyBuddy] auth error: ${e.code} ${e.message}');
      return trG('Authentication failed. Please try again.', 'فشلت المصادقة. حاول مرة أخرى.');
  }
}

// =============================================================================
// LOGIN / REGISTER SCREEN
// =============================================================================

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _pass = TextEditingController();
  final TextEditingController _inviteCode = TextEditingController();
  bool _isLogin = true;
  bool _busy = false;
  bool _obscure = true;
  String _role = 'patient';
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _error = kAuthNotice.value;
    kAuthNotice.value = null;
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _pass.dispose();
    _inviteCode.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, IconData icon, {Widget? suffix}) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: kPrimary),
      suffixIcon: suffix,
      filled: true,
      fillColor: kPanelBg,
      border: b(kBorder),
      enabledBorder: b(kBorder),
      focusedBorder: b(kPrimary, 2),
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    final String name = sanitizeInput(_name.text, maxLen: 60);
    final String email = sanitizeInput(_email.text, maxLen: 254);
    final String pass = _pass.text;

    String? problem;
    if (!_isLogin && name.length < 2) {
      problem = tx('Please enter your full name.');
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      problem = tx('Please enter a valid email address.');
    } else if (_isLogin && pass.length < 6) {
      problem = tx('Password must be at least 6 characters.');
    } else if (!_isLogin && !RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d).{8,}$').hasMatch(pass)) {
      problem = trG('Password must be at least 8 characters and include an upper-case letter, a lower-case letter and a digit.',
          'يجب أن تتكون كلمة المرور من 8 أحرف على الأقل وتشمل حرفاً كبيراً وحرفاً صغيراً ورقماً.');
    } else if (pass.length > 128) {
      problem = trG('Password is too long (max 128 characters).', 'كلمة المرور طويلة جداً (الحد 128 حرفاً).');
    }
    if (problem != null) {
      setState(() {
        _error = problem;
        _info = null;
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final FirebaseAuth auth = FirebaseAuth.instance;
    try {
      if (_isLogin) {
        await auth.signInWithEmailAndPassword(email: email, password: pass);
      } else {
        final UserCredential cred = await auth.createUserWithEmailAndPassword(email: email, password: pass);
        final User user = cred.user!;

        // Deletes the just-created Auth account (never leave one without a profile) and shows [msg] on the login screen.
        Future<void> rejectRegistration(String msg) async {
          kAuthNotice.value = msg; // survives the AuthScreen rebuild caused by the brief sign-in
          try {
            await user.delete();
          } catch (e) {
            debugPrint('[TherapyBuddy] could not delete rejected account: $e');
          }
          if (mounted) {
            kAuthNotice.value = null;
            setState(() {
              _error = msg;
              _info = null;
            });
          }
        }

        String? codeProof; // the typed invite code, sent to firestore.rules as proof (validated on the SERVER only)
        if (_role == 'therapist') {
          final String normalizedEmail = email.trim().toLowerCase();
          bool preApproved = normalizedEmail == kAdminEmail.trim().toLowerCase();
          if (!preApproved) {
            try {
              // Rules only let a user read the invite document of their OWN e-mail address.
              final DocumentSnapshot<Map<String, dynamic>> invite = await Repo.therapistInvites.doc(normalizedEmail).get();
              preApproved = invite.exists;
            } catch (e) {
              debugPrint('[TherapyBuddy] therapist invite check failed: $e');
              preApproved = false;
            }
          }
          if (!preApproved) {
            final String entered = Repo.normalizeInviteCode(sanitizeInput(_inviteCode.text, maxLen: 64));
            if (entered.isEmpty) {
              await rejectRegistration(trG(
                  'Therapist registration requires admin approval. Enter a valid invite code or ask the administrator to authorize your email.',
                  'التسجيل كأخصائي يتطلب موافقة الإدارة. أدخل رمز دعوة صحيحاً أو اطلب من المسؤول اعتماد بريدك الإلكتروني.'));
              return;
            }
            codeProof = entered;
          }
        }

        try {
          await Repo.createProfile(uid: user.uid, name: name, email: email, role: _role, inviteCode: codeProof);
        } on FirebaseException catch (e) {
          debugPrint('[TherapyBuddy] profile creation failed: ${e.code} ${e.message}');
          if (_role == 'therapist' && e.code == 'permission-denied') {
            await rejectRegistration(trG(
                'The invite code is invalid or admin approval is required. Check the code with your administrator or ask them to authorize your email.',
                'رمز الدعوة غير صحيح أو أن موافقة المسؤول مطلوبة. تأكد من الرمز مع المسؤول أو اطلب منه اعتماد بريدك الإلكتروني.'));
          } else {
            await rejectRegistration(trG('Could not save your profile. Please try registering again.', 'تعذر حفظ ملفك. حاول التسجيل مرة أخرى.'));
          }
          return;
        } catch (e) {
          debugPrint('[TherapyBuddy] profile creation failed: $e');
          await rejectRegistration(trG('Could not save your profile. Please try registering again.', 'تعذر حفظ ملفك. حاول التسجيل مرة أخرى.'));
          return;
        }

        // The profile exists now. Everything below is best-effort and must never delete the account.
        if (codeProof != null) {
          // The code was only needed as proof for firestore.rules at creation time: don't keep it on the profile.
          try {
            await Repo.clearInviteCodeField(user.uid);
          } catch (e) {
            debugPrint('[TherapyBuddy] could not clear inviteCode field: $e');
          }
        }
        try {
          await user.updateDisplayName(name);
        } catch (e) {
          debugPrint('[TherapyBuddy] could not set display name: $e');
        }
        try {
          await user.sendEmailVerification();
        } catch (e) {
          // The verification screen has a "Resend" button, so this is not fatal.
          debugPrint('[TherapyBuddy] could not send verification email: $e');
        }
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = authError(e));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, where: 'auth'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final String email = _email.text.trim();
    if (email.isEmpty) {
      setState(() {
        _error = tx('Enter your email above first, then tap “Forgot password?”.');
        _info = null;
      });
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) {
        setState(() {
          _error = null;
          _info = txf('Password-reset email sent to {0}.', <Object?>[email]);
        });
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = authError(e));
    }
  }

  Widget _roleCard(String role, IconData icon, String title, String subtitle) {
    final bool sel = _role == role;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _busy ? null : () => setState(() => _role = role),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: sel ? kIce : kPanelBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: sel ? kPrimary : kBorder, width: sel ? 2 : 1),
            ),
            child: Column(
              children: <Widget>[
                Icon(icon, color: sel ? kPrimary : kMuted, size: tbIcon(context, 28)),
                const SizedBox(height: 6),
                Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: sel ? kAccent : kInk)),
                Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[kBgTop, kBgBottom]),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: kNavy,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const <BoxShadow>[BoxShadow(color: Color(0x330B3D91), blurRadius: 20, offset: Offset(0, 8))],
                    ),
                    child: const Icon(Icons.healing, color: Colors.white, size: 38),
                  ),
                  const SizedBox(height: 12),
                  Text(tx('TherapyBuddy'),
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: kAccent)),
                  Text(tx('Accessible AI Rehab & Progress Tracker'), style: TextStyle(color: kMuted, fontSize: 13.5)),
                  const SizedBox(height: 22),
                  Panel(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            choicePill(
                              label: tx('Log in'),
                              selected: _isLogin,
                              onTap: _busy ? null : () => setState(() {
                                    _isLogin = true;
                                    _error = null;
                                    _info = null;
                                  }),
                            ),
                            const SizedBox(width: 10),
                            choicePill(
                              label: tx('Create account'),
                              selected: !_isLogin,
                              onTap: _busy ? null : () => setState(() {
                                    _isLogin = false;
                                    _error = null;
                                    _info = null;
                                  }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Text(_isLogin ? tx('Welcome back 👋') : tx('Create your account'),
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: kInk)),
                        const SizedBox(height: 4),
                        Text(
                          _isLogin
                              ? tx('Log in to continue your recovery programme.')
                              : tx('Choose your role to get the right portal.'),
                          style: TextStyle(color: kMuted, fontSize: 13),
                        ),
                        const SizedBox(height: 18),
                        if (!_isLogin) ...<Widget>[
                          TextField(
                            controller: _name,
                            maxLength: 60,
                            buildCounter: noCounter,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            decoration: _dec(tx('Full name'), Icons.person_outline),
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextField(
                          controller: _email,
                          maxLength: 254,
                          buildCounter: noCounter,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const <String>[AutofillHints.email],
                          decoration: _dec(tx('Email'), Icons.mail_outline),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _pass,
                          maxLength: 128,
                          buildCounter: noCounter,
                          obscureText: _obscure,
                          onSubmitted: (_) => _submit(),
                          autofillHints: <String>[_isLogin ? AutofillHints.password : AutofillHints.newPassword],
                          decoration: _dec(
                            tx('Password'),
                            Icons.lock_outline,
                            suffix: IconButton(
                              tooltip: _obscure ? tx('Show password') : tx('Hide password'),
                              style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: kMuted),
                              onPressed: () => setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                            ),
                          ),
                        ),
                        if (!_isLogin) ...<Widget>[
                          const SizedBox(height: 18),
                          Text(tx('I am a…'), style: TextStyle(fontWeight: FontWeight.w800, color: kInk)),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              _roleCard('patient', Icons.accessibility_new, tx('Patient'), tx('Exercise, track & book')),
                              const SizedBox(width: 12),
                              _roleCard('therapist', Icons.medical_services, tx('Therapist'), tx('Monitor patients')),
                            ],
                          ),
                          if (_role == 'therapist') ...<Widget>[
                            const SizedBox(height: 14),
                            TextField(
                              controller: _inviteCode,
                              maxLength: 64,
                              buildCounter: noCounter,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submit(),
                              decoration: _dec(trG('Therapist invite code', 'رمز دعوة الأخصائي'), Icons.vpn_key_outlined),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              trG('Enter the code from your administrator — not needed if your email was already approved.',
                                  'أدخل الرمز الذي حصلت عليه من المسؤول — غير مطلوب إذا تم اعتماد بريدك مسبقاً.'),
                              style: TextStyle(color: kMuted, fontSize: 12),
                            ),
                          ],
                        ],
                        if (_isLogin)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              style: TextButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: kPrimary,
                                minimumSize: const Size(0, 36),
                              ),
                              child: Text(tx('Forgot password?')),
                            ),
                          ),
                        if (_error != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: kRed),
                            ),
                            child: Row(
                              children: <Widget>[
                                const Icon(Icons.error_outline, color: kRed, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(_error!,
                                      style: const TextStyle(color: kRed, fontWeight: FontWeight.w700, fontSize: 13)),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_info != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F5E9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: kGreen),
                            ),
                            child: Text(_info!,
                                style: const TextStyle(color: kGreen, fontWeight: FontWeight.w700, fontSize: 13)),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _busy ? null : _submit,
                          icon: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                                )
                              : Icon(_isLogin ? Icons.login : Icons.person_add),
                          label: Text(_busy ? tx('Please wait…') : (_isLogin ? tx('Log in') : tx('Create account'))),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// HOME SHELL (role-based)
// =============================================================================

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _streakSyncStarted = false;
  bool _adminPatientView = false; // admin only: false = Admin/Doctor Dashboard, true = Patient Portal

  @override
  Widget build(BuildContext context) {
    final AppState app = AppScope.of(context);
    final UserProfile me = ProfileScope.of(context);
    // The admin opens the dashboard by default and can switch to the Patient Portal; everyone else follows the role.
    final bool doctor = me.isAdmin ? !_adminPatientView : me.isTherapist;
    // A stored streak that has lapsed (no session today / yesterday) is written back as 0.
    if (!doctor && !_streakSyncStarted && me.streakDays > 0 && me.effectiveStreak == 0) {
      _streakSyncStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Repo.expireStreak(me.uid).catchError((Object e) {
          debugPrint('[TherapyBuddy] streak expiry sync failed: $e');
        });
      });
    }
    return Scaffold(
      appBar: _buildAppBar(context, app, me, doctor),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[kBgTop, kBgBottom],
          ),
        ),
        child: SizedBox.expand(
          child: doctor
              ? const DoctorDashboard()
              : IndexedStack(
                  index: _tab,
                  // The tabs stay mounted: CoachTab is told when it is hidden so it releases camera + microphone.
                  children: <Widget>[CoachTab(isActive: _tab == 0), const ProgressTab(), const ChatTab()],
                ),
        ),
      ),
      bottomNavigationBar: doctor
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (int i) => setState(() => _tab = i),
              destinations: <Widget>[
                NavigationDestination(
                  icon: Icon(Icons.videocam_outlined, size: tbIcon(context, 24)),
                  selectedIcon: Icon(Icons.videocam, size: tbIcon(context, 24), color: kAccent),
                  label: tx('AI Coach'),
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_outlined, size: tbIcon(context, 24)),
                  selectedIcon: Icon(Icons.insights, size: tbIcon(context, 24), color: kAccent),
                  label: tx('Progress & Booking'),
                ),
                NavigationDestination(
                  icon: Icon(Icons.chat_bubble_outline, size: tbIcon(context, 24)),
                  selectedIcon: Icon(Icons.chat_bubble, size: tbIcon(context, 24), color: kAccent),
                  label: tx('Rehab Chat'),
                ),
              ],
            ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, AppState app, UserProfile me, bool doctor) {
    final double width = MediaQuery.sizeOf(context).width;
    final bool senior = app.isSeniorMode;
    final bool compact = width < (senior ? 1280 : 1000);
    final bool tiny = width < 480;
    final bool mobile = width < 600; // phones: mode toggles + logout move into one popup menu

    final Widget seniorToggle = compact
        ? IconButton(
            tooltip: senior ? tx('Senior Mode: ON (tap to turn off)') : tx('Turn on Senior-Friendly Mode'),
            onPressed: app.toggleSeniorMode,
            icon: Icon(senior ? Icons.elderly : Icons.accessibility_new, size: tbIcon(context, 22)),
          )
        : FilledButton.icon(
            onPressed: app.toggleSeniorMode,
            style: FilledButton.styleFrom(
              side: BorderSide(color: senior ? kAmber : Colors.white38, width: 2),
            ),
            icon: Icon(senior ? Icons.elderly : Icons.accessibility_new, size: tbIcon(context, 20)),
            label: Text(senior ? tx('Senior Mode: ON') : tx('Senior Mode: OFF')),
          );

    final bool dark = app.isDarkMode;
    final Widget darkToggle = compact
        ? IconButton(
            tooltip: dark ? tx('Switch to Light Mode') : tx('Switch to Dark Mode'),
            onPressed: app.toggleDarkMode,
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode, size: tbIcon(context, 22)),
          )
        : FilledButton.icon(
            onPressed: app.toggleDarkMode,
            style: FilledButton.styleFrom(side: const BorderSide(color: Colors.white38, width: 2)),
            icon: Icon(dark ? Icons.light_mode : Icons.dark_mode, size: tbIcon(context, 20)),
            label: Text(dark ? tx('Light Mode') : tx('Dark Mode')),
          );

    final Color langFg = dark ? Colors.black : Colors.white;
    final Widget langToggle = compact
        ? IconButton(
            tooltip: app.isArabic ? tx('Switch to English') : tx('التبديل إلى العربية'),
            onPressed: app.toggleLanguage,
            icon: Text(app.isArabic ? tx('EN') : tx('عربي'), style: TextStyle(color: langFg, fontWeight: FontWeight.w900, fontSize: 14)),
          )
        : FilledButton(
            onPressed: app.toggleLanguage,
            style: FilledButton.styleFrom(side: const BorderSide(color: Colors.white38, width: 2)),
            child: Text(app.isArabic ? tx('EN') : tx('عربي'), style: const TextStyle(fontWeight: FontWeight.w900)),
          );

    final Widget logout = compact
        ? IconButton(
            tooltip: txf('Log out ({0})', <Object?>[me.name]),
            onPressed: () => FirebaseAuth.instance.signOut(),
            icon: Icon(Icons.logout, size: tbIcon(context, 22)),
          )
        : FilledButton.icon(
            onPressed: () => FirebaseAuth.instance.signOut(),
            style: FilledButton.styleFrom(
              side: const BorderSide(color: Colors.white38, width: 2),
            ),
            icon: Icon(Icons.logout, size: tbIcon(context, 20)),
            label: Text(tx('Logout')),
          );

    // Admin only: quick switch between the Admin/Doctor Dashboard and the Patient Portal.
    final Widget? adminViewToggle = !me.isAdmin
        ? null
        : (compact
            ? IconButton(
                tooltip: doctor ? trG('Switch to Patient View', 'التبديل لوضع المريض') : trG('Switch to Admin View', 'التبديل لوضع الأدمن'),
                onPressed: () => setState(() => _adminPatientView = !_adminPatientView),
                icon: Icon(doctor ? Icons.person : Icons.admin_panel_settings, size: tbIcon(context, 22)),
              )
            : FilledButton.icon(
                onPressed: () => setState(() => _adminPatientView = !_adminPatientView),
                style: FilledButton.styleFrom(side: const BorderSide(color: Colors.white38, width: 2)),
                icon: Icon(doctor ? Icons.person : Icons.admin_panel_settings, size: tbIcon(context, 20)),
                label: Text(doctor ? trG('Patient', 'مريض') : trG('Admin', 'أدمن')),
              ));

    // Phone layout: Senior Mode / Dark Mode / Language / Logout live in ONE popup menu.
    Widget menuRow(IconData icon, String label, {Color? color}) => Row(
          children: <Widget>[
            Icon(icon, size: 22, color: color ?? kInk),
            const SizedBox(width: 12),
            Flexible(child: Text(label, style: TextStyle(color: color ?? kInk, fontWeight: FontWeight.w600))),
          ],
        );
    final Widget mobileMenu = PopupMenuButton<String>(
      tooltip: trG('Menu', 'القائمة'),
      color: kPanelBg,
      icon: Icon(Icons.more_vert, color: Colors.white, size: tbIcon(context, 26)),
      onSelected: (String v) {
        switch (v) {
          case 'senior':
            app.toggleSeniorMode();
            break;
          case 'dark':
            app.toggleDarkMode();
            break;
          case 'lang':
            app.toggleLanguage();
            break;
          case 'admin_view':
            setState(() => _adminPatientView = !_adminPatientView);
            break;
          case 'logout':
            FirebaseAuth.instance.signOut();
            break;
        }
      },
      itemBuilder: (BuildContext ctx) => <PopupMenuEntry<String>>[
        if (me.isAdmin)
          PopupMenuItem<String>(
            value: 'admin_view',
            child: menuRow(
              doctor ? Icons.person : Icons.admin_panel_settings,
              doctor ? trG('Switch to Patient View', 'التبديل لوضع المريض') : trG('Switch to Admin View', 'التبديل لوضع الأدمن'),
            ),
          ),
        PopupMenuItem<String>(
          value: 'senior',
          child: menuRow(senior ? Icons.elderly : Icons.accessibility_new,
              senior ? tx('Senior Mode: ON') : tx('Senior Mode: OFF')),
        ),
        PopupMenuItem<String>(
          value: 'dark',
          child: menuRow(dark ? Icons.light_mode : Icons.dark_mode, dark ? tx('Light Mode') : tx('Dark Mode')),
        ),
        PopupMenuItem<String>(
          value: 'lang',
          child: menuRow(Icons.language, app.isArabic ? tx('Switch to English') : tx('التبديل إلى العربية')),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'logout',
          child: menuRow(Icons.logout, txf('Log out ({0})', <Object?>[me.name]), color: kRed),
        ),
      ],
    );

    return AppBar(
      backgroundColor: kBarBg,
      foregroundColor: Colors.white,
      shape: Border(bottom: BorderSide(color: kDark ? const Color(0xFF2E2E2E) : Colors.transparent)),
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: senior ? 86 : (mobile ? 60 : 70),
      titleSpacing: mobile ? 10 : 16,
      title: Row(
        children: <Widget>[
          Container(
            padding: EdgeInsets.all(mobile ? 6 : 8),
            decoration: BoxDecoration(
              color: const Color(0x26FFFFFF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.healing, color: Colors.white, size: tbIcon(context, mobile ? 20 : 24)),
          ),
          SizedBox(width: mobile ? 8 : 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  tx('TherapyBuddy'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: mobile ? 17 : 20),
                ),
                if (!compact)
                  Text(
                    doctor
                        ? txf('Doctor Dashboard · {0}', <Object?>[me.name])
                        : txf('Patient Portal · {0}', <Object?>[me.name]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: mobile
          ? <Widget>[
              if (!doctor) StreakPill(days: me.effectiveStreak, compact: true),
              const SizedBox(width: 2),
              mobileMenu,
              const SizedBox(width: 4),
            ]
          : <Widget>[
              if (!doctor) ...<Widget>[
                StreakPill(days: me.effectiveStreak, compact: tiny),
                const SizedBox(width: 10),
              ],
              if (adminViewToggle != null) ...<Widget>[
                adminViewToggle,
                const SizedBox(width: 10),
              ],
              seniorToggle,
              const SizedBox(width: 10),
              darkToggle,
              const SizedBox(width: 10),
              langToggle,
              const SizedBox(width: 10),
              logout,
              const SizedBox(width: 16),
            ],
    );
  }
}

class StreakPill extends StatelessWidget {
  const StreakPill({super.key, required this.days, required this.compact});

  final int days;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tx('Daily streak — grows each time you save a session'),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 6 : 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: <Color>[Color(0xFFFF9800), Color(0xFFFF3D00)]),
          borderRadius: BorderRadius.circular(40),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x55FF5722), blurRadius: 12, offset: Offset(0, 3)),
          ],
        ),
        child: Text(
          compact ? '🔥 $days' : txf('🔥 Streak: {0} Days', <Object?>[days]),
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
        ),
      ),
    );
  }
}