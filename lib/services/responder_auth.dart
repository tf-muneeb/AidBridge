import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../app/mesh.dart' show bridgeProvider;

/// Email of the signed-in relief account, or null. Only reading the cloud feed needs it:
/// SOS uplinks stay open to every phone (see firestore.rules).
final responderProvider = StreamProvider<String?>((ref) {
  if (!ref.watch(bridgeProvider).ready) return Stream.value(null);
  return FirebaseAuth.instance.authStateChanges().map((u) => u == null ? null : u.email ?? u.uid);
});

/// Returns null on success, otherwise a message for the person.
Future<String?> signInResponder(String email, String password) async {
  try {
    await FirebaseAuth.instance.signInWithEmailAndPassword(email: email.trim(), password: password);
    return null;
  } on FirebaseAuthException catch (e) {
    return switch (e.code) {
      'network-request-failed' => 'No internet. Sign in when you are online.',
      'operation-not-allowed' => 'Email sign-in is not turned on for this project.',
      'too-many-requests' => 'Too many tries. Wait a few minutes.',
      'user-disabled' => 'This account is disabled.',
      _ => 'Wrong email or password.',
    };
  } catch (e) {
    return 'Sign-in failed: $e';
  }
}

Future<void> signOutResponder() => FirebaseAuth.instance.signOut();
