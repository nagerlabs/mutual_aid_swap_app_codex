import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'deep_link.dart';
import 'demo/demo_store.dart';

/// null = follow the system language. Supported: en, tr, nl, de.
/// Seeded from the persisted choice; see themeModeProvider for why
/// this must not be mutated in MyApp.initState.
final localeProvider = StateProvider<Locale?>((ref) {
  final store = DemoStore.instance;
  return initialLocale(
    saved: store.languageCode,
    chosen: store.languageChosen,
    hint: DeepLink.invitationLanguage,
  );
});

// A first visit can preview the invitation language. Only a choice in the
// app persists it. An explicit system-language preference remains in force.
Locale? initialLocale(
    {required String saved, required bool chosen, String? hint}) {
  if (saved.isNotEmpty) return Locale(saved);
  if (chosen || hint == null || !supportedLanguageCodes.contains(hint)) {
    return null;
  }
  return Locale(hint);
}

const supportedLanguageCodes = ['en', 'tr', 'nl', 'de'];

/// Native name of each supported language, for the language picker.
const languageNativeNames = {
  'en': 'English',
  'tr': 'Türkçe',
  'nl': 'Nederlands',
  'de': 'Deutsch',
};
