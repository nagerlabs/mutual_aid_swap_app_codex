import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/chat_composer.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/elver_feed.dart';
import '../../core/chat_meeting.dart';
import '../widgets/chat_meeting.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/status.dart';
import '../../core/inbox.dart';
import '../../core/models/application_model.dart';
import '../../core/models/message_model.dart';
import '../../core/models/request_model.dart';
import '../../core/providers.dart';
import '../../core/repositories/message_repository.dart';
import '../../core/application_flow.dart';
import '../../core/owner_actions.dart';
import '../widgets/owner_feedback.dart';
import '../../core/connections_logic.dart';
import '../../core/rate_limiter.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/thread_history.dart';
import '../widgets/translatable_text.dart';
import '../widgets/application_intro.dart';
import '../widgets/chat_bits.dart';
import '../widgets/presence_bits.dart';
import '../../core/chat_presence.dart';
import '../widgets/error_state.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/safety_menu.dart';
import 'public_profile_screen.dart';
import 'request_detail_screen.dart';

class ChatScreen extends ConsumerStatefulWidget {
  final RequestModel request;
  final ApplicationModel application;

  const ChatScreen({
    super.key,
    required this.request,
    required this.application,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late String _status = widget.application.status;
  bool _completing = false;
  bool _accessLost = false;
  bool? _rated;
  bool _checkingRating = false;
  int _retryStars = 0;
  String _retryComment = '';

  bool get _eligible =>
      _status == ApplicationStatus.completed &&
      !_otherBlocked &&
      _uid.isNotEmpty &&
      _otherUid.isNotEmpty &&
      _otherUid != _uid &&
      (_isOwner || _uid == _app.applicantId) &&
      _app.requestId == widget.request.id;

  Future<void> _checkRating() async {
    if (!_eligible || _checkingRating || _rated != null || _completing) return;
    setState(() => _checkingRating = true);
    try {
      final rated =
          await ref.read(ratingRepositoryProvider).hasRated(_app.id, _uid);
      if (mounted) setState(() => _rated = rated);
    } catch (_) {
      // Unknown is distinct from an unrated connection. Offer retry.
    } finally {
      if (mounted) setState(() => _checkingRating = false);
    }
  }

  late ApplicationModel _app = widget.application;
  final _controller = TextEditingController();
  final _messageFocus = FocusNode();
  final _scrollController = ScrollController();
  DateTime? _readMarkedThrough;
  Stream<List<MessageModel>>? _messages;
  StreamSubscription<List<ApplicationModel>>? _appSub;
  String _partnerName = '';
  int _activeCount = 0;
  bool _selecting = false;
  List<ChatPresence> _presence = const [];
  StreamSubscription<List<ChatPresence>>? _presenceSub;
  // Repository captured on first use: dispose() must not touch ref.
  MessageRepository? _presenceRepo;
  late final TypingSignal _typing = TypingSignal((typing) {
    if (!DemoStore.instance.presenceEnabled) return;
    _presenceRepo ??= ref.read(messageRepositoryProvider);
    _presenceRepo!.setChatTyping(widget.application.id, _uid, _myName, typing);
  });

  String get _myName => DemoStore.instance.demoMode
      ? DemoStore.instance.profileName
      : (currentFirebaseUser()?.displayName ?? '');
  DateTime? _lastPartnerActivity;

  Stream<List<MessageModel>> _watch() => ref
      .read(messageRepositoryProvider)
      .watchMessages(widget.application.id, limit: kChatHistoryLimit);

  void _retry() => setState(() => _messages = _watch());

  /// Messages arriving while this screen is open are read by
  /// definition; advance readState so leaving does not resurrect
  /// an unread badge for messages already seen.
  void _markSeen(List<MessageModel> list) {
    DateTime? latest;
    for (final m in list) {
      if (m.senderId == _otherUid &&
          (_lastPartnerActivity == null ||
              m.createdAt.isAfter(_lastPartnerActivity!))) {
        // Field update only; the StreamBuilder rebuild that
        // delivered this list renders the header with it.
        _lastPartnerActivity = m.createdAt;
      }
    }
    for (final m in list) {
      if (m.senderId != _uid &&
          (latest == null || m.createdAt.isAfter(latest))) {
        latest = m.createdAt;
      }
    }
    if (latest == null) return;
    if (_readMarkedThrough != null && !_readMarkedThrough!.isBefore(latest)) {
      return;
    }
    _readMarkedThrough = latest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(personalRepositoryProvider)
          .markRead(_uid, widget.application.id);
      if (DemoStore.instance.presenceEnabled) {
        ref
            .read(messageRepositoryProvider)
            .markChatReadPresence(widget.application.id, _uid, _myName);
      }
    });
  }

  String get _uid {
    if (DemoStore.instance.demoMode) return DemoStore.demoUid;
    return currentFirebaseUid();
  }

  bool get _isOwner => _uid == widget.application.ownerId;
  String get _otherUid =>
      _isOwner ? widget.application.applicantId : widget.application.ownerId;
  bool get _otherBlocked => DemoStore.instance.isBlocked(_otherUid);
  bool get _canWrite =>
      !_accessLost &&
      !_otherBlocked &&
      isChatWritable(_status, _app.chatReopenState);

