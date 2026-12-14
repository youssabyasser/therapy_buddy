// =============================================================================
// TherapyBuddy — app_services.dart
// Firestore repository (incl. therapistInvites), Groq REST helpers, JS / MediaPipe / Speech bridges and the PDF report builder.
// (Verbatim split of the original single-file lib/main.dart.)
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js' as js;
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'app_core.dart';
import 'patient_screens.dart';

/// Groq API key (https://console.groq.com/keys). Pass it at build time instead of editing code:
///   flutter build web --release --dart-define=GROQ_API_KEY=gsk_your_key
/// No key is stored in the source: the defaultValue is intentionally empty so a key can
/// never leak through the repository. Always pass it with --dart-define=GROQ_API_KEY=...
/// NOTE: any key used from a web client ends up inside the compiled JavaScript; for real
/// production use, route AI calls through a server-side proxy (e.g. a Cloud Function).
/// (Helper names keep the legacy "Gemini" prefix so the rest of the app is untouched.)
/// While it is left as the placeholder the chatbot and clinical summary fall
/// back to the built-in rule-based answers, so the app keeps working.
const String kGeminiApiKey = String.fromEnvironment('GROQ_API_KEY', defaultValue: '');
const String kGeminiModel = 'openai/gpt-oss-20b';
const String kGroqEndpoint = 'https://therapybuddy-ai.youssabyasser3.workers.dev/openai/v1/chat/completions';
/// Vision-capable Groq model, used only for requests that contain images / video frames
/// (per console.groq.com/docs/vision: max 3 images per request).
const String kGroqVisionModel = 'meta-llama/llama-4-scout-17b-16e-instruct';

// =============================================================================
// MEDIAPIPE PLATFORM VIEW + JS BRIDGE
// =============================================================================

const String kMediaPipeViewType = 'mediapipe-view';
const String kVideoElementId = 'webcam-video';
const String kCanvasElementId = 'output-canvas';

/// Registers the HTML view that hosts the hidden webcam <video> and the visible
/// <canvas> MediaPipe draws its skeleton overlay on.
void registerMediaPipeView() {
  ui_web.platformViewRegistry.registerViewFactory(kMediaPipeViewType, (int viewId) {
    final html.DivElement container = html.DivElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.position = 'relative'
      ..style.overflow = 'hidden'
      ..style.backgroundColor = '#0A1424';

    // Hidden (but still decoding) camera source.
    final html.VideoElement video = html.VideoElement()
      ..id = kVideoElementId
      ..autoplay = true
      ..muted = true
      ..setAttribute('playsinline', 'true')
      ..style.position = 'absolute'
      ..style.width = '1px'
      ..style.height = '1px'
      ..style.opacity = '0'
      ..style.pointerEvents = 'none';

    // Visible output canvas.
    final html.CanvasElement canvas = html.CanvasElement(width: 640, height: 480)
      ..id = kCanvasElementId
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'contain'
      ..style.display = 'block';

    container.children.addAll(<html.Element>[video, canvas]);
    return container;
  });
}

bool get mediaPipeAvailable => js.context.hasProperty('startMediaPipe');

/// Latest raw angle for [kind] from window.liveAngles, or null when no person
/// is currently detected / the value is not a number.
double? readLiveAngle(ExerciseKind kind) {
  try {
    if (js.context['isPersonDetected'] != true) return null;
    final dynamic angles = js.context['liveAngles'];
    if (angles is! js.JsObject) return null;
    // Invisible / low-confidence joints must never report a fake 0° angle.
    final dynamic valid = js.context['anglesValid'];
    if (valid is! js.JsObject || valid[kind.name] != true) return null;
    final dynamic v = angles[kind.name];
    if (v is num && v.isFinite) return v.toDouble();
  } catch (_) {}
  return null;
}

void stopMediaPipeSafe() {
  try {
    if (js.context.hasProperty('stopMediaPipe')) {
      js.context.callMethod('stopMediaPipe');
    }
  } catch (_) {}
}

/// Reads a string property from the JS global scope ('' when missing / not a string).
String readJsString(String name) {
  try {
    final dynamic v = js.context[name];
    if (v is String) return v;
  } catch (_) {}
  return '';
}

/// window.framingStatus: 'ok' | 'too_close' | 'low_light' | 'no_person'.
String readFramingStatus() {
  final String v = readJsString('framingStatus');
  return v.isEmpty ? 'ok' : v;
}

/// window.activeSide: 'left' | 'right' ('' when unknown).
String readActiveSide() => readJsString('activeSide');

/// Returns window.lastGesture once and clears it (window.lastGesture = '') so it never double-fires.
/// Gestures older than 4 s (by window.lastGestureTs) are treated as stale and ignored.
String takeJsGesture() {
  try {
    final dynamic g = js.context['lastGesture'];
    if (g is! String || g.isEmpty) return '';
    final dynamic ts = js.context['lastGestureTs'];
    js.context['lastGesture'] = '';
    if (ts is num && ts > 0) {
      final int age = DateTime.now().millisecondsSinceEpoch - ts.toInt();
      if (age > 4000) return '';
    }
    return g;
  } catch (_) {
    return '';
  }
}

bool jsIsListening() {
  try {
    return js.context['isListening'] == true;
  } catch (_) {
    return false;
  }
}

bool get speechAvailable => js.context.hasProperty('startSpeechRecognition');

/// Engine web/index.html is actually using: 'whisper' (handles Arabic + English itself) or 'browser'.
String speechEngine() {
  try {
    final dynamic e = js.context['sttEngine'];
    if (e is String && e.isNotEmpty) return e;
  } catch (_) {}
  return 'browser';
}

void startSpeechSafe(String langCode) {
  try {
    // Enables the Whisper engine in web/index.html (auto-detects Egyptian/Standard Arabic + English).
    if (speechAvailable) js.context.callMethod('startSpeechRecognition', <dynamic>[langCode]);
  } catch (_) {}
}

void stopSpeechSafe() {
  try {
    if (js.context.hasProperty('stopSpeechRecognition')) js.context.callMethod('stopSpeechRecognition');
  } catch (_) {}
}

/// Tap-to-Talk (manual Whisper): starts recording from the microphone. [langCode] is 'ar' or 'en'.
void startManualWhisperSafe(String langCode) {
  try {
    if (js.context.hasProperty('startManualWhisper')) {
      js.context.callMethod('startManualWhisper', <dynamic>[langCode]);
    }
  } catch (e) {
    debugPrint('[TherapyBuddy] startManualWhisper failed: $e');
  }
}

/// Tap-to-Talk (manual Whisper): stops recording and sends the audio to Whisper; the transcript is then
/// available through takeSpeechTranscript().
void stopManualWhisperSafe() {
  try {
    if (js.context.hasProperty('stopManualWhisperAndTranscribe')) {
      js.context.callMethod('stopManualWhisperAndTranscribe');
    }
  } catch (e) {
    debugPrint('[TherapyBuddy] stopManualWhisperAndTranscribe failed: $e');
  }
}

/// Discards a manual recording / pending transcription without sending anything (tab hidden, screen closed).
void cancelManualWhisperSafe() {
  try {
    if (js.context.hasProperty('cancelManualWhisper')) js.context.callMethod('cancelManualWhisper');
  } catch (_) {}
}

/// Tells web/index.html the coach is speaking (true) / finished (false) so speech
/// recognition never transcribes the coach's own voice.
void pauseSpeechForTtsSafe(bool speaking) {
  try {
    if (js.context.hasProperty('pauseSpeechForTts')) {
      js.context.callMethod('pauseSpeechForTts', <dynamic>[speaking]);
    }
  } catch (_) {}
}

/// 'hearing' while the person is talking, 'processing' while a sentence is transcribed, else ''.
String speechActivity() {
  try {
    if (js.context['userSpeaking'] == true) return 'hearing';
    if (js.context['speechProcessing'] == true) return 'processing';
  } catch (_) {}
  return '';
}

/// Live partial text (browser engine only).
String speechInterim() {
  try {
    final dynamic t = js.context['interimSpeechTranscript'];
    if (t is String) return t.trim();
  } catch (_) {}
  return '';
}

/// Reads and clears the last speech error code ('' when none).
String takeSpeechError() {
  try {
    final dynamic e = js.context['speechError'];
    if (e is String && e.isNotEmpty) {
      js.context['speechError'] = '';
      return e;
    }
  } catch (_) {}
  return '';
}

String speechErrorMessage(String code) {
  switch (code) {
    case 'permission_denied':
      return trG('Microphone permission was denied. Allow the microphone in your browser, then tap Talk again.',
          'تم رفض إذن الميكروفون. اسمح بالميكروفون من المتصفح ثم اضغط تحدث مرة أخرى.');
    case 'no_microphone':
    case 'microphone_error':
      return trG('No working microphone was found.', 'لم يتم العثور على ميكروفون يعمل.');
    case 'network':
    case 'timeout':
      return trG('Speech recognition could not reach the network. Check your connection — I will keep trying.',
          'تعذر الوصول للشبكة للتعرف على الصوت. تحقق من الاتصال — سأحاول مرة أخرى.');
    case 'rate_limit':
      return trG('Speech recognition is busy (rate limit). Please wait a moment and speak again.',
          'خدمة التعرف على الصوت مشغولة حالياً. انتظر قليلاً ثم تحدث مرة أخرى.');
    case 'auth':
      return trG('Speech recognition key was rejected; using the browser recogniser instead.',
          'تم رفض مفتاح التعرف على الصوت؛ سأستخدم تعرف المتصفح بدلاً منه.');
    case 'whisper_unavailable':
      return trG('High-accuracy recognition is unavailable; switched to the browser recogniser.',
          'التعرف عالي الدقة غير متاح؛ تم التحويل إلى تعرف المتصفح.');
    case 'unsupported':
      return trG('Speech recognition is not available in this browser — use Chrome or Edge.',
          'التعرف على الصوت غير متاح في هذا المتصفح — استخدم Chrome أو Edge.');
    default:
      return '';
  }
}

/// Returns the latest speech transcript once and clears it ('' when nothing new).
String takeSpeechTranscript() {
  try {
    final dynamic t = js.context['lastSpeechTranscript'];
    if (t is String && t.trim().isNotEmpty) {
      js.context['lastSpeechTranscript'] = '';
      return t.trim();
    }
  } catch (_) {}
  return '';
}

