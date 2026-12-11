import 'package:myhealthtrackr/services/auth_service.dart';
import 'package:myhealthtrackr/services/identity_provider.dart';

/// An [IdentityProvider] that signs anyone in without Firebase.
class FakeIdentityProvider implements IdentityProvider {
  final calls = <String>[];

  /// Thrown by the next sign-in, account creation or reset instead of succeeding.
  AuthFailure? failure;

  /// What Google sign-in returns; null means the user cancelled.
  IdentityToken? googleIdentity = const IdentityToken(
    idToken: 'google-token',
    email: 'g@example.com',
    displayName: 'Google User',
    emailVerified: true,
  );

  bool emailVerified = true;

  void _maybeFail() {
    final error = failure;
    if (error != null) throw error;
  }

  @override
  Future<IdentityToken> signInWithEmail({
    required String email,
    required String password,
  }) async {
    calls.add('signIn $email $password');
    _maybeFail();
    return IdentityToken(
      idToken: 'token-for-$email',
      email: email,
      emailVerified: emailVerified,
    );
  }

  @override
  Future<IdentityToken> createAccountWithEmail({
    required String name,
    required String email,
    required String password,
  }) async {
    calls.add('create $name $email $password');
    _maybeFail();
    return IdentityToken(
      idToken: 'token-for-$email',
      email: email,
      displayName: name,
      emailVerified: false,
    );
  }

  @override
  Future<IdentityToken?> signInWithGoogle() async {
    calls.add('google');
    _maybeFail();
    return googleIdentity;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    calls.add('reset $email');
    _maybeFail();
  }

  @override
  Future<void> sendEmailVerification() async => calls.add('verify');

  @override
  Future<void> signOut() async => calls.add('signOut');

  /// What [reauthMethod] reports.
  ReauthMethod method = ReauthMethod.password;

  /// What Google re-confirmation returns; false means the user cancelled.
  bool googleReauthResult = true;

  /// Thrown by [deleteSignInAccount] instead of succeeding.
  AuthFailure? deleteFailure;

  @override
  Future<ReauthMethod> reauthMethod() async => method;

  @override
  Future<void> reauthenticateWithPassword({
    required String email,
    required String password,
  }) async {
    calls.add('reauth $email $password');
    _maybeFail();
  }

  @override
  Future<bool> reauthenticateWithGoogle({String? expectedEmail}) async {
    calls.add('reauthGoogle $expectedEmail');
    _maybeFail();
    return googleReauthResult;
  }

  @override
  Future<void> deleteSignInAccount() async {
    calls.add('deleteSignIn');
    final error = deleteFailure;
    if (error != null) throw error;
  }
}
