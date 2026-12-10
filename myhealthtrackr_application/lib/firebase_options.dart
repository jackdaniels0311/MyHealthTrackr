// Firebase settings for the MyHealthTrackr project (myhealthtrackr-c4d45),
// taken from the iOS app's GoogleService-Info.plist. These are public client
// identifiers, not secrets. `flutterfire configure` can regenerate this file.
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (Platform.isIOS) return ios;
    throw UnsupportedError(
      'Firebase is only set up for iOS so far. Add an app for this platform '
      'in the Firebase console and run `flutterfire configure`.',
    );
  }

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDasBaf9ni_MyWuGTJyR-oCARcgQPjqtWo',
    appId: '1:266810427216:ios:9cb0e36110da4d66f54e55',
    messagingSenderId: '266810427216',
    projectId: 'myhealthtrackr-c4d45',
    storageBucket: 'myhealthtrackr-c4d45.firebasestorage.app',
    iosClientId:
        '266810427216-p2ikpgm81cd6p12grdlgc3shr0c4i2nq.apps.googleusercontent.com',
    iosBundleId: 'com.jackdaniels.MyHealthTrackr',
  );
}