// ---- Browser Web Speech API (window.speechSynthesis) fallback for spoken output ----
bool get browserSpeechAvailable {
  try {
    return js.context.hasProperty('speechSynthesis') && js.context.hasProperty('SpeechSynthesisUtterance');
  } catch (_) {
    return false;
  }
}

// Google Translate TTS fallback state (used when NO Arabic voice exists in the browser).
int _googleTtsGen = 0;
Future<void> _googleTtsChain = Future<void>.value();
html.AudioElement? _googleAudio;
Completer<bool>? _googleAudioDone;
bool _browserVoicesWaited = false;

/// ONE persistent <audio> element that is "unlocked" by a user gesture, so the browser's autoplay policy
/// never blocks the Google Translate TTS fallback later (when playback starts from a timer, not a click).
html.AudioElement? _ttsAudio;
bool _ttsAudioUnlocked = false;

/// Tiny silent WAV (44 bytes of header + 1 sample) used only to unlock audio playback.
const String _kSilentWav =
    'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAQB8AAEAfAAABAAgAZGF0YQAAAAA=';

/// Call from a click handler (Start Set / Talk to Coach): plays a silent clip on the shared audio element.
void unlockAudioPlayback() {
  if (_ttsAudioUnlocked) return;
  try {
    final html.AudioElement a = _ttsAudio ??= html.AudioElement();
    // Google Translate TTS rejects audio requests that carry a Referer header: must be set BEFORE src.
    a.setAttribute('referrerpolicy', 'no-referrer');
    a
      ..src = _kSilentWav
      ..volume = 0.0;
    a.play().then((_) {
      _ttsAudioUnlocked = true;
      a.pause();
      a.volume = 1.0;
    }).catchError((Object _) {
      // Not allowed yet (no real user gesture): try again on the next click.
    });
  } catch (_) {}
}

void browserSpeechCancel() {
  // Stop the Google Translate fallback audio (if any) and release every queued chunk.
  _googleTtsGen++;
  try {
    final html.AudioElement? a = _googleAudio;
    if (a != null) {
      a.pause();
      a.removeAttribute('src');
    }
    final Completer<bool>? c = _googleAudioDone;
    if (c != null && !c.isCompleted) c.complete(false);
  } catch (_) {}
  try {
    if (!browserSpeechAvailable) return;
    (js.context['speechSynthesis'] as js.JsObject).callMethod('cancel');
  } catch (_) {}
}

/// Returns the browser voice list, waiting briefly when it is still loading (Chrome / Edge load the
/// voices asynchronously, so the very first getVoices() call is usually empty).
Future<js.JsArray?> _awaitBrowserVoices(js.JsObject synth, {int maxWaitMs = 2000}) async {
  js.JsArray? read() {
    final dynamic d = synth.callMethod('getVoices');
    if (d is js.JsArray && d.isNotEmpty) return d;
    return null;
  }

  js.JsArray? v = read();
  if (v != null) return v;
  if (_browserVoicesWaited) return null; // already waited once: this browser really has no voices
  int waited = 0;
  while (waited < maxWaitMs) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    waited += 100;
    v = read();
    if (v != null) return v;
  }
  _browserVoicesWaited = true;
  return null;
}

/// Best installed browser voice for [lang] ("ar-EG" ...). Arabic: ar-EG, ar-SA, ar-AE, Google, Microsoft.
js.JsObject? _pickBrowserArabicVoice(js.JsArray voices) {
  js.JsObject? best;
  int bestScore = -1;
  for (int i = 0; i < voices.length; i++) {
    final dynamic v = voices[i];
    if (v is! js.JsObject) continue;
    final String vl = (v['lang'] ?? '').toString().replaceAll('_', '-').toLowerCase();
    final String vn = (v['name'] ?? '').toString();
    final bool arabic = vl.startsWith('ar') || vn.contains('العربية') || vn.toLowerCase().contains('arab');
    if (!arabic) continue;
    int score = 1;
    if (vl.startsWith('ar-eg')) {
      score = 100;
    } else if (vl.startsWith('ar-sa')) {
      score = 90;
    } else if (vl.startsWith('ar-ae')) {
      score = 80;
    } else if (vn.contains('Google العربية') || vn.contains('Google Arabic')) {
      score = 70;
    } else if (vn.contains('Microsoft')) {
      score = 60;
    }
    if (score > bestScore) {
      bestScore = score;
      best = v;
    }
  }
  return best;
}

/// True when window.speechSynthesis has an installed Arabic voice (waits briefly for voices to load).
Future<bool> browserHasArabicVoice() async {
  try {
    if (!browserSpeechAvailable) return false;
    final js.JsObject synth = js.context['speechSynthesis'] as js.JsObject;
    final js.JsArray? voices = await _awaitBrowserVoices(synth);
    if (voices == null) return false;
    return _pickBrowserArabicVoice(voices) != null;
  } catch (_) {
    return false;
  }
}

/// Splits [text] into pieces of at most [maxLen] characters, preferring sentence / phrase boundaries.
List<String> chunkForTts(String text, {int maxLen = 180}) {
  final List<String> out = <String>[];
  // No regex look-behind (unsupported on older Safari): match "phrase + trailing punctuation" instead.
  final List<String> sentences = RegExp(r'[^\.\!\?\u061F\u061B\u060C,;:\n]+[\.\!\?\u061F\u061B\u060C,;:\n]*')
      .allMatches(text)
      .map((RegExpMatch m) => m.group(0)!.trim())
      .where((String s) => s.isNotEmpty)
      .toList();
  String cur = '';
  void flush() {
    if (cur.trim().isNotEmpty) out.add(cur.trim());
    cur = '';
  }

  for (final String raw in sentences) {
    String s = raw.trim();
    while (s.length > maxLen) {
      // Hard-split an over-long phrase on the last space before the limit.
      int cut = s.lastIndexOf(' ', maxLen);
      if (cut <= 0) cut = maxLen;
      if (cur.isNotEmpty) flush();
      out.add(s.substring(0, cut).trim());
      s = s.substring(cut).trim();
    }
    if (s.isEmpty) continue;
    if (cur.isEmpty) {
      cur = s;
    } else if (cur.length + 1 + s.length <= maxLen) {
      cur = '$cur $s';
    } else {
      flush();
      cur = s;
    }
  }
  flush();
  return out;
}

/// Plays one audio URL and completes true when it ends, false on error / cancel / timeout.
Future<bool> _playAudioUrl(String url, int gen) async {
  final html.AudioElement audio = _ttsAudio ??= html.AudioElement();
  // Google Translate TTS rejects audio requests that carry a Referer header: must be set BEFORE src.
  audio.setAttribute('referrerpolicy', 'no-referrer');
  audio
    ..src = url
    ..preload = 'auto'
    ..volume = 1.0;
  final Completer<bool> done = Completer<bool>();
  _googleAudio = audio;
  _googleAudioDone = done;
  final StreamSubscription<html.Event> endSub = audio.onEnded.listen((_) {
    if (!done.isCompleted) done.complete(true);
  });
  final StreamSubscription<html.Event> errSub = audio.onError.listen((_) {
    debugPrint('[TherapyBuddy] audio element error (code ${audio.error?.code}) for $url');
    if (!done.isCompleted) done.complete(false);
  });
  try {
    if (gen != _googleTtsGen) return false;
    await audio.play();
    return await done.future.timeout(const Duration(seconds: 30), onTimeout: () => false);
  } catch (e) {
    debugPrint('[TherapyBuddy] audio playback failed: $e');
    return false;
  } finally {
    await endSub.cancel();
    await errSub.cancel();
    try {
      audio.pause();
    } catch (_) {}
    if (identical(_googleAudio, audio)) _googleAudio = null;
    if (identical(_googleAudioDone, done)) _googleAudioDone = null;
  }
}

/// Speaks [text] through Google Translate TTS (chunks <= 180 chars, played one after another).
/// Reliable Arabic fallback for desktop browsers (Windows Chrome / Edge) that ship no Arabic voice.
Future<bool> googleTranslateSpeak(String text, String langCode) async {
  final int gen = _googleTtsGen;
  final Future<void> prev = _googleTtsChain;
  final Completer<void> mine = Completer<void>();
  _googleTtsChain = mine.future;
  bool anyPlayed = false;
  try {
    await prev;
    final String tl = langCode.toLowerCase().split(RegExp('[-_]')).first;
    for (final String chunk in chunkForTts(text)) {
      if (gen != _googleTtsGen) break; // cancelled / interrupted
      final String url = 'https://translate.googleapis.com/translate_tts?ie=UTF-8&client=tw-ob&tl=$tl&q=${Uri.encodeComponent(chunk)}';
      bool ok = await _playAudioUrl(url, gen);
      if (!ok && gen == _googleTtsGen) {
        // The client=tw-ob URL failed for this chunk: retry it once with client=gtx before giving up.
        debugPrint('[TherapyBuddy] TTS chunk failed with client=tw-ob, retrying with client=gtx');
        final String retryUrl = 'https://translate.googleapis.com/translate_tts?ie=UTF-8&client=gtx&tl=$tl&q=${Uri.encodeComponent(chunk)}';
        ok = await _playAudioUrl(retryUrl, gen);
        if (!ok) debugPrint('[TherapyBuddy] TTS chunk failed with client=gtx as well');
      }
      if (!ok) {
        if (gen != _googleTtsGen) break;
        if (!anyPlayed) return false;
        break;
      }
      anyPlayed = true;
    }
    return anyPlayed || gen != _googleTtsGen;
  } catch (e) {
    debugPrint('[TherapyBuddy] googleTranslateSpeak failed: $e');
    return false;
  } finally {
    if (!mine.isCompleted) mine.complete();
  }
}

int _browserSpeakSeq = 0;

/// Google TTS that can never hang or throw: times out, cancels its audio and returns false.
Future<bool> _safeGoogleSpeak(String text, String langCode) async {
  final int budgetMs = (8000 + text.length * 100).clamp(8000, 40000).toInt();
  try {
    return await googleTranslateSpeak(text, langCode).timeout(Duration(milliseconds: budgetMs));
  } catch (e) {
    debugPrint('[TherapyBuddy] google TTS failed/timeout: $e');
    _googleTtsGen++; // cancels the running chunk loop
    try {
      _googleAudio?.pause();
    } catch (_) {}
    try {
      final Completer<bool>? d = _googleAudioDone;
      if (d != null && !d.isCompleted) d.complete(false);
    } catch (_) {}
    return false;
  }
}

