import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import 'elver_feed.dart';

/// One input layout for neighbour, group and community threads.
class ChatComposer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback send, photo, file;
  final bool enabled;
  const ChatComposer(
      {super.key,
      required this.controller,
      this.focusNode,
      required this.enabled,
      required this.send,
      required this.photo,
      required this.file});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final edge = OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide(color: AppColors.borderOf(context)));
    return SafeArea(
        top: false,
        child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 12, 12),
            child: LayoutBuilder(
                builder: (context, c) =>
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      if (c.maxWidth < 390)
                        PopupMenuButton<bool>(
                            tooltip: t.threadMedia,
                            enabled: enabled,
                            icon: Icon(Icons.add_circle_outline_rounded,
                                color: enabled ? ink : null),
                            onSelected: (isPhoto) {
                              if (enabled) (isPhoto ? photo : file)();
                            },
                            itemBuilder: (_) => [
                                  for (final image in [true, false])
                                    PopupMenuItem(
                                        value: image,
                                        child: Row(children: [
                                          Icon(image
                                              ? Icons.photo_outlined
                                              : Icons.attach_file_rounded),
                                          const SizedBox(width: 10),
                                          Flexible(
                                              child: Text(image
                                                  ? t.sendPhoto
                                                  : t.sendFile)),
                                        ])),
                                ])
                      else ...[
                        IconButton(
                            tooltip: t.sendPhoto,
                            icon: const Icon(Icons.photo_outlined),
                            onPressed: enabled ? photo : null),
                        IconButton(
                            tooltip: t.sendFile,
                            icon: const Icon(Icons.attach_file_rounded),
                            onPressed: enabled ? file : null),
                      ],
                      Expanded(
                          child: CallbackShortcuts(
                              bindings: {
                            if (enabled) ...{
                              const SingleActivator(LogicalKeyboardKey.enter,
                                  control: true, includeRepeats: false): send,
                              const SingleActivator(LogicalKeyboardKey.enter,
                                  meta: true, includeRepeats: false): send,
                            }
                          },
                              child: TextField(
                                  controller: controller,
                                  focusNode: focusNode,
                                  enabled: enabled,
                                  minLines: 1,
                                  maxLines: MediaQuery.sizeOf(context).height -
                                              MediaQuery.viewInsetsOf(context)
                                                  .bottom <
                                          520
                                      ? 2
                                      : 4,
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) {
                                    if (enabled) send();
                                  },
                                  decoration: InputDecoration(
                                      hintText: t.writeMessageHint,
                                      hintMaxLines: 1,
                                      hintStyle: TextStyle(
                                          color: AppColors.mutedOf(context)),
                                      filled: true,
                                      fillColor: AppColors.surfaceOf(context),
                                      enabledBorder: edge,
                                      disabledBorder: edge,
                                      focusedBorder: edge.copyWith(
                                          borderSide: BorderSide(
                                              color:
                                                  AppColors.primaryOf(context),
                                              width: 1.5)),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 16, vertical: 12))))),
                      const SizedBox(width: 8),
                      IconButton.filled(
                          tooltip: t.sendMessage,
                          onPressed: enabled ? send : null,
                          style: IconButton.styleFrom(
                              backgroundColor: const Color(0xff105b49),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor:
                                  AppColors.borderOf(context),
                              disabledForegroundColor:
                                  AppColors.mutedOf(context),
                              minimumSize: const Size.square(48)),
                          icon: const Icon(Icons.send_rounded, size: 20)),
                    ]))));
  }
}

class ChatFrame extends StatelessWidget {
  final Widget child;
  const ChatFrame({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Center(
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840), child: child));
}

BoxDecoration chatBubbleStyle(BuildContext context, bool mine,
        {bool pinned = false}) =>
    BoxDecoration(
        color: mine ? const Color(0xff105b49) : AppColors.surfaceOf(context),
        border: pinned
            ? Border.all(color: feedOrange, width: 1.5)
            : mine
                ? null
                : Border.all(color: AppColors.borderOf(context)),
        borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18)));

double chatWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * .8).clamp(0, 600).toDouble();
