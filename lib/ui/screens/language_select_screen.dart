import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/entry_frame.dart';
import '../widgets/elver_feed.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/demo/demo_store.dart';
import '../../core/locale_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/app_logo.dart';
import '../widgets/decorative_pattern.dart';
import 'onboarding_screen.dart';

/// First-launch language selection: shown once, before onboarding,
/// only on a fresh install. Existing users are migrated to
/// "language chosen" and never see this (prefs_migration.dart).
/// Tapping a language applies it immediately so the screen itself
/// previews the choice; Continue proceeds to onboarding.
class LanguageSelectScreen extends ConsumerStatefulWidget {
  final bool useEntryFrame;
  const LanguageSelectScreen({super.key, this.useEntryFrame = kIsWeb});

  @override
  ConsumerState<LanguageSelectScreen> createState() =>
      _LanguageSelectScreenState();
}

class _LanguageSelectScreenState extends ConsumerState<LanguageSelectScreen> {
  String _selected = '';

  @override
  void initState() {
    super.initState();
    final preview = ref.read(localeProvider) ??
        WidgetsBinding.instance.platformDispatcher.locale;
    _selected = supportedLanguageCodes.contains(preview.languageCode)
        ? preview.languageCode
        : 'en';
  }

  void _pick(String code) {
    setState(() => _selected = code);
    DemoStore.instance.setLanguageCode(code);
    ref.read(localeProvider.notifier).state = Locale(code);
  }

  void _continue() {
    DemoStore.instance.setLanguageCode(_selected);
    DemoStore.instance.setLanguageChosen();
    ref.read(localeProvider.notifier).state = Locale(_selected);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const OnboardingScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (widget.useEntryFrame) {
      return EntryFrame(
          chooseLanguage: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.languageSelectTitle,
                  style: TextStyle(
                      color: feedForeground(context),
                      fontWeight: FontWeight.w800,
                      fontSize: 24)),
              const SizedBox(height: 6),
              Text(l10n.languageSelectSubtitle,
                  style: TextStyle(color: AppColors.mutedOf(context))),
              const SizedBox(height: 14),
              for (final code in supportedLanguageCodes) ...[
                _LanguageOption(
                    onPaper: true,
                    label: languageNativeNames[code] ?? code,
                    selected: _selected == code,
                    onTap: () => _pick(code)),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              FilledButton(
                  onPressed: _continue,
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50)),
                  child: Text(l10n.languageContinue)),
            ],
          ));
    }
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Stack(
          children: [
            const Positioned.fill(child: DecorativePattern(opacity: 0.10)),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: AppLogo(size: 72)),
                        const SizedBox(height: 20),
                        Text(
                          l10n.languageSelectTitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.languageSelectSubtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.85),
                            fontSize: 13.5,
                          ),
                        ),
                        const SizedBox(height: 24),
                        for (final code in supportedLanguageCodes) ...[
                          _LanguageOption(
                            label: languageNativeNames[code] ?? code,
                            selected: _selected == code,
                            onTap: () => _pick(code),
                          ),
                          const SizedBox(height: 10),
                        ],
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: _continue,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.amber,
                            foregroundColor: AppColors.primaryDark,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          child: Text(l10n.languageContinue),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LanguageOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LanguageOption({
    this.onPaper = false,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        focusColor: const Color(0x55ff7800),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: onPaper
                ? (selected ? const Color(0xff105b49) : feedSurface(context))
                : selected
                    ? Colors.white
                    : Colors.white.withOpacity(0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: onPaper
                  ? (selected
                      ? const Color(0xff105b49)
                      : AppColors.borderOf(context))
                  : selected
                      ? AppColors.amber
                      : Colors.white.withOpacity(0.35),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: onPaper
                        ? (selected ? Colors.white : feedForeground(context))
                        : selected
                            ? AppColors.primaryDark
                            : Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                color: onPaper
                    ? (selected ? Colors.white : AppColors.mutedOf(context))
                    : selected
                        ? AppColors.primary
                        : Colors.white.withOpacity(0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