  bool get _isArchive => isChatArchive(_status, _app.chatReopenState);

  /// Select lives in the app bar (not above the input, where it was
  /// an accidental-tap risk) and always asks first, spelling out
  /// the capacity / waitlist effect.
  Future<void> _confirmSelect() async {
    final l10n = AppLocalizations.of(context)!;
    final capacity = widget.request.capacity;
    final occupied = _activeCount > widget.request.acceptedCount
        ? _activeCount
        : widget.request.acceptedCount;
    final lastSpot = capacity > 0 && occupied + 1 >= capacity;
    final name = _partnerName.isEmpty ? l10n.userFallback : _partnerName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        title: Text(l10n.selectPerson),
        content: Text(capacity == 0
            ? l10n.selectConfirmUnlimited(name)
            : lastSpot
                ? l10n.selectConfirmLastSpot(name, capacity)
                : l10n.selectConfirmBody(name, capacity, occupied)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.how_to_reg_rounded, size: 18),
            label: Text(l10n.selectPerson),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _select();
  }

  /// Owner selects this person from the chat. Filling the last
  /// spot moves everyone else to the waitlist with a notification.
  Future<void> _select() async {
    final l10n = AppLocalizations.of(context)!;
    if (_selecting ||
        _otherBlocked ||
        _accessLost ||
        _status != ApplicationStatus.chatting) {
      return;
    }
    final actions = ref.read(ownerActionsProvider);
    setState(() => _selecting = true);
    try {
      final result = await actions.select(widget.request, _app);
      if (!mounted) return;
      showOwnerResult(context, actions, widget.request, InterestUpdate.waitlist,
          result, l10n.connectionAcceptedTitle);
    } on CapacityFullException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.groupFull)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.actionFailedRetry)));
      }
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _checkRating();
    ref.read(personalRepositoryProvider).markRead(_uid, widget.application.id);
    if (DemoStore.instance.presenceEnabled) {
      _presenceSub = ref
          .read(messageRepositoryProvider)
          .watchChatPresence(widget.application.id)
          .listen((list) {
        if (mounted) setState(() => _presence = list);
      }, onError: (_) {});
      ref
          .read(messageRepositoryProvider)
          .markChatReadPresence(widget.application.id, _uid, _myName);
    }
    _controller.addListener(() {
      if (DemoStore.instance.presenceEnabled && _canWrite) {
        _typing.onTextChanged(_controller.text);
      }
    });
    _partnerName = _isOwner ? '' : widget.request.ownerName;
    _loadPartnerName();
    // Live status + capacity: the constructor snapshot goes stale
    // when the other side selects/waitlists/completes, and Select
    // must disable once the listing is full.
    _appSub = ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid, focusId: widget.application.id)
        .listen((apps) {
      if (!mounted) return;
      var active = 0;
      ApplicationModel? live;
      for (final a in apps) {
        if (a.requestId != widget.request.id) continue;
        if (a.status == ApplicationStatus.active) active++;
        if (a.id == widget.application.id) live = a;
      }
      setState(() {
        _activeCount = active;
        _accessLost = live == null
            ? !DemoStore.instance.demoMode
            : live.ownerId != widget.request.ownerId ||
                live.applicantId != widget.application.applicantId ||
                // A local block is reversible and tracked separately from loss of access.
                !visibleApplication(live, _uid, (_) => false);
        if (live != null && !_accessLost) {
          _status = live.status;
          _app = live;
        }
      });
      if (!_accessLost) _checkRating();
    }, onError: (_) {
      if (mounted) setState(() => _accessLost = true);
    });
  }

  Future<void> _loadPartnerName() async {
    if (_partnerName.isNotEmpty) return;
    try {
      final user = await ref.read(userRepositoryProvider).getUser(_otherUid);
      if (mounted && user != null && user.name.isNotEmpty) {
        setState(() => _partnerName = user.name);
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _partnerName = AppLocalizations.of(context)?.userFallback ?? '';
    });
  }

  String _statusLine(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (widget.request.isCancelled && _status != ApplicationStatus.completed) {
      return l10n.notifEventCancelledTitle;
    }
    final status = switch (_status) {
      ApplicationStatus.pending => l10n.statusPending,
      ApplicationStatus.chatting => l10n.statusChatting,
      ApplicationStatus.active => l10n.statusActive,
      ApplicationStatus.waitlisted => l10n.waitlisted,
      'completed' => l10n.completed,
      ApplicationStatus.notSelected => l10n.statusNotSelected,
      ApplicationStatus.rejected => l10n.statusRejected,
      ApplicationStatus.withdrawn => l10n.statusWithdrawn,
      ApplicationStatus.removed => l10n.notifParticipantRemovedTitle,
      _ => _status,
    };
    // Honest activity only: last message from the partner in this
    // thread, never a fake "Online" presence.
    final last = _lastPartnerActivity;
    if (last == null) return status;
    final diff = DateTime.now().difference(last);
    final ago = diff.inMinutes < 1
        ? l10n.timeNow
        : diff.inMinutes < 60
            ? l10n.minutesAgo(diff.inMinutes)
            : diff.inHours < 24
                ? l10n.hoursAgo(diff.inHours)
                : l10n.daysAgo(diff.inDays);
    return '$status · $ago';
  }

  @override
  void dispose() {
    _appSub?.cancel();
    _presenceSub?.cancel();
    _typing.dispose();
    _messageFocus.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _sending = false;

  void _insert(String draft, {MeetingMessage? replace}) {
    if (!_canWrite || _sending) return;
    final old = _controller.text;
    final next =
        replace?.replaceWith(draft) ?? (old.isEmpty ? draft : '$old\n$draft');
    if (next.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.meetLong)));
      return;
    }
    _controller.value = TextEditingValue(
        text: next, selection: TextSelection.collapsed(offset: next.length));
  }

  MeetingMessage? _draftMeeting() {
    final block =
        MeetingMessage.read(_controller.text, meetingTitles, meetingReplies);
    return block != null && !block.isReply ? block : null;
  }

  Future<void> _suggest([ChatMeeting? previous]) async {
    if (!_canWrite || _sending) return;
    final original = _controller.text;
    final draft = _draftMeeting();
    final result = await showModalBottomSheet<ChatMeeting>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: feedSurface(context),
        constraints: const BoxConstraints(maxWidth: 510),
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        builder: (_) => MeetingEditor(
            previous: draft?.meeting ?? previous, editing: draft != null));
    if (!mounted || result == null || _controller.text != original) return;
    _insert(result.message(AppLocalizations.of(context)!.meetTitle),
        replace: draft);
  }

  Widget _introCard(AppLocalizations t) {
    final muted = AppColors.mutedOf(context);
    final style =
        TextStyle(color: feedForeground(context), fontSize: 14, height: 1.45);
    return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.softOf(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.borderOf(context))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_isOwner ? t.partnerIntroLabel : t.noteMine,
              style: TextStyle(
                  color: AppColors.primaryOf(context),
                  fontSize: 13,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (_isOwner)
            ApplicationIntro(application: _app, style: style, muted: muted)
          else
            Text(_app.intro, style: style)
        ]));
  }

  Widget _startPanel(AppLocalizations t) {
    final chatting = _status == ApplicationStatus.chatting;
    final canStart =
        _canWrite && (chatting || _status == ApplicationStatus.active);
    final sample = _isOwner
        ? t.firstChatPrivate
        : widget.request.isGroup
            ? t.firstChatGroup
            : t.firstChatDetails;
    return ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        children: [
          if (canStart) ...[
            Row(children: [
              const CircleAvatar(
                  backgroundColor: Color(0xffffe6ce),
                  foregroundColor: feedInk,
                  child: Icon(Icons.forum_outlined)),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(
                      !chatting
                          ? t.firstChatActive
                          : _isOwner
                              ? t.firstChatOwner
                              : t.firstChatApplicant,
                      style: TextStyle(
                          color: feedForeground(context),
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          height: 1.2)))
            ]),
            if (chatting)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(t.firstChatIntro,
                      style: TextStyle(
                          color: AppColors.mutedOf(context), height: 1.4))),
            const SizedBox(height: 16)
          ],
          if (_app.intro.trim().isNotEmpty) _introCard(t),
          if (canStart)
            ValueListenableBuilder<TextEditingValue>(
                valueListenable: _controller,
                builder: (_, value, child) => value.text.isNotEmpty || _sending
                    ? const SizedBox.shrink()
                    : child!,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(sample,
                          style: TextStyle(
                              color: feedForeground(context), height: 1.45)),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                          icon: const Icon(Icons.edit_note_rounded),
                          label: Text(t.firstChatEdit,
                              textAlign: TextAlign.center),
                          onPressed: () {
                            if (_controller.text.isNotEmpty ||
                                !_canWrite ||
                                _sending) {
                              return;
                            }
                            _insert(sample);
                            _messageFocus.requestFocus();
                          })
                    ]))
          else if (_canWrite)
            Text(t.noMessagesYet, textAlign: TextAlign.center)
        ]);
  }

  Widget _shortcuts(AppLocalizations t) {
    final ink = feedForeground(context);
    return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (_, value, child) => FilledButton.icon(
                  onPressed: () => _suggest(),
                  icon: const Icon(Icons.calendar_month_outlined, size: 17),
                  label: Text(
                      _draftMeeting() == null ? t.meetSuggest : t.meetEdit),
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xff105b49),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 13)))),
          for (final reply in [t.meetWhen, t.meetOnWay, t.meetThanks])
            Padding(
                padding: const EdgeInsetsDirectional.only(start: 7),
                child: ActionChip(
                    label: Text(reply, style: TextStyle(color: ink)),
                    backgroundColor: AppColors.softOf(context),
                    shape: const StadiumBorder(),
                    side: BorderSide.none,
                    onPressed: () => _insert(reply))),
        ]));
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || !_canWrite || _sending) return;
    if (text.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.meetLong)));
      return;
    }
    _sending = true;
    try {
      await _sendInner(text);
    } catch (_) {
      // Never lose the typed message on a failed send.
      if (mounted && _controller.text.isEmpty) _controller.text = text;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> _sendInner(String text) async {
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    if (!mounted || !_canWrite || _controller.text.trim() != text) return;
    _controller.clear();
    _typing.stop();
    await ref.read(messageRepositoryProvider).sendMessage(
          applicationId: widget.application.id,
          senderId: _uid,
          text: text,
        );
    if (!mounted) return;
    unawaited(_messageNotice());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendPhoto() async {
    if (!_canWrite) return;
    final bytes = await pickChatPhoto(context);
    if (bytes == null || !mounted) return;
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    if (!mounted || !_canWrite) return;
    try {
      await ref.read(messageRepositoryProvider).sendPhotoMessage(
            applicationId: widget.application.id,
            senderId: _uid,
            bytes: bytes,
          );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    unawaited(_messageNotice());
  }

  Future<void> _sendFile() async {
    if (!_canWrite || _sending) return;
    final file = await pickChatFileWithFeedback(context);
    if (file == null || !mounted) return;
    if (!await RateLimiter.tryAcquire('messages', kMessageLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.rateLimitReached)));
      return;
    }
    if (!mounted || !_canWrite || _sending) return;
    _sending = true;
    try {
      await ref.read(messageRepositoryProvider).sendFileMessage(
            applicationId: widget.application.id,
            senderId: _uid,
            file: file,
          );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLocalizations.of(context)!.errorStateHint)));
      }
      return;
    } finally {
      _sending = false;
    }
    if (!mounted) return;
    unawaited(_messageNotice());
  }

  // A notification failure must never restore a message already delivered.
  Future<void> _messageNotice() async {
    try {
      final otherUid = _uid == widget.application.ownerId
          ? widget.application.applicantId
          : widget.application.ownerId;
      final now = DateTime.now();
      final day =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      await ref.read(notificationRepositoryProvider).notify(
            recipientId: otherUid,
            type: NotificationType.messageReceived,
            actorId: _uid,
            actorName: currentFirebaseUser()?.displayName ??
                DemoStore.instance.profileName,
            listingId: widget.request.id,
            listingTitle: widget.request.title,
            applicationId: widget.application.id,
            dedupeKey: 'msg_${widget.application.id}_${otherUid}_$day',
          );
    } catch (_) {
      // The chat stream remains the source of truth.
    }
  }

  String get _myDisplayName =>
      currentFirebaseUser()?.displayName ?? DemoStore.instance.profileName;

  Future<void> _notifyReopen(String type) async {
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: _otherUid,
          type: type,
          actorId: _uid,
          actorName: _myDisplayName,
          listingId: widget.request.id,
          listingTitle: widget.request.title,
          applicationId: widget.application.id,
        );
  }

  Future<void> _requestReopen() async {
    final l10n = AppLocalizations.of(context)!;
    if (_otherBlocked) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.blockedChatNote)));
      return;
    }
    if (!await RateLimiter.tryAcquire('chat_reopen', kChatReopenLimit)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.rateLimitReached)));
      return;
    }
    try {
      await ref
          .read(applicationRepositoryProvider)
          .requestChatReopen(widget.application.id, _uid);
      await _notifyReopen(NotificationType.chatReopenRequest);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _app = _app.copyWith(
        chatReopenState: ChatReopenState.requested,
        chatReopenRequestedBy: _uid,
        chatReopenRequestedAt: DateTime.now(),
      );
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.chatReopenSentSnack)));
  }

  /// Always confirm before changing access to a conversation.
  Future<void> _confirmArchiveAction(String action) async {
    final l10n = AppLocalizations.of(context)!;
    final (title, body) = switch (action) {
      'accept' => (l10n.chatReopenAccept, l10n.chatArchiveNote),
      'decline' => (l10n.chatReopenDecline, l10n.chatReopenDeclinedNote),
      _ => (l10n.chatMessageAgain, l10n.chatArchiveNote),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(title)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    switch (action) {
      case 'accept':
        await _respondReopen(true);
      case 'decline':
        await _respondReopen(false);
      default:
        await _requestReopen();
    }
  }

  Future<void> _respondReopen(bool accept) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .respondChatReopen(widget.application.id, _uid, accept: accept);
      await _notifyReopen(accept
          ? NotificationType.chatReopenAccepted
          : NotificationType.chatReopenDeclined);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _app = _app.copyWith(
          chatReopenState:
              accept ? ChatReopenState.open : ChatReopenState.declined);
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            accept ? l10n.chatReopenedSnack : l10n.chatReopenDeclinedSnack)));
  }

  Future<void> _deleteArchive() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.chatArchiveDeleteTitle),
        content: Text(l10n.chatArchiveDeleteBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .hideChatArchive(widget.application.id, _uid);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.errorStateHint)));
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.chatArchiveDeletedSnack)));
    Navigator.of(context).pop();
  }

  /// Completed connection: read-only archive banner with the
  /// reopen flow (request / accept / decline) and own-view delete.
  Widget _archiveBanner() {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final state = _app.chatReopenState;
    final requestedByMe = _app.chatReopenRequestedBy == _uid;
    final canAsk = canRequestChatReopen(
      status: _status,
      chatReopenState: state,
      requestedAt: _app.chatReopenRequestedAt,
    );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.softOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined,
                  size: 17, color: AppColors.primaryOf(context)),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(l10n.chatArchiveTitle,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryOf(context)))),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            state == ChatReopenState.requested && requestedByMe
                ? l10n.chatReopenRequestSent
                : state == ChatReopenState.requested
                    ? l10n.chatReopenIncoming(
                        _partnerName.isEmpty ? l10n.userFallback : _partnerName)
                    : state == ChatReopenState.declined && !canAsk
                        ? l10n.chatReopenDeclinedNote
                        : l10n.chatArchiveNote,
            style: TextStyle(fontSize: 12.5, height: 1.35, color: muted),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (state == ChatReopenState.requested && !requestedByMe) ...[
              FilledButton(
                  onPressed: _otherBlocked
                      ? null
                      : () => _confirmArchiveAction('accept'),
                  child: Text(l10n.chatReopenAccept)),
              OutlinedButton(
                  onPressed: () => _confirmArchiveAction('decline'),
                  child: Text(l10n.chatReopenDecline)),
            ] else if (canAsk &&
                state != ChatReopenState.requested &&
                !_otherBlocked)
              OutlinedButton.icon(
                  onPressed: () => _confirmArchiveAction('request'),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
                  label: Text(l10n.chatMessageAgain)),
            if (_eligible && !_completing)
              if (_checkingRating)
                const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
              else if (_rated == true)
                Chip(
                    avatar: const Icon(Icons.check_circle_outline, size: 17),
                    label: Text(l10n.ratingSaved))
              else
                FilledButton.icon(
                    onPressed: _rated == null
                        ? _checkRating
                        : () => _complete(later: true),
                    icon: Icon(
                        _rated == null
                            ? Icons.refresh_rounded
                            : Icons.star_outline_rounded,
                        size: 18),
                    label: Text(
                        _rated == null ? l10n.commonRetry : l10n.rateHelp)),
          ]),
        ],
      ),
    );
  }

  Future<void> _complete({bool later = false}) async {
    if (_completing ||
        (later
            ? !_eligible || _rated != false
            : _status != ApplicationStatus.active)) {
      return;
    }
    if (_retryStars > 0) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    var comment = _retryComment;
    var selected = _retryStars;
    final stars = await showDialog<int>(
      context: context,
      builder: (ctx) {
        // No pre-selected stars: rating must be an explicit tap,
        // and completing without a rating is a first-class choice.
        return StatefulBuilder(
          builder: (ctx, setSt) => AlertDialog(
            scrollable: true,
            backgroundColor: feedSurface(ctx),
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(later
                ? AppLocalizations.of(ctx)!.rateHelp
                : AppLocalizations.of(ctx)!.completeHelpTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AppColors.softOf(ctx),
                      borderRadius: BorderRadius.circular(14)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.request.displayTitle(ctx),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: AppColors.textOf(ctx),
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 5),
                        Text(
                            later
                                ? _partnerName
                                : widget.request.capacity == 1
                                    ? AppLocalizations.of(ctx)!.finishSingle
                                    : AppLocalizations.of(ctx)!.finishGroup,
                            style: TextStyle(
                                color: AppColors.textOf(ctx),
                                fontSize: 13,
                                height: 1.4)),
                      ]),
                ),
                const SizedBox(height: 16),
                Text(AppLocalizations.of(ctx)!.howWasExperience),
                const SizedBox(height: 4),
                Text(
                    later || selected > 0
                        ? AppLocalizations.of(ctx)!.ratingOnce
                        : AppLocalizations.of(ctx)!.ratingPickStars,
                    style: TextStyle(
                        fontSize: 12.5, color: AppColors.mutedOf(ctx))),
                const SizedBox(height: 10),
                Row(
                  children: List.generate(5, (i) {
                    return Expanded(
                        child: Semantics(
                            selected: selected == i + 1,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              tooltip: '${i + 1}/5',
                              icon: Icon(
                                i < selected
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                color: AppColors.amberOf(ctx),
                                size: 30,
                              ),
                              onPressed: () => setSt(() => selected = i + 1),
                            )));
                  }),
                ),
                const SizedBox(height: 10),
                if (selected > 0)
                  TextFormField(
                    key: const ValueKey('rating-comment'),
                    initialValue: comment,
                    onChanged: (v) => comment = v,
                    maxLength: 300,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(ctx)!.ratingCommentHint,
                      counterText: '',
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(AppLocalizations.of(ctx)!.commonCancel)),
              if (!later)
                TextButton(
                    onPressed: () => Navigator.pop(ctx, -1),
                    child: Text(AppLocalizations.of(ctx)!.skipRating)),
              FilledButton(
                  onPressed:
                      selected == 0 ? null : () => Navigator.pop(ctx, selected),
                  child: Text(later
                      ? AppLocalizations.of(ctx)!.commonSend
                      : AppLocalizations.of(ctx)!.commonComplete)),
            ],
          ),
        );
      },
    );
    if (stars == null || !mounted || _completing || _otherBlocked) {
      return;
    }
    if (later) {
      if (!_eligible || _rated != false || stars < 1) return;
      setState(() => _completing = true);
      try {
        await ref.read(ratingRepositoryProvider).addRating(
            applicationId: _app.id,
            requestId: widget.request.id,
            fromUid: _uid,
            toUid: _otherUid,
            stars: stars,
            comment: comment.trim());
        if (mounted) setState(() => _rated = true);
      } catch (_) {
        _retryStars = stars;
        _retryComment = comment;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(AppLocalizations.of(context)!.ratingFailed)));
        }
      } finally {
        if (mounted) setState(() => _completing = false);
      }
      return;
    }
    if (_status != ApplicationStatus.active) return;
    setState(() => _completing = true);
    var completed = false;
    InterestResult? followUp;
    final ownerActions = ref.read(ownerActionsProvider);
    final actor = _uid;
    final actorName =
        currentFirebaseUser()?.displayName ?? DemoStore.instance.profileName;
    final connection = widget.application;
    final listing = widget.request;
    try {
      final applicationRepo = ref.read(applicationRepositoryProvider);
      final notificationRepo = ref.read(notificationRepositoryProvider);
      final ratingRepo = ref.read(ratingRepositoryProvider);
      await applicationRepo.setStatus(
          connection.id, ApplicationStatus.completed);
      completed = true;
      if (mounted) {
        setState(() {
          _status = ApplicationStatus.completed;
          _app = _app.copyWith(status: _status);
        });
      }
      // Both repositories close single-place listings with the application.
      if (listing.capacity == 1 && actor == connection.ownerId) {
        followUp = await ownerActions.reconcile(listing, InterestUpdate.close);
      }
      // Rate the other party, never yourself. stars == -1 means the
      // user explicitly skipped rating; completion still counts.
      final otherUid = actor == connection.ownerId
          ? connection.applicantId
          : connection.ownerId;
      if (stars > 0) {
        await ratingRepo.addRating(
          applicationId: connection.id,
          requestId: listing.id,
          fromUid: actor,
          toUid: otherUid,
          stars: stars,
          comment: comment.trim(),
        );
        _rated = true;
      } else {
        _rated = false;
      }
      await notificationRepo.notify(
        recipientId: otherUid,
        type: NotificationType.helpCompleted,
        actorId: actor,
        actorName: actorName,
        listingId: listing.id,
        listingTitle: listing.title,
        applicationId: connection.id,
        stars: stars > 0 ? stars : 0,
      );
    } catch (_) {
      if (!mounted) return;
      final t = AppLocalizations.of(context)!;
      if (completed && stars > 0 && _rated != true) {
        _retryStars = stars;
        _retryComment = comment;
        _rated = false;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t.ratingAfterFinish)));
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(completed ? t.finishPartial : t.finishError)));
      if (completed && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).maybePop();
      }
      return;
    } finally {
      if (mounted) setState(() => _completing = false);
    }
    if (!mounted) return;
    final thanks = AppLocalizations.of(context)!.connectionCompletedThanks;
    if (followUp != null) {
      showOwnerResult(context, ownerActions, listing, InterestUpdate.close,
          followUp, thanks);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(thanks)));
    }
    if (ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final surface = AppColors.surfaceOf(context);
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    ref.watch(blockRevisionProvider);
    ref.listen(blockRevisionProvider, (_, next) {
      if (_otherBlocked) {
        _typing.stop();
        _messageFocus.unfocus();
      }
    });
    if (_accessLost || _otherBlocked) {
      // The old StreamBuilder is removed. Reopen with a fresh subscription.
      _messages = null;
      return Scaffold(
          appBar: AppBar(title: Text(l10n.chat)),
          body: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_outline_rounded, size: 40),
                    const SizedBox(height: 14),
                    Text(
                        _otherBlocked
                            ? l10n.blockedChatNote
                            : l10n.linkChatMissing,
                        textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    FilledButton(
                        onPressed: () => Navigator.maybePop(context),
                        child: Text(l10n.commonClose))
                  ]))));
    }
    final compact = MediaQuery.sizeOf(context).width < 340 ||
        (scale > 1.2 && MediaQuery.sizeOf(context).width < 520);
    final full =
        widget.request.capacity > 0 && _activeCount >= widget.request.capacity;
    return Scaffold(
      backgroundColor: kIsWeb ? feedSurface(context) : null,
      appBar: AppBar(
        centerTitle: kIsWeb ? false : null,
        titleSpacing: kIsWeb ? 0 : null,
        backgroundColor: kIsWeb ? surface : null,
        foregroundColor: kIsWeb ? feedForeground(context) : null,
        toolbarHeight: scale > 1.2
            ? (44 * scale).clamp(72, 144).toDouble()
            : kIsWeb
                ? 70
                : null,
        title: Column(
          crossAxisAlignment:
              kIsWeb ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Semantics(
              button: true,
              label: _partnerName.isEmpty
                  ? AppLocalizations.of(context)!.chat
                  : AppLocalizations.of(context)!.chatWithPartner(_partnerName),
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PublicProfileScreen(
                        uid: _otherUid, fallbackName: _partnerName),
                  ),
                ),
                child: Text(
                  _partnerName.isEmpty
                      ? AppLocalizations.of(context)!.chat
                      : kIsWeb
                          ? _partnerName
                          : AppLocalizations.of(context)!
                              .chatWithPartner(_partnerName),
                  style: const TextStyle(
                      fontSize: kIsWeb ? 18 : 15, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Semantics(
              button: true,
              label:
                  '${widget.request.displayTitle(context)} · ${_statusLine(context)}',
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        RequestDetailScreen(request: widget.request),
                  ),
                ),
                child: Text(
                  '${widget.request.displayTitle(context)} · ${_statusLine(context)}',
                  style: TextStyle(
                    fontSize: kIsWeb ? 13 : 11,
                    color: AppColors.primaryOf(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (_isOwner &&
              _status == ApplicationStatus.chatting &&
              !_otherBlocked)
            if (compact)
              IconButton.filled(
                  tooltip: full ? l10n.groupFull : l10n.selectPerson,
                  onPressed: full || _selecting ? null : _confirmSelect,
                  icon: const Icon(Icons.how_to_reg_rounded))
            else
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: FilledButton.icon(
                  onPressed: full || _selecting ? null : _confirmSelect,
                  icon: const Icon(Icons.how_to_reg_rounded, size: 17),
                  label: Text(full
                      ? AppLocalizations.of(context)!.groupFull
                      : AppLocalizations.of(context)!.selectPerson),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  ),
                ),
              ),
          if (_status == ApplicationStatus.active &&
              !widget.request.isCancelled)
            if (compact)
              IconButton.filled(
                  tooltip: l10n.completeAndRateTooltip,
                  onPressed: _completing ? null : _complete,
                  icon: const Icon(Icons.task_alt_rounded))
            else
              Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Tooltip(
                      message: l10n.completeAndRateTooltip,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10)),
                        onPressed: _completing ? null : _complete,
                        icon: const Icon(Icons.task_alt_rounded, size: 17),
                        label: Text(l10n.commonComplete),
                      ))),
          if (!_isArchive &&
              _eligible &&
              !_completing &&
              !_checkingRating &&
              _rated != true)
            IconButton(
                tooltip: _rated == null ? l10n.commonRetry : l10n.rateHelp,
                onPressed: _rated == null
                    ? _checkRating
                    : () => _complete(later: true),
                icon: Icon(_rated == null
                    ? Icons.refresh_rounded
                    : Icons.star_outline_rounded)),
          if (_isArchive)
            PopupMenuButton<String>(
              icon: const Icon(Icons.inventory_2_outlined),
              tooltip: l10n.chatArchiveTitle,
              onSelected: (action) {
                if (action == 'delete') {
                  _deleteArchive();
                } else {
                  _confirmArchiveAction(action);
                }
              },
              itemBuilder: (ctx) {
                final state = _app.chatReopenState;
                final requestedByMe = _app.chatReopenRequestedBy == _uid;
                final canAsk = canRequestChatReopen(
                  status: _status,
                  chatReopenState: state,
                  requestedAt: _app.chatReopenRequestedAt,
                );
                return [
                  if (state == ChatReopenState.requested && !requestedByMe) ...[
                    PopupMenuItem(
                      value: 'accept',
                      enabled: !_otherBlocked,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.mark_chat_read_outlined),
                        title: Text(l10n.chatReopenAccept),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'decline',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.mark_chat_unread_outlined),
                        title: Text(l10n.chatReopenDecline),
                      ),
                    ),
                  ] else if (canAsk && state != ChatReopenState.requested)
                    PopupMenuItem(
                      value: 'request',
                      enabled: !_otherBlocked,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.chat_bubble_outline_rounded),
                        title: Text(l10n.chatMessageAgain),
                      ),
                    ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.delete_outline_rounded),
                      title: Text(l10n.chatArchiveDelete),
                    ),
                  ),
                ];
              },
            ),
          SafetyMenu(
            listingId: widget.request.id,
            ownerId: _uid == widget.request.ownerId
                ? widget.application.applicantId
                : widget.request.ownerId,
            ownerName: _uid == widget.request.ownerId
                ? AppLocalizations.of(context)!.userFallback
                : widget.request.ownerName,
            reporterId: _uid,
            onBlocked: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(
                  maxWidth: kIsWeb ? 840 : double.infinity),
              child: Column(
                children: [
                  if (_isArchive)
                    ConstrainedBox(
                        constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * .36),
                        child: SingleChildScrollView(child: _archiveBanner())),
                  Expanded(
                    child: StreamBuilder<List<MessageModel>>(
                      stream: _messages ??= _watch(),
                      builder: (context, snap) {
                        final list = snap.data ?? const <MessageModel>[];

                        if (snap.hasError && list.isEmpty) {
                          return ErrorState(onRetry: _retry);
                        }
                        if (!snap.hasData) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        if (list.isEmpty) return _startPanel(l10n);
                        return ThreadHistory(
                          introduction: _app.intro.trim().isEmpty
                              ? null
                              : _introCard(l10n),
                          uid: _uid,
                          messages: list,
                          controller: _scrollController,
                          onSeen: _markSeen,
                          bubble: (context, m, separator, isLatest) {
                            final mine = m.senderId == _uid;
                            final block = m.kind == 'text'
                                ? MeetingMessage.read(
                                    m.text, meetingTitles, meetingReplies)
                                : null;
                            final meeting = block?.meeting;
                            Widget contents(String content, String part) {
                              final style = TextStyle(
                                  fontSize: 14,
                                  height: 1.35,
                                  color: mine ? Colors.white : text);
                              if (!mine &&
                                  DemoStore.instance.translateMessages) {
                                return TranslatableText(
                                    key: ValueKey('tr-${m.id}-$part'),
                                    original: content,
                                    messageId: m.id,
                                    style: style,
                                    mutedColor: muted);
                              }
                              return LinkifiedText(
                                  text: content,
                                  style: style,
                                  linkColor:
                                      mine ? Colors.white : AppColors.primary);
                            }

                            final reply = !mine &&
                                isLatest &&
                                _canWrite &&
                                m.senderId == _otherUid;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (separator != null)
                                  ChatSeparatorLabel(separator: separator),
                                Align(
                                  alignment: mine
                                      ? Alignment.centerRight
                                      : Alignment.centerLeft,
                                  child: Semantics(
                                    hint: AppLocalizations.of(context)!
                                        .messageActionsHint,
                                    child: GestureDetector(
                                      onLongPress: () => showMessageActions(
                                        context,
                                        message: m,
                                        listingId: widget.request.id,
                                        reporterId: _uid,
                                        scope: 'application',
                                        scopeId: widget.application.id,
                                      ),
                                      child: Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 10),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        constraints: BoxConstraints(
                                            maxWidth: chatWidth(context)),
                                        decoration:
                                            chatBubbleStyle(context, mine),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (m.isPhoto)
                                              ChatPhotoBubble(messageId: m.id)
                                            else if (m.isFile)
                                              ChatFileBubble(
                                                  message: m, mine: mine)
                                            else if (meeting != null &&
                                                block != null)
                                              MeetingBubble(
                                                  meeting: meeting,
                                                  isReply: block.isReply,
                                                  before: block.before
                                                          .trim()
                                                          .isEmpty
                                                      ? null
                                                      : contents(
                                                          block.before.trim(),
                                                          'before'),
                                                  after: block.after
                                                          .trim()
                                                          .isEmpty
                                                      ? null
                                                      : contents(
                                                          block.after.trim(),
                                                          'after'),
                                                  mine: mine,
                                                  agree: reply
                                                      ? () {
                                                          if (!meeting.start
                                                              .isAfter(DateTime
                                                                  .now())) {
                                                            ScaffoldMessenger
                                                                    .of(context)
                                                                .showSnackBar(SnackBar(
                                                                    content:
                                                                        Text(l10n
                                                                            .meetFuture)));
                                                            return;
                                                          }
                                                          _insert(
                                                              '${l10n.meetConfirm}\n${meeting.stamp}\n📍 ${meeting.place}');
                                                        }
                                                      : null,
                                                  alternative: reply
                                                      ? () => _suggest(meeting)
                                                      : null)
                                            else
                                              contents(m.text, 'body'),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (DemoStore.instance.presenceEnabled &&
                                    mine &&
                                    isLatest)
                                  SeenLine(
                                    seenBy: seenByCount(
                                        _presence, _uid, m.createdAt),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                  if (DemoStore.instance.presenceEnabled)
                    TypingIndicator(presence: _presence, selfUid: _uid),
                  if (_canWrite &&
                      MediaQuery.viewInsetsOf(context).bottom == 0 &&
                      MediaQuery.sizeOf(context).height >= 440)
                    _shortcuts(l10n),
                  if (!_canWrite && !_isArchive)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                          _otherBlocked
                              ? AppLocalizations.of(context)!.blockedChatNote
                              : _status == ApplicationStatus.waitlisted
                                  ? AppLocalizations.of(context)!
                                      .ownStatusWaitlisted
                                  : AppLocalizations.of(context)!
                                      .chatClosedNote,
                          style: TextStyle(fontSize: 12.5, color: muted)),
                    ),
                  ChatComposer(
                      focusNode: _messageFocus,
                      controller: _controller,
                      enabled: _canWrite,
                      send: _send,
                      photo: _sendPhoto,
                      file: _sendFile),
                ],
              ))),
    );
  }
}
