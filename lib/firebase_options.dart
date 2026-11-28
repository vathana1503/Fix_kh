import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }

    return android;
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCepFzh3bp4XuFnUNThfcklG3qQzHZ6oH0',
    appId: '1:941074241343:android:e6a383a5e9d57fcae1a58a',
    messagingSenderId: '941074241343',
    projectId: 'fixkh-c9f57',
    storageBucket: 'fixkh-c9f57.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCepFzh3bp4XuFnUNThfcklG3qQzHZ6oH0',
    appId: '1:941074241343:android:e6a383a5e9d57fcae1a58a',
    messagingSenderId: '941074241343',
    projectId: 'fixkh-c9f57',
    storageBucket: 'fixkh-c9f57.firebasestorage.app',
  );
}