/// Speaks [text] with window.speechSynthesis. For Arabic ([lang] starting with "ar") the best
/// installed voice is chosen (ar-EG > ar-SA > ar-AE > Google / Microsoft Arabic); voices that load
/// asynchronously are awaited. When the browser has NO Arabic voice, or speechSynthesis does not start
/// within 900 ms, the text is spoken through Google Translate TTS on an unlocked <audio> element instead,
/// so the coach is never silent (and never reads Arabic with an English accent).
/// Completes when playback ends. Returns false when nothing could be spoken (so callers can report it).
/// The microphone is ALWAYS un-muted afterwards (finally block + hard timeout).
Future<bool> browserSpeak(String text, String lang, {int maxWaitMs = 40000}) async {
  final bool wantsArabic = lang.toLowerCase().startsWith('ar');
  final int mySeq = ++_browserSpeakSeq;
  // Hard safety net: whatever happens below, the microphone is released after this long.
  final int hardMs = (text.length * 130 + 12000).clamp(12000, maxWaitMs + 12000).toInt();
  final Timer hardRelease = Timer(Duration(milliseconds: hardMs), () {
    if (mySeq == _browserSpeakSeq) pauseSpeechForTtsSafe(false);
  });
  try {
    if (!browserSpeechAvailable) {
      return wantsArabic ? await _safeGoogleSpeak(text, 'ar') : false;
    }
    final js.JsObject synth = js.context['speechSynthesis'] as js.JsObject;
    js.JsObject? arabicVoice;
    if (wantsArabic) {
      final js.JsArray? voices = await _awaitBrowserVoices(synth, maxWaitMs: 2500);
      if (voices != null) arabicVoice = _pickBrowserArabicVoice(voices);
      // No installed Arabic voice (typical for desktop Chrome / Edge): go straight to the audio fallback.
      if (arabicVoice == null) return await _safeGoogleSpeak(text, 'ar');
    }
    final js.JsObject utter = js.JsObject(js.context['SpeechSynthesisUtterance'] as js.JsFunction, <dynamic>[text]);
    utter['lang'] = lang;
    utter['rate'] = 0.9;
    utter['pitch'] = 1.0;
    utter['volume'] = 1.0;
    if (arabicVoice != null) {
      utter['voice'] = arabicVoice;
      utter['lang'] = (arabicVoice['lang'] ?? lang).toString();
    }
    synth.callMethod('speak', <dynamic>[utter]);
    // No JS callbacks: poll synth.speaking for the real end of playback; the estimate is only a safety cap.
    final int capMs = (text.length * 110 + 2500).clamp(1500, maxWaitMs).toInt();
    final Stopwatch sw = Stopwatch()..start();
    bool started = false;
    while (sw.elapsedMilliseconds < capMs) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final bool speaking = synth['speaking'] == true;
      if (speaking) {
        started = true;
      } else if (started) {
        break; // finished
      } else if (sw.elapsedMilliseconds > 900) {
        break; // speechSynthesis never started within 900 ms: do not hang
      }
    }
    if (!started) {
      try {
        synth.callMethod('cancel');
      } catch (_) {}
      if (wantsArabic) {
        // The browser accepted the utterance but produced no sound: use the audible fallback.
        return await _safeGoogleSpeak(text, 'ar');
      }
      return false;
    }
    return true;
  } catch (e) {
    debugPrint('[TherapyBuddy] browserSpeak failed: $e');
    return wantsArabic ? await _safeGoogleSpeak(text, 'ar') : false;
  } finally {
    hardRelease.cancel();
    // The microphone must never stay muted. Skip only if a newer browserSpeak call has taken over.
    if (mySeq == _browserSpeakSeq) pauseSpeechForTtsSafe(false);
  }
}

/// True for an English / Arabic spoken "yes".
bool isYesPhrase(String transcript) {
  final String q = transcript.toLowerCase();
  if (RegExp(r'\b(yes|yeah|yep|yup|ok|okay|sure|please)\b').hasMatch(q)) return true;
  return RegExp('(آه|اه|أه|أيوه|ايوه|أيوا|ايوا|نعم|تمام|موافق)').hasMatch(transcript);
}

// =============================================================================
// FIRESTORE REPOSITORY
// =============================================================================

typedef Q = Query<Map<String, dynamic>>;

// ------------------------------------------------------------ adaptive plan engine
/// What [Repo.saveSession] returns: newly unlocked badges + the automatic plan change (if any).
class SaveSessionResult {
  const SaveSessionResult({required this.badges, this.adjustment});
  final List<BadgeDef> badges;
  final PlanAdjustment? adjustment;
}

/// Evaluates pain / ROM % / difficulty after every saved session and nudges the prescribed
/// reps or target angle in users/{uid}.rehabPlan.{exerciseId} for the NEXT session.
class AdaptivePlanEngine {
  static const int minReps = 5;
  static const int maxReps = 20;
  static const int defaultReps = 10;
  /// Safety cap: an automatic increase never pushes the target more than this above the exercise default.
  static const double maxTargetOverDefault = 15;

  /// Pure decision function (no I/O).
  static PlanAdjustment? evaluate({required SessionLog log, required ExerciseDef ex, RehabRx? current}) {
    final int curReps = clampI(current?.reps ?? defaultReps, 1, 50);
    final double curTarget = current?.target ?? ex.target;

    // ---- too hard / painful -> ease off ----
    if (log.pain >= 7 || log.difficulty == kDiffTooHard) {
      final String reason = log.pain >= 7 ? 'high_pain' : 'too_hard';
      if (curReps > minReps) {
        final int next = clampI((curReps * 0.8).round(), minReps, curReps - 1);
        return PlanAdjustment(exerciseId: ex.id, field: 'reps', from: curReps.toDouble(), to: next.toDouble(), reason: reason);
      }
      final double floor = ex.rest + 10; // never prescribe a target closer than 10° to rest
      final double next = curTarget - 10 < floor ? floor : curTarget - 10;
      if (next < curTarget - 0.5) {
        return PlanAdjustment(exerciseId: ex.id, field: 'target', from: curTarget, to: next, reason: reason);
      }
      return null;
    }

    // ---- comfortable, full range and "too easy" -> progress ----
    if (log.pain <= 3 && log.romPercent >= 95 && log.difficulty == kDiffTooEasy) {
      if (curReps < maxReps) {
        final int next = clampI(curReps + 2, 1, maxReps);
        return PlanAdjustment(exerciseId: ex.id, field: 'reps', from: curReps.toDouble(), to: next.toDouble(), reason: 'too_easy');
      }
      final double cap = clampD(ex.target + maxTargetOverDefault, 0, 180);
      final double next = curTarget + 5 > cap ? cap : curTarget + 5;
      if (next > curTarget + 0.5) {
        return PlanAdjustment(exerciseId: ex.id, field: 'target', from: curTarget, to: next, reason: 'too_easy');
      }
    }
    return null;
  }

  /// Reads the freshest prescription from Firestore (falls back to the in-memory profile) and evaluates.
  static Future<PlanAdjustment?> evaluateFor(UserProfile me, SessionLog log) async {
    final ExerciseDef ex = kExercises.firstWhere((ExerciseDef e) => e.id == log.exerciseId, orElse: () => kDefaultExercise);
    Map<String, RehabRx> plan = me.rehabPlan;
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await Repo.users.doc(me.uid).get();
      plan = parseRehabPlan(snap.data()?['rehabPlan']);
    } catch (_) {}
    return evaluate(log: log, ex: ex, current: plan[ex.id]);
  }

  /// Firestore merge-patch for users/{uid}: changes only the adjusted field and records why.
  static Map<String, dynamic> planPatch(PlanAdjustment a) => <String, dynamic>{
        'rehabPlan': <String, dynamic>{
          a.exerciseId: <String, dynamic>{
            a.field: a.field == 'reps' ? a.to.round() : a.to,
            'adaptReason': a.reason,
            'adaptField': a.field,
            'adaptFrom': a.from,
            'adaptTo': a.to,
            'adaptAt': Timestamp.now(),
          },
        },
      };
}

class Repo {
  static final FirebaseFirestore db = FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> get users => db.collection('users');
  static CollectionReference<Map<String, dynamic>> get sessions => db.collection('sessions');
  static CollectionReference<Map<String, dynamic>> get appointments => db.collection('appointments');
  static CollectionReference<Map<String, dynamic>> get alerts => db.collection('alerts');
  /// Public, minimal 'slot is taken' markers (same id as the appointment). They hold no patient
  /// details, so patients can see which slots are booked without reading each other's appointments.
  static CollectionReference<Map<String, dynamic>> get slotsTaken => db.collection('slotsTaken');
  static DateTime _lastSessionWriteAt = DateTime.fromMillisecondsSinceEpoch(0);

  // ------------------------------------------------------------ queries
  static Q mySessions(String uid) => sessions.where('patientId', isEqualTo: uid);
  static Q allSessions() => sessions.orderBy('timestamp', descending: true).limit(300);
  static Q myAppointments(String uid) => appointments.where('patientId', isEqualTo: uid);
  static Q allUpcomingAppointments() =>
      appointments.where('dateKey', isGreaterThanOrEqualTo: dateKey(DateTime.now()));
  static Q appointmentsOnDays(List<String> keys) => slotsTaken.where('dateKey', whereIn: keys);
  static Q allAlerts() => alerts.orderBy('timestamp', descending: true).limit(100);
  static Q allPatients() => users.where('role', isEqualTo: 'patient');

  // ------------------------------------------------------------ therapist invites (admin approval)
  /// therapistInvites/{normalizedEmail}: written ONLY by the admin (enforced in firestore.rules).
  static CollectionReference<Map<String, dynamic>> get therapistInvites => db.collection('therapistInvites');

