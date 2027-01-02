import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/feedback_sender.dart';
import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';

/// "Send feedback" form, adapted from Çetele's FeedbackScreen:
/// category chips, optional name/email, message, sent state, and an
/// error card with retry + copy-for-email fallback.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  String _category = 'suggestion';
  int _step = 0;
  List<String> _steps(AppLocalizations t) =>
      [t.feedbackStage, t.feedbackPublish, t.feedbackReply, t.feedbackFinish];

  String _subject(AppLocalizations t) {
    final category = _categoryLabels(t)[_category]!;
    return _step == 0 ? category : '$category · ${_steps(t)[_step]}';
  }

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _message = TextEditingController();
  bool _messageError = false;
  bool _emailError = false;
  bool _sending = false;
  bool _sent = false;
  bool _showError = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _message.dispose();
    super.dispose();
  }

  Map<String, String> _categoryLabels(AppLocalizations l10n) => {
        'suggestion': l10n.feedbackCategorySuggestion,
        'bug': l10n.feedbackCategoryBug,
        'other': l10n.feedbackCategoryOther,
      };

  /// No url_launcher dependency in this app: the email fallback copies
  /// the composed feedback so the user can paste it into any mail app.
  Future<void> _copyForEmail(AppLocalizations l10n) async {
    final label = _subject(l10n);
    final body = StringBuffer('[Elver] $label\n\n');
    if (_name.text.trim().isNotEmpty) {
      body.writeln(_name.text.trim());
      body.writeln();
    }
    body.writeln(_message.text.trim());
    body.writeln();
    body.writeln('---');
    body.writeln(FeedbackSender.deviceInfo(l10n.localeName));
    try {
      await Clipboard.setData(ClipboardData(text: body.toString()));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.actionFailedRetry)));
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.feedbackCopied)),
      );
    }
  }

  Future<void> _sendInApp(AppLocalizations l10n) async {
    if (_sending) return;
    final email = _email.text.trim();
    final invalid = email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
    if (_message.text.trim().isEmpty || invalid) {
      setState(() {
        _messageError = _message.text.trim().isEmpty;
        _emailError = invalid;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final label = _subject(l10n);
    setState(() {
      _sending = true;
      _showError = false;
    });
    var ok = false;
    try {
      ok = await FeedbackSender.send(
        categoryLabel: label,
        name: _name.text.trim(),
        email: _email.text.trim(),
        message: _message.text.trim(),
        languageCode: l10n.localeName,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _sent = true;
      } else {
        _showError = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(context, l10n.feedbackTitle),
      body: _sent ? _sentBody(l10n) : _formBody(l10n),
    );
  }

  Widget _sentBody(AppLocalizations t) => Center(
      child: SingleChildScrollView(
          padding: sectionInsets(context),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SectionIntro(t.feedbackSentTitle, t.feedbackSentSub, 'care'),
            const SizedBox(height: 18),
            FilledButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.check_rounded),
                label: Text(t.commonOk)),
          ])));

  Widget _formBody(AppLocalizations t) {
    final labels = _categoryLabels(t);
    final ink = feedForeground(context);
    final muted = AppColors.mutedOf(context);
    final theme = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: AppColors.borderOf(context)));
    InputDecoration field(String title, String? error) => InputDecoration(
        labelText: title,
        alignLabelWithHint: true,
        errorText: error,
        errorMaxLines: 3,
        filled: true,
        fillColor: AppColors.surfaceOf(context),
        enabledBorder: border,
        border: border,
        focusedBorder: border.copyWith(
            borderSide:
                BorderSide(color: AppColors.primaryOf(context), width: 1.5)));
    return ListView(
        padding: sectionInsets(context),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          SectionIntro(t.feedbackWelcome, t.feedbackSubtitle, 'social'),
          const SizedBox(height: 14),
          Wrap(spacing: 7, runSpacing: 2, children: [
            for (final entry in labels.entries)
              ChoiceChip(
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  side: BorderSide.none,
                  avatar: Icon(
                      switch (entry.key) {
                        'suggestion' => Icons.lightbulb_outline_rounded,
                        'bug' => Icons.bug_report_outlined,
                        _ => Icons.chat_bubble_outline_rounded
                      },
                      size: 17,
                      color: _category == entry.key ? Colors.white : ink),
                  label: Text(entry.value,
                      style: TextStyle(
                          color: _category == entry.key ? Colors.white : ink,
                          fontWeight: FontWeight.w700)),
                  selectedColor: const Color(0xff105b49),
                  backgroundColor: AppColors.softOf(context),
                  selected: _category == entry.key,
                  onSelected: _sending
                      ? null
                      : (_) => setState(() => _category = entry.key)),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
              initialValue: _step,
              isExpanded: true,
              decoration: field(t.feedbackStage, null),
              items: [
                for (final (index, label) in _steps(t).indexed)
                  DropdownMenuItem(
                      value: index,
                      child: Text(index == 0 ? t.feedbackAny : label)),
              ],
              onChanged: _sending
                  ? null
                  : (value) => setState(() => _step = value ?? 0)),
          const SizedBox(height: 12),
          TextField(
              controller: _message,
              enabled: !_sending,
              minLines: 4,
              maxLines: 10,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_messageError) setState(() => _messageError = false);
              },
              decoration: field(t.feedbackMessageHint,
                  _messageError ? t.feedbackMessageRequired : null)),
          const SizedBox(height: 10),
          Material(
              color: AppColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                      maintainState: true,
                      enabled: !_sending,
                      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                      title: Text(t.feedbackContact,
                          style: TextStyle(
                              color: _emailError ? theme.error : ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w700)),
                      leading: Icon(Icons.alternate_email_rounded,
                          color: AppColors.primaryOf(context), size: 20),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
                      children: [
                        TextField(
                            controller: _email,
                            enabled: !_sending,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            onChanged: (_) {
                              if (_emailError) {
                                setState(() => _emailError = false);
                              }
                            },
                            decoration: field(t.feedbackEmailHint,
                                _emailError ? t.validEmailError : null)),
                        const SizedBox(height: 12),
                        TextField(
                            controller: _name,
                            enabled: !_sending,
                            autofillHints: const [AutofillHints.name],
                            decoration: field(t.feedbackNameHint, null)),
                      ]))),
          const SizedBox(height: 14),
          if (_showError) ...[
            Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: theme.errorContainer,
                    borderRadius: BorderRadius.circular(18)),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(t.feedbackError,
                          style: TextStyle(
                              color: theme.onErrorContainer, height: 1.35)),
                      const SizedBox(height: 9),
                      OutlinedButton.icon(
                          onPressed: () => _copyForEmail(t),
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          style: OutlinedButton.styleFrom(
                              foregroundColor: theme.onErrorContainer),
                          label: Text(t.feedbackSendViaEmail)),
                    ])),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xff105b49),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48)),
              onPressed: _sending ? null : () => _sendInApp(t),
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_showError ? Icons.refresh : Icons.send_rounded,
                      size: 18),
              label: Text(_sending
                  ? t.feedbackSending
                  : _showError
                      ? t.feedbackRetry
                      : t.feedbackSend)),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.lock_outline_rounded, size: 16, color: muted),
            const SizedBox(width: 8),
            Expanded(
                child: Text(t.feedbackPrivacyNote,
                    style:
                        TextStyle(fontSize: 12.5, height: 1.45, color: muted))),
          ]),
        ]);
  }
}
