import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';

String userError(Object error) {
  if (error is TimeoutException) return 'That took too long. Please try again.';
  if (error is StateError) return error.message.toString();
  if (error is PlatformException) {
    return 'Your device could not complete this action.';
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'invalid-credential' ||
      'user-not-found' ||
      'wrong-password' => 'Check your email and password.',
      'email-already-in-use' => 'An account already uses that email.',
      'weak-password' => 'Choose a password with at least six characters.',
      'network-request-failed' ||
      'unavailable' => 'Check your internet connection and try again.',
      'deadline-exceeded' => 'The service took too long. Try again.',
      'unauthenticated' => 'Sign in again to continue.',
      'permission-denied' ||
      'invalid-argument' ||
      'failed-precondition' ||
      'not-found' ||
      'resource-exhausted' =>
        error.plugin == 'cloud_functions' && error.message != null
            ? error.message!
            : 'This action is unavailable for your account.',
      _ => 'SafeCircle could not complete that action. Please try again.',
    };
  }
  return 'Something went wrong. Please try again.';
}