  static Future<bool> isTherapistApproved(String email) async {
    final String normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail == kAdminEmail.trim().toLowerCase()) return true;
    final DocumentSnapshot<Map<String, dynamic>> snap = await therapistInvites.doc(normalizedEmail).get();
    return snap.exists;
  }

  static Stream<QuerySnapshot<Map<String, dynamic>>> therapistInvitesStream() =>
      therapistInvites.orderBy('createdAt', descending: true).snapshots();

  static Future<void> approveTherapist(String email, String approvedBy) {
    final String normalizedEmail = email.trim().toLowerCase();
    return therapistInvites.doc(normalizedEmail).set(<String, dynamic>{
      'email': normalizedEmail,
      'approvedBy': approvedBy,
      'createdAt': Timestamp.now(),
    });
  }

  static Future<void> revokeTherapist(String email) => therapistInvites.doc(email.trim().toLowerCase()).delete();

  // ------------------------------------------------------------ therapist invite CODE (admin-managed)
  /// appConfig/therapistAccess = { code: '...', enabled: true }.
  /// Readable AND writable ONLY by the admin (firestore.rules). The code is never read by regular clients:
  /// a registering therapist just sends the code they typed inside users/{uid}.inviteCode and
  /// firestore.rules compares it with this document on the SERVER.
  static DocumentReference<Map<String, dynamic>> get therapistAccessDoc =>
      db.collection('appConfig').doc('therapistAccess');

  static Stream<DocumentSnapshot<Map<String, dynamic>>> therapistAccessStream() => therapistAccessDoc.snapshots();

  /// Normalises a code the same way for saving and checking (trimmed, no inner line breaks).
  static String normalizeInviteCode(String raw) => raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static Future<void> saveTherapistAccessCode(String code, {bool enabled = true}) {
    return therapistAccessDoc.set(<String, dynamic>{
      'code': normalizeInviteCode(code),
      'enabled': enabled,
      'updatedAt': Timestamp.now(),
    });
  }

  /// Clears the code and disables code-based registration.
  static Future<void> clearTherapistAccessCode() {
    return therapistAccessDoc.set(<String, dynamic>{
      'code': '',
      'enabled': false,
      'updatedAt': Timestamp.now(),
    });
  }

  // ------------------------------------------------------------ admin: user roles
  static Stream<QuerySnapshot<Map<String, dynamic>>> allUsersStream() => users.limit(300).snapshots();

  /// Admin only (enforced in firestore.rules): switches a user between 'patient' and 'therapist'.
  static Future<void> setUserRole(String uid, String role) {
    assert(role == 'patient' || role == 'therapist');
    return users.doc(uid).update(<String, dynamic>{'role': role});
  }

  // ------------------------------------------------------------ account
  static Future<void> createProfile({
    required String uid,
    required String name,
    required String email,
    required String role,
    String? inviteCode, // therapist registration approved by CODE: lets firestore.rules verify it on create
  }) {
    return users.doc(uid).set(<String, dynamic>{
      'name': name,
      'email': email,
      'role': role,
      'streakDays': 0,
      'lastSessionDate': '',
      'badges': <String>[],
      'createdAt': Timestamp.now(),
      if (inviteCode != null && inviteCode.isNotEmpty) 'inviteCode': inviteCode,
    });
  }

  /// Removes the one-time proof-of-invite field right after a code-approved registration.
  static Future<void> clearInviteCodeField(String uid) =>
      users.doc(uid).update(<String, dynamic>{'inviteCode': FieldValue.delete()});

  // ------------------------------------------------------------ sessions
  /// Streak value the patient will have after saving a session now:
  /// same day -> unchanged (min 1), last session yesterday -> +1, otherwise restarts at 1.
  static int nextStreakFor(UserProfile me, [DateTime? at]) {
    final DateTime now = at ?? DateTime.now();
    final String todayKey = dateKey(now);
    final String yesterdayKey = dateKey(DateTime(now.year, now.month, now.day - 1));
    final int current = effectiveStreakOf(me.streakDays, me.lastSessionDate, now);
    if (me.lastSessionDate == todayKey) return current > 0 ? current : 1;
    if (me.lastSessionDate == yesterdayKey) return current + 1;
    return 1;
  }

  /// Resets an expired stored streak to 0 (called once when the app notices it has lapsed).
  static Future<void> expireStreak(String uid) => users.doc(uid).update(<String, dynamic>{'streakDays': 0});

  /// Atomically saves the session, updates the daily streak, (for pain >= 8)
  /// raises a red-flag alert and applies the Adaptive Plan Engine's change to the next-session
  /// prescription. Returns the newly unlocked badges and the plan adjustment (if any).
  /// Client-side rate limit: at most one session write every [kSessionWriteGap].
  static Future<SaveSessionResult> saveSession(UserProfile me, SessionLog log) async {
    final DateTime nowT = DateTime.now();
    if (nowT.difference(_lastSessionWriteAt) < kSessionWriteGap) {
      throw RateLimitException(trG('Please wait a few seconds before saving another session.',
          'يرجى الانتظار بضع ثوانٍ قبل حفظ جلسة أخرى.'));
    }
    _lastSessionWriteAt = nowT; // set first so a double tap can never write twice
    try {
      final String todayKey = dateKey(nowT);
      final int nextStreak = nextStreakFor(me, nowT);

      final QuerySnapshot<Map<String, dynamic>> prior = await mySessions(me.uid).get();
      final List<SessionLog> all = prior.docs.map(SessionLog.fromDoc).toList()..add(log);
      final QuerySnapshot<Map<String, dynamic>> appt = await myAppointments(me.uid).limit(1).get();
      final Set<String> earned = computeBadges(
        sessions: all,
        streakDays: nextStreak,
        hasAppointment: appt.docs.isNotEmpty,
        latest: log,
      );
      final Set<String> fresh = earned.difference(me.badges);

      // Adaptive plan engine: evaluate pain / ROM % / difficulty against the current prescription.
      final PlanAdjustment? adjustment = await AdaptivePlanEngine.evaluateFor(me, log);
      final SessionLog toSave = adjustment == null ? log : log.withAdaptation(adjustment);

      final WriteBatch batch = db.batch();
      batch.set(sessions.doc(), toSave.toMap());
      if (log.isCritical) {
        batch.set(alerts.doc(), <String, dynamic>{
          'patientId': me.uid,
          'patientName': me.name,
          'pain': log.pain,
          'exerciseName': log.exerciseName,
          'timestamp': Timestamp.fromDate(log.time),
          'isAcknowledged': false,
        });
      }
      batch.update(users.doc(me.uid), <String, dynamic>{
        'streakDays': nextStreak,
        'lastSessionDate': todayKey,
        if (fresh.isNotEmpty) 'badges': FieldValue.arrayUnion(fresh.toList()),
      });
      if (adjustment != null) {
        batch.set(users.doc(me.uid), AdaptivePlanEngine.planPatch(adjustment), SetOptions(merge: true));
      }
      await batch.commit();
      return SaveSessionResult(
        badges: kBadges.where((b) => fresh.contains(b.id)).toList(),
        adjustment: adjustment,
      );
    } catch (_) {
      _lastSessionWriteAt = DateTime.fromMillisecondsSinceEpoch(0); // a failed write may be retried at once
      rethrow;
    }
  }

  // ------------------------------------------------------------ alerts
  static Future<void> acknowledgeAlert(String id, String therapistName) {
    return alerts.doc(id).update(<String, dynamic>{
      'isAcknowledged': true,
      'acknowledgedBy': therapistName,
      'acknowledgedAt': Timestamp.now(),
    });
  }

  // ------------------------------------------------------------ appointments
  /// Returns null if the slot was already taken, otherwise the newly unlocked badges.
  static Future<List<BadgeDef>?> bookAppointment(UserProfile me, DateTime day, String slot, String type) async {
    final String key = dateKey(day);
    // Deterministic id => two patients can never hold the same slot.
    final String slotId = '${key}_${slot.replaceAll(':', '')}';
    final DocumentReference<Map<String, dynamic>> ref = appointments.doc(slotId);
    final DocumentReference<Map<String, dynamic>> markerRef = slotsTaken.doc(slotId);
    final bool ok = await db.runTransaction<bool>((Transaction tx) async {
      final DocumentSnapshot<Map<String, dynamic>> snap = await tx.get(markerRef);
      if (snap.exists) return false;
      tx.set(ref, <String, dynamic>{
        'patientId': me.uid,
        'patientName': me.name,
        'date': Timestamp.fromDate(dateOnly(day)),
        'dateKey': key,
        'slot': slot,
        'type': type,
        'confirmed': false,
        'createdAt': Timestamp.now(),
      });
      tx.set(markerRef, <String, dynamic>{
        'patientId': me.uid,
        'date': Timestamp.fromDate(dateOnly(day)),
        'dateKey': key,
        'slot': slot,
      });
      return true;
    });
    if (!ok) return null;
    if (!me.badges.contains('planner')) {
      await users.doc(me.uid).update(<String, dynamic>{
        'badges': FieldValue.arrayUnion(<String>['planner']),
      });
      return kBadges.where((b) => b.id == 'planner').toList();
    }
    return <BadgeDef>[];
  }

  static Future<void> cancelAppointment(String id) {
    final WriteBatch b = db.batch();
    b.delete(appointments.doc(id));
    b.delete(slotsTaken.doc(id));
    return b.commit();
  }

  static Future<void> confirmAppointment(String id) =>
      appointments.doc(id).update(<String, dynamic>{'confirmed': true});

  // ------------------------------------------------------------ clinical notes
  /// users/{patientId}/clinicalNotes — AI clinical summaries saved by the therapist.
  static CollectionReference<Map<String, dynamic>> clinicalNotes(String patientId) =>
      users.doc(patientId).collection('clinicalNotes');

  static Future<void> saveClinicalNote({
    required String patientId,
    required String summary,
    required String therapistName,
  }) {
    return clinicalNotes(patientId).add(<String, dynamic>{
      'summary': summary,
      'therapistName': therapistName,
      'timestamp': Timestamp.now(),
    });
  }

  static Stream<QuerySnapshot<Map<String, dynamic>>> clinicalNotesStream(String patientId) =>
      clinicalNotes(patientId).orderBy('timestamp', descending: true).limit(20).snapshots();

  // ------------------------------------------------------------ therapist prescription
  /// users/{patientId}.rehabPlan.{exerciseId} = {target, reps, holdSeconds, maxSafeAngle?, sets, restSeconds}
  static Future<void> saveExercisePlan(
    String patientId,
    String exerciseId,
    double target,
    int reps, {
    int? holdSeconds,
    double? maxSafeAngle,
    int? sets,
    int? restSeconds,
  }) {
    return users.doc(patientId).update(<String, dynamic>{
      'rehabPlan.$exerciseId': <String, dynamic>{
        'target': target,
        'reps': reps,
        if (holdSeconds != null) 'holdSeconds': clampI(holdSeconds, 0, 10),
        if (maxSafeAngle != null && maxSafeAngle > 0) 'maxSafeAngle': maxSafeAngle,
        if (sets != null) 'sets': clampI(sets, 1, 10),
        if (restSeconds != null) 'restSeconds': clampI(restSeconds, 15, 180),
      },
      'rehabPlanUpdatedAt': Timestamp.now(),
    });
  }

  static Future<void> clearExercisePlan(String patientId, String exerciseId) {
    return users.doc(patientId).update(<String, dynamic>{
      'rehabPlan.$exerciseId': FieldValue.delete(),
      'rehabPlanUpdatedAt': Timestamp.now(),
    });
  }

  // ------------------------------------------------------------ healthy-side baseline (LSI)
  /// users/{uid}.healthyBaselines.{exerciseId} = average peak angle of the healthy side.
  static Future<void> saveHealthyBaseline(String uid, String exerciseId, double avgPeak) {
    return users.doc(uid).update(<String, dynamic>{'healthyBaselines.$exerciseId': avgPeak});
  }

  // ------------------------------------------------------------ PROMs
  /// users/{uid}/proms/{promId}
  static CollectionReference<Map<String, dynamic>> proms(String uid) => users.doc(uid).collection('proms');

  static Stream<QuerySnapshot<Map<String, dynamic>>> promsStream(String uid) =>
      proms(uid).orderBy('timestamp', descending: true).limit(30).snapshots();

  static Future<void> saveProm({
    required String uid,
    required String joint,
    required String instrument,
    required double score,
    required List<int> answers,
  }) {
    return proms(uid).add(<String, dynamic>{
      'joint': joint,
      'instrument': instrument,
      'score': clampD(score, 0, 100),
      'answers': answers.map((int a) => clampI(a, 0, 4)).toList(),
      'timestamp': Timestamp.now(),
    });
  }

  /// Newest first. Used by the AI summary / PDF export (failures are non-fatal: returns an empty list).
  static Future<List<PromEntry>> recentProms(String uid, {int n = 20}) async {
    try {
      final QuerySnapshot<Map<String, dynamic>> snap =
          await proms(uid).orderBy('timestamp', descending: true).limit(n).get();
      return snap.docs.map(PromEntry.fromDoc).toList();
    } catch (_) {
      return <PromEntry>[];
    }
  }

  static Future<void> saveTherapistNote(String patientId, String note, String therapistName) {
    return users.doc(patientId).set(<String, dynamic>{
      'therapistNote': sanitizeInput(note, maxLen: kMaxNoteLen, keepNewlines: true),
      'therapistNoteBy': sanitizeInput(therapistName, maxLen: 80),
      'therapistNoteAt': Timestamp.now(),
    }, SetOptions(merge: true));
  }

  // ------------------------------------------------------------ demo data
  /// Writes 6 progressive sessions over the past 6 days (ROM 55% -> 92%, pain 6/10 -> 2/10)
  /// for [patient] so charts and AI notes can be demonstrated immediately.
  static Future<void> seedDemoHistory(Patient patient) async {
    final ExerciseDef ex = exerciseById('knee');
    const List<double> rom = <double>[55, 64, 73, 81, 88, 92];
    const List<int> pain = <int>[6, 5, 4, 3, 3, 2];
    const List<int> good = <int>[4, 5, 6, 7, 8, 9];
    const List<List<String>> symptoms = <List<String>>[
      <String>['Stiffness', 'Muscle fatigue'],
      <String>['Stiffness'],
      <String>['Stiffness'],
      <String>['Muscle fatigue'],
      <String>[],
      <String>[],
    ];
    final DateTime now = DateTime.now();
    final WriteBatch batch = db.batch();
    for (int i = 0; i < 6; i++) {
      final DateTime day = now.subtract(Duration(days: 5 - i));
      final DateTime when = DateTime(day.year, day.month, day.day, 10, 0).isAfter(now)
          ? now.subtract(const Duration(minutes: 5))
          : DateTime(day.year, day.month, day.day, 10, 0);
      final SessionLog log = SessionLog(
        patientId: patient.id,
        patientName: patient.name,
        exerciseId: ex.id,
        exerciseName: ex.name,
        joint: ex.joint,
        reps: 10,
        goodReps: good[i],
        peakAngle: double.parse((rom[i] * ex.target / 100).toStringAsFixed(1)),
        target: ex.target,
        romPercent: rom[i],
        pain: pain[i],
        symptoms: symptoms[i],
        time: when,
      );
      batch.set(sessions.doc(), <String, dynamic>{...log.toMap(), 'demoSeed': true});
    }
    await batch.commit();
  }

  static Future<List<SessionLog>> recentSessions(String uid, int n) async {
    final QuerySnapshot<Map<String, dynamic>> snap = await mySessions(uid).get();
    final List<SessionLog> list = snap.docs.map(SessionLog.fromDoc).toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    return list.take(n).toList();
  }
}

