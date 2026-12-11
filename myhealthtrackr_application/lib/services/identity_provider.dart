import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:myhealthtrackr/firebase_options.dart';
import 'package:myhealthtrackr/services/auth_service.dart';

/// A signed-in Firebase user, ready to be exchanged for API tokens.
class IdentityToken {
  const IdentityToken({
    required this.idToken,
    this.email,
    this.displayName,
    this.emailVerified = false,
  });

  final String idToken;
  final String? email;
  final String? displayName;
  final bool emailVerified;
}

/// How the signed-in user proves who they are again before a sensitive step
/// such as deleting their account.
enum ReauthMethod { password, google, none }

/// Who the user is, as proved by the sign-in provider (Firebase).
///
/// Every method throws [AuthFailure] with a message fit to show the user.
abstract class IdentityProvider {
  Future<IdentityToken> signInWithEmail({
    required String email,
    required String password,
  });

  Future<IdentityToken> createAccountWithEmail({
    required String name,
    required String email,
    required String password,
  });

  /// Returns null when the user closes the Google sheet without choosing.
  Future<IdentityToken?> signInWithGoogle();

  Future<void> sendPasswordReset(String email);

  /// Sends a fresh verification email to the signed-in user, if any.
  Future<void> sendEmailVerification();

  Future<void> signOut();

  /// How the signed-in user can confirm it's them: [ReauthMethod.none] when
  /// there is no Firebase sign-in on this device to confirm.
  Future<ReauthMethod> reauthMethod();

  /// Signs the user in again with their password, so Firebase lets them
  /// delete the account. Throws [AuthFailure] if the password is wrong.
  Future<void> reauthenticateWithPassword({
    required String email,
    required String password,
  });

  /// Asks Google to confirm the user again. Returns false if they cancelled.
  /// Throws [AuthFailure] if they pick a Google account other than the one
  /// for [expectedEmail].
  Future<bool> reauthenticateWithGoogle({String? expectedEmail});

  /// Deletes the Firebase sign-in for the signed-in user. Firebase only allows
  /// this shortly after signing in, so call one of the reauthenticate methods
  /// first.
  Future<void> deleteSignInAccount();
}

class FirebaseIdentityProvider implements IdentityProvider {
  FirebaseIdentityProvider();

  bool _ready = false;
  bool _googleReady = false;

  static const _notConfigured = AuthFailure(
    "Sign-in isn't set up in this build yet. Please try again later.",
  );

  Future<FirebaseAuth> _auth() async {
    if (!_ready) {
      final FirebaseOptions options;
      try {
        options = DefaultFirebaseOptions.currentPlatform;
      } on UnsupportedError {
        throw _notConfigured;
      }
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      _ready = true;
    }
    return FirebaseAuth.instance;
  }

