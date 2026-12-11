// File generated manually for therapybuddy-eca33
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return web;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyC47hz678sVsXaOM1CL-222nwPPTSm0MiQ',
    appId: '1:839361169812:web:55a4c5d1e13ec916d4e781',
    messagingSenderId: '839361169812',
    projectId: 'therapybuddy-eca33',
    authDomain: 'therapybuddy-eca33.firebaseapp.com',
    storageBucket: 'therapybuddy-eca33.firebasestorage.app',
    measurementId: 'G-5D1LZKDBTY',
  );
}