/// Generic real-time list builder with loading / error states.
Widget streamList<T>({
  required Stream<QuerySnapshot<Map<String, dynamic>>> stream,
  required T Function(QueryDocumentSnapshot<Map<String, dynamic>>) map,
  required Widget Function(BuildContext, List<T>) builder,
}) {
  return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
    stream: stream,
    builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
      if (snap.hasError) {
        return PageScroll(
          child: Panel(
            title: 'Could not load data',
            icon: Icons.cloud_off,
            child: Text(
              '${friendlyError(snap.error, where: 'streamList')}\n\n${trG('Check your internet connection and try again.', 'تحقق من اتصالك بالإنترنت وحاول مرة أخرى.')}',
              style: const TextStyle(color: kRed),
            ),
          ),
        );
      }
      if (!snap.hasData) {
        return const Center(child: CircularProgressIndicator(color: kPrimary));
      }
      return builder(context, snap.data!.docs.map(map).toList());
    },
  );
}


// =============================================================================
// GEMINI HELPERS (direct REST API via package:http)
// =============================================================================

bool get geminiConfigured => true;

/// Error raised when the Gemini REST call fails; [message] is shown to the user as-is.
class GeminiException implements Exception {
  GeminiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Pulls the human-readable error out of an API error body, falling back to the raw text.
String _geminiErrorDetail(String body) {
  try {
    final dynamic data = jsonDecode(body);
    if (data is Map && data['error'] is Map) {
      final Map<dynamic, dynamic> err = data['error'] as Map<dynamic, dynamic>;
      final String msg = (err['message'] ?? '').toString();
      final String status = (err['status'] ?? err['type'] ?? '').toString();
      final String joined = <String>[if (status.isNotEmpty) status, if (msg.isNotEmpty) msg].join(' — ');
      if (joined.isNotEmpty) return joined;
    }
  } catch (_) {}
  final String trimmed = body.trim();
  if (trimmed.isEmpty) return 'No error details returned.';
  return trimmed.length > 400 ? '${trimmed.substring(0, 400)}…' : trimmed;
}

/// Calls Groq's OpenAI-compatible chat-completions endpoint directly over HTTP.
/// [contents] keeps the app's multi-turn history shape: [{role: 'user'|'model', parts: [{text: ...}]}]
/// and is converted to OpenAI messages here ('model' -> 'assistant').
/// Throws [GeminiException] (non-200 status, blocked / empty answer) or any network /
/// timeout exception; callers surface the message so problems are never silent.
Future<String> geminiGenerate({
  required String systemInstruction,
  required List<Map<String, dynamic>> contents,
  Duration timeout = const Duration(seconds: 45),
}) async {
  final Uri uri = Uri.parse(kGroqEndpoint);
  bool hasImages = false;
  final List<Map<String, dynamic>> messages = <Map<String, dynamic>>[
    <String, dynamic>{'role': 'system', 'content': systemInstruction},
  ];
  for (final Map<String, dynamic> turn in contents) {
    final String role = turn['role'] == 'model' || turn['role'] == 'assistant' ? 'assistant' : 'user';
    String text = '';
    final dynamic parts = turn['parts'];
    final dynamic turnImages = turn['images'];
    if (parts is List) {
      text = parts
          .whereType<Map<dynamic, dynamic>>()
          .map((Map<dynamic, dynamic> p) => (p['text'] ?? '').toString())
          .join();
    } else if (turn['content'] != null) {
      text = turn['content'].toString();
    }
    if (turnImages is List && turnImages.isNotEmpty && role == 'user') {
      hasImages = true;
      messages.add(<String, dynamic>{
        'role': role,
        'content': <Map<String, dynamic>>[
          <String, dynamic>{'type': 'text', 'text': text},
          for (final dynamic u in turnImages)
            <String, dynamic>{
              'type': 'image_url',
              'image_url': <String, dynamic>{'url': u.toString()},
            },
        ],
      });
    } else {
      messages.add(<String, dynamic>{'role': role, 'content': text});
    }
  }
  final String body = jsonEncode(<String, dynamic>{
    'model': hasImages ? kGroqVisionModel : kGeminiModel,
    'messages': messages,
    'temperature': 0.4,
    'max_tokens': 4096,
  });

  final http.Response response = await http
      .post(
        uri,
        headers: <String, String>{
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: body,
      )
      .timeout(timeout);

  // Always decode as UTF-8 bytes so Arabic text is not mangled.
  final String decodedBody = utf8.decode(response.bodyBytes);

  if (response.statusCode != 200) {
    throw GeminiException('HTTP ${response.statusCode} — ${_geminiErrorDetail(decodedBody)}');
  }

  final dynamic data = jsonDecode(decodedBody);
  if (data is! Map<String, dynamic>) {
    throw GeminiException('Unexpected response format from Groq.');
  }
  final dynamic choices = data['choices'];
  if (choices is! List || choices.isEmpty) {
    throw GeminiException('Groq returned no answer.');
  }
  final dynamic first = choices.first;
  final dynamic message = first is Map ? first['message'] : null;
  final String text = (message is Map ? (message['content'] ?? '').toString() : '')
      .replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '')
      .trim();
  if (text.isEmpty) {
    throw GeminiException(
        'Groq returned an empty answer (finish_reason: ${first is Map ? first['finish_reason'] : 'unknown'}).');
  }
  return text;
}

/// LLMs like markdown; the UI renders plain text, so tidy it up.
String cleanAi(String s) {
  return s
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[\*\-]\s+', multiLine: true), '• ')
      .trim();
}

String describeSessions(List<SessionLog> list) {
  if (list.isEmpty) return 'No sessions logged yet.';
  return list
      .map((SessionLog s) =>
          '- ${fmtDateTime(s.time)} | ${s.exerciseName} | reps ${s.reps} (optimal ${s.goodReps}, form ${s.formScore}%) | '
          'avg peak ${s.peakAngle.round()} deg of target ${s.target.round()} deg | ROM ${s.romPercent.round()}% | '
          'pain ${s.pain}/10 | symptoms: ${s.symptoms.join(', ')}'
          '${s.painAngles.isEmpty ? '' : ' | pain reported at joint angles: ${painAnglesText(s.painAngles)}'}')
      .join('\n');
}


/// Safety net that runs BEFORE any AI call: serious symptoms always get the fixed
/// emergency guidance instead of a generated answer.
String? emergencyReply(String input) {
  final String q = input.toLowerCase();
  bool has(List<String> keys) => keys.any(q.contains);
  bool word(String w) => RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(q);

  final bool urgent = has(<String>['chest pain', 'short of breath', 'difficulty breathing', "can't breathe",
        'cannot breathe', 'numbness', 'tingling', 'calf pain', 'calf swelling', 'loss of bladder',
        'ألم في الصدر', 'الم في الصدر', 'ضيق في التنفس', 'ضيق تنفس', 'مش قادر اتنفس', 'تنميل', 'خدر', 'ورم في الساق']) ||
      has(<String>['had a fall', 'fell down']) ||
      word('numb') ||
      word('fever') ||
      word('fell');
  if (!urgent) return null;

  final bool arabic = RegExp(r'[\u0600-\u06FF]').hasMatch(input);
  return '🚨 These symptoms can signal a serious problem (for example a blood clot, nerve compression or a cardiac issue).\n'
      '• Stop exercising now.\n'
      '• Chest pain, breathing difficulty or sudden weakness: call your local emergency number immediately.\n'
      '• Otherwise contact your clinician today — save a session with your pain score on the AI Coach tab to send an urgent alert to $kTherapistLabel.'
      '${arabic ? '\n\nتنبيه: توقف عن التمرين فوراً. إذا كان لديك ألم في الصدر أو صعوبة في التنفس أو ضعف مفاجئ فاتصل بالإسعاف حالاً، وإلا فتواصل مع معالجك اليوم.' : ''}';
}

/// Built-in rule-based answers (used offline / when no Gemini key is configured).
String rehabBotReply(String input) {
  final String? urgent = emergencyReply(input);
  if (urgent != null) return urgent;

  final String q = input.toLowerCase();
  bool has(List<String> keys) => keys.any(q.contains);
  bool word(String w) => RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(q);

  if (has(<String>['red flag', 'red-flag', 'warning sign', 'emergency'])) {
    return 'Red-flag symptoms that need urgent medical attention:\n'
        '• Pain ≥ 8/10 that does not settle with rest\n'
        '• Calf pain, warmth or swelling (possible DVT)\n'
        '• Chest pain or shortness of breath\n'
        '• New numbness, tingling or weakness\n'
        '• Fever, wound redness or discharge after surgery\n'
        '• Loss of bladder or bowel control with back pain\n'
        'If any appear, stop exercising and contact your clinician — or emergency services for chest pain or breathing difficulty.';
  }
  if (has(<String>['how often', 'frequency', 'times a day', 'how many', 'every day', 'schedule'])) {
    return 'Most home programmes work best as 2–3 short sessions per day, 5–7 days a week, unless your physiotherapist prescribed otherwise.\n'
        '• Typical dose: 2–3 sets of 10 reps per exercise\n'
        '• Rest 30–90 s between sets (use the Rest Timer)\n'
        '• Consistency beats intensity — your streak tracks it\n'
        'Always follow your own prescribed plan first.';
  }
  if (word('ice') || has(<String>['heat', 'cold pack', 'hot pack', 'swelling', 'swollen'])) {
    return 'General guidance on ice vs heat:\n'
        '• Ice — first 48–72 h after injury or surgery, or after exercise if swollen: 10–15 min wrapped in a cloth, every 2–3 h\n'
        '• Heat — stiffness or chronic muscle tightness, or before exercise: 15–20 min of gentle warmth\n'
        '• Never apply either directly to skin; avoid heat on fresh swelling\n'
        'If swelling keeps increasing, rest, elevate the limb and tell your clinician.';
  }
  if (has(<String>['overdo', 'too much', 'push through', 'pushing'])) {
    return 'Signs you may be overdoing it:\n'
        '• Pain rises above 5/10 during exercise or is worse the next morning\n'
        '• New or increased swelling, warmth or stiffness\n'
        '• Form breaks down (red border on the AI Coach)\n'
        '• Fatigue that lasts into the next day\n'
        'If this happens, cut reps or range by about a third for 2–3 days and log your pain so your clinician can adjust the plan.';
  }
  if (has(<String>['soreness', 'hurt', 'pain normal', 'pain after']) || word('sore') ||
      (q.contains('pain') && q.contains('normal'))) {
    return 'Some discomfort is expected during rehab. A useful guide is the traffic-light rule:\n'
        '• 0–3/10: acceptable — continue\n'
        '• 4–5/10: caution — reduce range or reps\n'
        '• 6+/10, or pain lasting more than 24 h: stop and tell your clinician\n'
        'Mild muscle soreness 24–48 h after exercise is normal; sharp, worsening or night pain is not.';
  }
  if (has(<String>['warm', 'stretch', 'before exercis'])) {
    return 'A good warm-up takes 5–10 minutes:\n'
        '• 3–5 min of light movement (walking, stationary bike, arm swings)\n'
        '• 10 slow active range-of-motion reps of the target joint\n'
        '• Start your first set at about 50% effort\n'
        'Save long static stretches for the cool-down rather than before strengthening.';
  }
  if (has(<String>['sport', 'return', 'running', 'gym', 'football']) || word('run')) {
    return 'Return to sport is criteria-based, not just time-based. Clinicians usually look for:\n'
        '• Full, pain-free range of motion\n'
        '• Strength at least 90% of the uninjured side\n'
        '• No swelling after training\n'
        '• Passing sport-specific tests (hopping, agility, throwing)\n'
        'After ACL reconstruction this is commonly 9+ months. Review your milestones at your next appointment.';
  }
  if (has(<String>['knee', 'squat', 'bend'])) {
    return 'To improve knee bend (flexion):\n'
        '• Heel slides: 10–15 slow reps, holding 5 s at end range\n'
        '• Wall slides or supported squats toward your 90° target\n'
        '• Stationary bike with low resistance\n'
        '• Keep knees tracking over your second toe\n'
        'Use the Knee Squat exercise in the AI Coach and aim for the green border at 90°.';
  }
  if (has(<String>['shoulder', 'abduction', 'overhead', 'reach'])) {
    return 'For shoulder mobility:\n'
        '• Warm up with pendulum swings (30 s each direction)\n'
        '• Lift with the thumb up and shoulder blade set down — no shrugging\n'
        '• Progress range gradually toward the 120° target\n'
        '• Wall walks with your fingers help regain overhead reach\n'
        'Stop if you feel sharp pinching at the top of the shoulder.';
  }
  if (has(<String>['elbow', 'curl'])) {
    return 'For elbow range after injury:\n'
        '• Keep the upper arm still at your side\n'
        '• Slow curls through full range, then fully straighten\n'
        '• Gentle end-range holds of 20–30 s ease stiffness\n'
        '• Add light weight only when pain-free\n'
        'The target in this programme is 140° of flexion.';
  }
  if (word('back') || has(<String>['spine', 'posture', 'lumbar'])) {
    return 'For back and spine health:\n'
        '• Hinge from the hips while keeping a neutral spine\n'
        '• Return upright by squeezing your glutes, not by arching the lower back\n'
        '• Break up sitting every 30–45 minutes\n'
        '• Walking is one of the best treatments for most back pain\n'
        'Leg pain, numbness or bladder changes need urgent care.';
  }
  if (has(<String>['sleep', 'night'])) {
    return 'Sleep supports tissue healing:\n'
        '• Aim for 7–9 hours\n'
        '• Knee: avoid a pillow under the knee — it encourages stiffness\n'
        '• Shoulder: sleep on your back or the other side, hugging a pillow\n'
        '• Back: side-lying with a pillow between the knees\n'
        'Night pain that regularly wakes you should be reported to your clinician.';
  }
  if (has(<String>['camera', 'angle', 'green', 'traffic', 'border'])) {
    return 'The AI Camera Coach tracks your joint angle in real time with your webcam:\n'
        '• 🟢 Green border — your rep reached the target zone (target ± tolerance)\n'
        '• 🔴 Red border — adjust: too shallow or too far\n'
        '• 🟠 Amber border — the camera cannot see you; step back into frame\n'
        '• Every rep is counted and graded automatically when you return to the starting position\n'
        'Rate your pain and save the session so it is logged for your doctor.';
  }
  if (has(<String>['streak', 'badge', 'reward'])) {
    return 'You earn rewards by staying consistent:\n'
        '• 🔥 Your streak grows each time you save a session\n'
        '• Badges unlock for milestones such as a 5-day streak, perfect form and booking a follow-up\n'
        'Open the Progress & Booking tab to see which badges are next.';
  }
  if (has(<String>['appointment', 'booking', 'doctor', 'visit']) || word('book')) {
    return 'Book a follow-up on the Progress & Booking tab: choose a day, a time and the visit type, and it goes straight into '
        "your therapist's schedule. Taken slots are greyed out, so you can never double-book.";
  }
  if (has(<String>['medication', 'medicine', 'painkiller', 'ibuprofen', 'paracetamol', 'pill'])) {
    return "I can't advise on medicines or doses. Please ask your doctor or pharmacist, especially if you take other "
        'medication or have kidney, stomach or heart conditions. Tell your clinician if you need pain relief to complete your exercises.';
  }
  if (RegExp(r'\b(thanks|thank you|thx)\b').hasMatch(q)) {
    return "You're welcome! Keep up the great work — consistency is what drives recovery. 💪";
  }
  if (RegExp(r'\b(hi|hello|hey|salam|good morning|good evening)\b').hasMatch(q)) {
    return 'Hello! 👋 Ask me about exercise frequency, pain, ice vs heat, warm-ups, return to sport — or tap a quick question below.';
  }
  return "I don't have a specific answer for that yet. I can help with exercise frequency, normal vs worrying pain, ice vs heat, "
      'warm-ups, overdoing it, return to sport, knee/shoulder/elbow/back tips, sleep positions and booking. '
      'For anything specific to your case, message your physiotherapist.';
}


/// One-line description of the newest PROM score (and the previous one), '' when there is none.
String promSummaryText(List<PromEntry> proms) {
  if (proms.isEmpty) return '';
  final List<PromEntry> l = sortedProms(proms);
  final PromEntry latest = l.first;
  final String joint = latest.joint.isEmpty ? '' : ' (${latest.joint.toLowerCase()})';
  final String prev = l.length > 1 ? ', previous ${l[1].score.round()}%' : '';
  return '${latest.instrument.isEmpty ? 'PROM' : latest.instrument}$joint ${latest.score.round()}% of full function$prev';
}

/// "Knee Extension 88% of healthy side; ..." ('' when no healthy-side baseline exists).
String lsiSummaryText(Patient p, List<SessionLog> sessionsAsc) {
  final Map<String, double> m = lsiByExercise(p.healthyBaselines, sessionsAsc);
  if (m.isEmpty) return '';
  return m.entries.map((MapEntry<String, double> e) => '${exerciseById(e.key).name} ${e.value.round()}% of healthy side').join('; ');
}

/// "10/12 Knee Squat: 85°, 92°" for the newest sessions that recorded painful angles ('' when none).
String painArcSummaryText(List<SessionLog> sessionsAsc, {int maxSessions = 3}) {
  final List<SessionLog> withArc = sessionsAsc.reversed.where((SessionLog s) => s.painAngles.isNotEmpty).take(maxSessions).toList();
  if (withArc.isEmpty) return '';
  return withArc.map((SessionLog s) => '${s.time.day}/${s.time.month} ${s.exerciseName}: ${painAnglesText(s.painAngles)}').join('; ');
}

/// Rule-based fallback used when Gemini is not configured or unreachable. Output is a SOAP note:
/// four plain-text paragraphs starting with "Subjective:", "Objective:", "Assessment:" and "Plan:".
/// [s] must be sorted oldest → newest.
String buildClinicalSummary(Patient p, List<SessionLog> s, {List<PromEntry> proms = const <PromEntry>[]}) {
  final String promTxt = promSummaryText(proms);
  final String lsiTxt = lsiSummaryText(p, s);
  final String arcTxt = painArcSummaryText(s);
  if (s.isEmpty) {
    return 'Subjective: No sessions recorded for ${p.name} yet, so there is no patient-reported pain data.'
        '${promTxt.isEmpty ? '' : ' Latest functional check-in: $promTxt.'}\n'
        'Objective: No range-of-motion or movement-quality data has been logged.\n'
        'Assessment: Insufficient data to assess progress.\n'
        'Plan: Schedule a supervised baseline session to capture ROM and pain before prescribing load.';
  }
  final SessionLog first = s.first;
  final SessionLog last = s.last;
  final double romDelta = last.romPercent - first.romPercent;
  final int painDelta = last.pain - first.pain;
  final List<SessionLog> recent = s.length > 3 ? s.sublist(s.length - 3) : s;
  final double avgForm = recent.fold<int>(0, (int a, SessionLog e) => a + e.formScore) / recent.length;
  final int flags = s.where((e) => e.isCritical).length;

  final String trend = romDelta >= 8 ? 'steady improvement' : (romDelta >= 2 ? 'slow gains' : 'a plateau');
  final String painTrend = painDelta < 0
      ? 'decreased from ${first.pain}/10 to ${last.pain}/10'
      : (painDelta > 0 ? 'increased from ${first.pain}/10 to ${last.pain}/10' : 'unchanged at ${last.pain}/10');
  final String sign = romDelta >= 0 ? '+' : '';
  final List<String> syms = last.symptoms.where((String x) => x != 'None reported').toList();

  final String subjective = 'Subjective: ${p.name} reports pain that $painTrend across ${s.length} logged session(s); '
      'latest pain ${last.pain}/10 ${syms.isEmpty ? 'with no additional symptoms reported' : 'with ${syms.join(', ').toLowerCase()}'}.'
      '${promTxt.isEmpty ? '' : ' Functional check-in: $promTxt.'}';

  final String objective = 'Objective: ${last.joint} ROM ${first.romPercent.round()}% → ${last.romPercent.round()}% of target '
      '($sign${romDelta.round()} pts); latest average peak ${last.peakAngle.round()}° vs target ${last.target.round()}°; '
      'recent form accuracy ${avgForm.round()}%; $flags red-flag session(s) (pain ≥ 8).'
      '${arcTxt.isEmpty ? '' : ' Pain reported at joint angles: $arcTxt.'}'
      '${lsiTxt.isEmpty ? '' : ' Limb symmetry (LSI): $lsiTxt.'}';

  final String assessment = 'Assessment: ${p.name} shows $trend in ${last.joint.toLowerCase()} ROM with pain $painTrend'
      '${last.isCritical ? '; the most recent session was a red-flag episode' : ''}.'
      '${arcTxt.isEmpty ? '' : ' A painful arc is documented at the angles above.'}';

  String plan;
  if (last.isCritical || (flags >= 2 && painDelta > 0)) {
    plan = 'Plan: ⚠️ $flags red-flag pain episode(s) with ${painDelta > 0 ? 'rising' : 'persistent'} pain — hold load progression, '
        'arrange urgent review within 24 h and screen for effusion/inflammation before resuming.';
  } else if (romDelta >= 8 && painDelta <= 0) {
    plan = 'Plan: Progress loading by 10–15% and add end-range ${last.joint.toLowerCase()} work; reassess ROM in 1 week.';
  } else if (romDelta < 2) {
    plan = 'Plan: Plateau detected — add manual mobilisation, review home-programme adherence and adjust exercise dosage.';
  } else {
    plan = 'Plan: Continue the current programme with emphasis on form quality; re-evaluate pain and ROM at the next follow-up.';
  }
  return '$subjective\n$objective\n$assessment\n$plan';
}

bool _isSoap(String t) => <String>['Subjective:', 'Objective:', 'Assessment:', 'Plan:'].every(t.contains);

/// Sends the patient's real recent sessions to Groq (direct REST call) and returns a SOAP note
/// ("Subjective: … / Objective: … / Assessment: … / Plan: …"). Falls back to the rule-based SOAP note
/// (clearly labelled, with the real error message) if the AI is unavailable.
Future<String> generateAiSummary(Patient p, List<SessionLog> sessionsAsc, {List<PromEntry> proms = const <PromEntry>[]}) async {
  if (sessionsAsc.isEmpty) return buildClinicalSummary(p, sessionsAsc, proms: proms);
  if (!geminiConfigured) {
    return '${buildClinicalSummary(p, sessionsAsc, proms: proms)}\n(Rule-based draft — set kGeminiApiKey to your Groq key to enable AI summaries.)';
  }
  try {
    final List<SessionLog> last = sessionsAsc.length > 10 ? sessionsAsc.sublist(sessionsAsc.length - 10) : sessionsAsc;
    final int flags = sessionsAsc.where((SessionLog s) => s.isCritical).length;
    const String system = '''
You are a clinical documentation assistant for a licensed physiotherapist.
Write a concise SOAP note from the patient's logged home-rehab data ONLY. Never invent facts, diagnoses or numbers that are not in the data.
Output exactly four paragraphs of plain text (no markdown, no bullet characters, no headings other than the labels), in this order:
Subjective: 1-3 sentences on patient-reported pain (0-10) trend, reported symptoms and, if provided, the latest functional questionnaire (PROM) score (0-100%, 100% = full function).
Objective: 2-4 sentences on range-of-motion trend (% of target and peak angles), form accuracy, adherence, red flags (pain >= 8), the joint angles at which pain was reported (painful arc) if provided, and the Limb Symmetry Index (LSI %) if provided.
Assessment: 2-3 sentences interpreting progress, the painful arc and symmetry if provided, and any red flags.
Plan: 2-4 sentences with concrete next steps for the therapist (progression, regression, review timing, what to monitor). Do not recommend medication.
Start the paragraphs with "Subjective:", "Objective:", "Assessment:" and "Plan:" respectively. Omit any item that is not in the data instead of guessing.
''';
    final String promTxt = promSummaryText(proms);
    final String lsiTxt = lsiSummaryText(p, sessionsAsc);
    final String prompt = 'Patient: ${p.name}\n'
        'Total sessions logged: ${sessionsAsc.length}; red-flag sessions (pain >= 8): $flags\n'
        '${promTxt.isEmpty ? '' : 'Latest PROM: $promTxt\n'}'
        '${lsiTxt.isEmpty ? '' : 'Limb Symmetry Index (injured peak / healthy-side baseline): $lsiTxt\n'}'
        'Most recent ${last.length} sessions (oldest first):\n${describeSessions(last)}';
    final String raw = await geminiGenerate(
      systemInstruction: system,
      contents: <Map<String, dynamic>>[
        <String, dynamic>{
          'role': 'user',
          'parts': <Map<String, dynamic>>[
            <String, dynamic>{'text': prompt},
          ],
        },
      ],
      timeout: const Duration(seconds: 45),
    );
    final String text = cleanAi(raw);
    if (text.isEmpty) throw GeminiException('The AI returned an empty answer.');
    if (!_isSoap(text)) throw GeminiException('The AI answer was not in SOAP format.');
    return text;
  } catch (e) {
    debugPrint('[TherapyBuddy] clinical summary AI failed: $e');
    return '${buildClinicalSummary(p, sessionsAsc, proms: proms)}\n(${trG('AI summary unavailable right now — rule-based draft shown.', 'الملخص الذكي غير متاح الآن — تم عرض مسودة قائمة على القواعد.')})';
  }
}


// ----------------------------------------------------------------- PDF report

Future<Uint8List> buildMedicalReportPdf({
  required Patient patient,
  required List<SessionLog> sessionsAsc,
  required String assessment,
  required String therapistName,
  List<PromEntry> proms = const <PromEntry>[],
}) async {
  pw.ThemeData theme;
  try {
    final pw.Font base = await PdfGoogleFonts.notoSansRegular();
    final pw.Font bold = await PdfGoogleFonts.notoSansBold();
    final pw.Font arabic = await PdfGoogleFonts.notoSansArabicRegular();
    theme = pw.ThemeData.withFont(base: base, bold: bold, fontFallback: <pw.Font>[arabic]);
  } catch (_) {
    try {
      // Noto failed to load on web: Cairo covers Arabic + Latin.
      final pw.Font cairo = await PdfGoogleFonts.cairoRegular();
      final pw.Font cairoBold = await PdfGoogleFonts.cairoBold();
      theme = pw.ThemeData.withFont(base: cairo, bold: cairoBold, fontFallback: <pw.Font>[cairo]);
    } catch (_) {
      theme = pw.ThemeData.base();
    }
  }

  const PdfColor navy = PdfColor.fromInt(0xFF0B3D91);
  const PdfColor ice = PdfColor.fromInt(0xFFEAF3FE);
  const PdfColor red = PdfColor.fromInt(0xFFDC2626);
  const PdfColor ink = PdfColor.fromInt(0xFF0F1E36);
  const PdfColor muted = PdfColor.fromInt(0xFF5A6B85);

  final DateTime now = DateTime.now();
  final List<SessionLog> latest = sessionsAsc.reversed.take(15).toList();
  final int n = sessionsAsc.length;
  final double avgRom = n == 0 ? 0 : sessionsAsc.fold<double>(0, (double a, SessionLog s) => a + s.romPercent) / n;
  final double avgPain = n == 0 ? 0 : sessionsAsc.fold<int>(0, (int a, SessionLog s) => a + s.pain) / n;
  final int flags = sessionsAsc.where((SessionLog s) => s.isCritical).length;
  final int optimal = optimalRepsOf(sessionsAsc);
  final int totalReps = sessionsAsc.fold<int>(0, (int a, SessionLog s) => a + s.reps);

  pw.Widget cell(String text, {bool header = false, PdfColor? color, bool boldText = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 8.5,
            color: header ? PdfColors.white : (color ?? ink),
            fontWeight: (header || boldText) ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      );

  pw.Widget stat(String label, String value) => pw.Expanded(
        child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 6),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(color: ice, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: muted)),
              pw.SizedBox(height: 2),
              pw.Text(value, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: navy)),
            ],
          ),
        ),
      );

  // ---- trend charts (ROM % and pain over the most recent sessions, oldest -> newest)
  final List<SessionLog> trend = sessionsAsc.length > 15 ? sessionsAsc.sublist(sessionsAsc.length - 15) : sessionsAsc;
  pw.Widget trendChart(String title, PdfColor color, List<num> yTicks, double Function(SessionLog) pick) {
    return pw.Expanded(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Row(
            children: <pw.Widget>[
              pw.Container(width: 8, height: 8, color: color),
              pw.SizedBox(width: 4),
              pw.Text(title, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: ink)),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.SizedBox(
            height: 130,
            child: pw.Chart(
              grid: pw.CartesianGrid(
                xAxis: pw.FixedAxis<num>(<num>[for (int i = 1; i <= trend.length; i++) i]),
                yAxis: pw.FixedAxis<num>(yTicks, divisions: true),
              ),
              datasets: <pw.Dataset>[
                pw.LineDataSet(
                  color: color,
                  lineWidth: 1.6,
                  drawPoints: true,
                  pointSize: 3,
                  data: <pw.PointChartValue>[
                    for (int i = 0; i < trend.length; i++) pw.PointChartValue((i + 1).toDouble(), pick(trend[i])),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  final List<SessionLog> adaptive = sessionsAsc.reversed.where((SessionLog s) => s.adaptation != null).take(8).toList();
  final List<SessionLog> withArc = sessionsAsc.reversed.where((SessionLog s) => s.painAngles.isNotEmpty).take(8).toList();
  final Map<String, double> lsi = lsiByExercise(patient.healthyBaselines, sessionsAsc);
  final List<PromEntry> promList = sortedProms(proms);

  // SOAP paragraph: the label (Subjective / Objective / Assessment / Plan) is bold.
  pw.Widget soapLine(String raw) {
    final String line = raw.replaceAll('⚠️', '[!]').replaceAll('→', '->');
    final RegExpMatch? m = RegExp(r'^(Subjective|Objective|Assessment|Plan):\s*').firstMatch(line);
    const pw.TextStyle base = pw.TextStyle(fontSize: 10, lineSpacing: 2, color: ink);
    if (m == null) return pw.Text(line, style: base);
    return pw.RichText(
      text: pw.TextSpan(
        style: base,
        children: <pw.InlineSpan>[
          pw.TextSpan(
              text: '${m.group(1)}: ',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: navy, fontSize: 10)),
          pw.TextSpan(text: line.substring(m.end)),
        ],
      ),
    );
  }

  final pw.Document doc = pw.Document(
    theme: theme,
    title: 'Medical Report - ${patient.name}',
    author: therapistName,
    creator: 'TherapyBuddy',
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      footer: (pw.Context ctx) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text('TherapyBuddy · Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: muted)),
      ),
      build: (pw.Context ctx) => <pw.Widget>[
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(color: navy, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text('TherapyBuddy',
                      style: pw.TextStyle(color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Medical Rehabilitation Report',
                      style: const pw.TextStyle(color: PdfColors.white, fontSize: 11)),
                ],
              ),
              pw.Text('Generated ${fmtDateTime(now)}', style: const pw.TextStyle(color: PdfColors.white, fontSize: 9)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Text('Patient', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 4),
        pw.Text(patient.name, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: ink)),
        pw.Text(patient.email, style: const pw.TextStyle(fontSize: 9, color: muted)),
        pw.Text('Reporting therapist: $therapistName', style: const pw.TextStyle(fontSize: 9, color: muted)),
        pw.SizedBox(height: 12),
        pw.Row(
          children: <pw.Widget>[
            stat('Sessions logged', '$n'),
            stat('Avg ROM', '${avgRom.round()}%'),
            stat('Avg pain', avgPain.toStringAsFixed(1)),
            stat('Optimal reps', '$optimal / $totalReps'),
            stat('Red flags', '$flags'),
          ],
        ),
        if (lsi.isNotEmpty || promList.isNotEmpty || withArc.isNotEmpty) ...<pw.Widget>[
          pw.SizedBox(height: 14),
          pw.Text('Functional outcomes',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
          pw.SizedBox(height: 6),
          for (final MapEntry<String, double> e in lsi.entries)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text('${exerciseById(e.key).name}: ${lsiText(e.value, arabic: false)}',
                  style: const pw.TextStyle(fontSize: 9.5, color: ink)),
            ),
          if (promList.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                'Latest PROM: ${promSummaryText(promList)} (${fmtDateTime(promList.first.time)}). '
                'History (newest first): ${promList.take(6).map((PromEntry e) => '${e.score.round()}%').join(', ')}',
                style: const pw.TextStyle(fontSize: 9.5, color: ink),
              ),
            ),
          for (final SessionLog s in withArc)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text('Pain angles - ${fmtDateTime(s.time)} - ${s.exerciseName}: ${painAnglesText(s.painAngles)}',
                  style: const pw.TextStyle(fontSize: 9.5, color: ink)),
            ),
        ],
        pw.SizedBox(height: 16),
        pw.Text('Progress trends (last ${trend.length} sessions, oldest to newest)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 6),
        if (trend.length < 2)
          pw.Text('At least 2 sessions are needed to draw a trend chart.',
              style: const pw.TextStyle(fontSize: 10, color: muted))
        else ...<pw.Widget>[
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              trendChart('ROM % (100 = target reached)', navy, <num>[0, 25, 50, 75, 100, 125],
                  (SessionLog s) => clampD(s.romPercent, 0, 125)),
              pw.SizedBox(width: 18),
              trendChart('Pain score (0-10)', red, <num>[0, 2, 4, 6, 8, 10], (SessionLog s) => s.pain.toDouble()),
            ],
          ),
          pw.SizedBox(height: 2),
          pw.Text('X axis: session number (1 = oldest shown).', style: const pw.TextStyle(fontSize: 7.5, color: muted)),
        ],
        pw.SizedBox(height: 16),
        pw.Text('Recent sessions (newest first)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 6),
        if (latest.isEmpty)
          pw.Text('No sessions recorded yet.', style: const pw.TextStyle(fontSize: 10, color: muted))
        else
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            columnWidths: <int, pw.TableColumnWidth>{
              0: const pw.FlexColumnWidth(2.2),
              1: const pw.FlexColumnWidth(3),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(1.6),
              4: const pw.FlexColumnWidth(1.4),
              5: const pw.FlexColumnWidth(1.1),
            },
            children: <pw.TableRow>[
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: navy),
                children: <pw.Widget>[
                  cell('Date', header: true),
                  cell('Exercise', header: true),
                  cell('Peak / target angle', header: true),
                  cell('Reps (optimal)', header: true),
                  cell('ROM', header: true),
                  cell('Pain', header: true),
                ],
              ),
              for (int i = 0; i < latest.length; i++)
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: i.isEven ? PdfColors.white : ice),
                  children: <pw.Widget>[
                    cell(fmtDateTime(latest[i].time)),
                    cell(latest[i].exerciseName),
                    cell('${latest[i].peakAngle.round()}° / ${latest[i].target.round()}°'),
                    cell('${latest[i].reps} (${latest[i].goodReps})'),
                    cell('${latest[i].romPercent.round()}%'),
                    cell('${latest[i].pain}/10',
                        color: latest[i].isCritical ? red : null, boldText: latest[i].isCritical),
                  ],
                ),
            ],
          ),
        pw.SizedBox(height: 18),
        pw.Text('Adaptive plan adjustments (automatic)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 6),
        if (adaptive.isEmpty)
          pw.Text('No automatic plan adjustments recorded yet.', style: const pw.TextStyle(fontSize: 10, color: muted))
        else
          for (final SessionLog s in adaptive)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 4),
              child: pw.Text(
                '${fmtDateTime(s.time)} - ${s.exerciseName}: ${s.adaptation!.describe(arabic: false)} '
                '(pain ${s.pain}/10, ROM ${s.romPercent.round()}%, rated "${s.difficulty}")',
                style: const pw.TextStyle(fontSize: 9, lineSpacing: 1.5, color: ink),
              ),
            ),
        pw.SizedBox(height: 18),
        pw.Text('Clinical note (SOAP)',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: navy)),
        pw.SizedBox(height: 6),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: ice,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border.all(color: PdfColors.blue200, width: 0.6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              for (final String line in assessment.split('\n').where((String l) => l.trim().isNotEmpty))
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: soapLine(line),
                ),
            ],
          ),
        ),
        pw.SizedBox(height: 12),
        pw.Text(
          'Automatically generated from logged home-rehabilitation data (camera-based joint-angle tracking and '
          'patient-reported pain). It supports, and does not replace, a clinician\'s examination and judgement.',
          style: const pw.TextStyle(fontSize: 8, color: muted),
        ),
      ],
    ),
  );
  return doc.save();
}