  @override
  Future<IdentityToken> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final auth = await _auth();
    return _guard(() async {
      final credential = await auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return _tokenFor(credential.user);
    });
  }

  @override
  Future<IdentityToken> createAccountWithEmail({
    required String name,
    required String email,
    required String password,
  }) async {
    final auth = await _auth();
    return _guard(() async {
      final credential = await auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user != null) {
        if (name.trim().isNotEmpty) {
          await user.updateDisplayName(name.trim());
        }
        // Verification only matters for linking an account from before the
        // move to Firebase, so a failure here shouldn't block sign-up.
        try {
          await user.sendEmailVerification();
        } on FirebaseAuthException catch (error) {
          debugPrint('Could not send verification email: ${error.code}');
        }
      }
      return _tokenFor(user);
    });
  }

  @override
  Future<IdentityToken?> signInWithGoogle() async {
    final auth = await _auth();
    final googleIdToken = await _googleIdToken();
    if (googleIdToken == null) return null;

    return _guard(() async {
      final credential = await auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: googleIdToken),
      );
      return _tokenFor(credential.user);
    });
  }

  /// Shows Google's sign-in sheet. Returns null if the user cancelled.
  Future<String?> _googleIdToken() async {
    final google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize(
        clientId: Platform.isIOS
            ? DefaultFirebaseOptions.currentPlatform.iosClientId
            : null,
      );
      _googleReady = true;
    }

    final GoogleSignInAccount account;
    try {
      account = await google.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw AuthFailure(
        'Google sign-in failed. Please try again.',
        isNetworkError: error.code == GoogleSignInExceptionCode.interrupted,
      );
    }

    final googleIdToken = account.authentication.idToken;
    if (googleIdToken == null) {
      throw const AuthFailure('Google sign-in failed. Please try again.');
    }
    return googleIdToken;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    final auth = await _auth();
    await _guard(() => auth.sendPasswordResetEmail(email: email));
  }

  @override
  Future<void> sendEmailVerification() async {
    if (!_ready) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.emailVerified) return;
    await _guard(user.sendEmailVerification);
  }

  @override
  Future<void> signOut() async {
    if (!_ready) return;
    try {
      await FirebaseAuth.instance.signOut();
      if (_googleReady) await GoogleSignIn.instance.signOut();
    } catch (error) {
      debugPrint('Firebase sign-out failed: $error');
    }
  }

  @override
  Future<ReauthMethod> reauthMethod() async {
    final auth = await _auth();
    final user = auth.currentUser;
    if (user == null) return ReauthMethod.none;
    final providers = user.providerData.map((info) => info.providerId).toSet();
    if (providers.contains(EmailAuthProvider.PROVIDER_ID)) {
      return ReauthMethod.password;
    }
    if (providers.contains(GoogleAuthProvider.PROVIDER_ID)) {
      return ReauthMethod.google;
    }
    return ReauthMethod.none;
  }

  @override
  Future<void> reauthenticateWithPassword({
    required String email,
    required String password,
  }) async {
    final auth = await _auth();
    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    await _guard(() async {
      final user = auth.currentUser;
      if (user == null) {
        await auth.signInWithCredential(credential);
      } else {
        await user.reauthenticateWithCredential(credential);
      }
    });
  }

  @override
  Future<bool> reauthenticateWithGoogle({String? expectedEmail}) async {
    final auth = await _auth();
    final googleIdToken = await _googleIdToken();
    if (googleIdToken == null) return false;
    final credential = GoogleAuthProvider.credential(idToken: googleIdToken);
    await _guard(() async {
      final user = auth.currentUser;
      if (user != null) {
        // Firebase itself refuses a different account ('user-mismatch').
        await user.reauthenticateWithCredential(credential);
        return;
      }
      final signedIn = await auth.signInWithCredential(credential);
      final email = signedIn.user?.email?.trim().toLowerCase();
      if (expectedEmail != null &&
          email != expectedEmail.trim().toLowerCase()) {
        await signOut();
        throw FirebaseAuthException(code: 'user-mismatch');
      }
    });
    return true;
  }

  @override
  Future<void> deleteSignInAccount() async {
    final auth = await _auth();
    final user = auth.currentUser;
    if (user == null) return;
    await _guard(user.delete);
    if (_googleReady) {
      try {
        await GoogleSignIn.instance.disconnect();
      } catch (error) {
        debugPrint('Google disconnect failed: $error');
      }
    }
  }

  Future<IdentityToken> _tokenFor(User? user) async {
    if (user == null) {
      throw const AuthFailure('Sign-in failed. Please try again.');
    }
    final idToken = await user.getIdToken(true);
    if (idToken == null || idToken.isEmpty) {
      throw const AuthFailure('Sign-in failed. Please try again.');
    }
    return IdentityToken(
      idToken: idToken,
      email: user.email,
      displayName: user.displayName,
      emailVerified: user.emailVerified,
    );
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FirebaseAuthException catch (error) {
      throw authFailureForFirebaseCode(error.code);
    }
  }
}

/// User-facing message for a Firebase Auth error code.
@visibleForTesting
AuthFailure authFailureForFirebaseCode(String code) {
  return switch (code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' ||
    'invalid-login-credentials' => const AuthFailure(
      'Incorrect email or password.',
    ),
    'invalid-email' => const AuthFailure('Enter a valid email address.'),
    'email-already-in-use' => const AuthFailure(
      'An account already exists for this email. Sign in instead.',
    ),
    'weak-password' => const AuthFailure(
      'Choose a stronger password (at least 8 characters).',
    ),
    'user-disabled' => const AuthFailure('This account has been disabled.'),
    'too-many-requests' => const AuthFailure(
      'Too many attempts. Please wait a few minutes and try again.',
    ),
    'network-request-failed' => const AuthFailure(
      'Unable to reach the sign-in service. Check your connection.',
      isNetworkError: true,
    ),
    'account-exists-with-different-credential' => const AuthFailure(
      'This email already uses a different sign-in method. '
      'Sign in with that method instead.',
    ),
    'operation-not-allowed' => const AuthFailure(
      "This sign-in method isn't turned on yet.",
    ),
    'requires-recent-login' => const AuthFailure(
      'For your security, please confirm your password or Google account '
      'again, then try once more.',
    ),
    'user-mismatch' => const AuthFailure(
      "That isn't the account you're signed in with. "
      'Use the same email or Google account.',
    ),
    _ => AuthFailure('Sign-in failed ($code). Please try again.'),
  };
}
