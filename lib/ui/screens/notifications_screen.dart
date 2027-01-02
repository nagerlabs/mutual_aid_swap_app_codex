import 'dart:async';
import '../../core/inbox.dart';
import '../../core/deleted_listings.dart';
import '../widgets/link_failure.dart';
import 'request_detail_screen.dart';
import '../../core/models/application_model.dart';
import '../../core/chat_format.dart';
import '../../core/demo_listing_copy.dart';
import '../widgets/section_page.dart';
import '../widgets/elver_feed.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/demo/demo_store.dart';
import '../../core/models/warning_model.dart';
import '../../core/status.dart';
import '../../core/providers.dart';
import '../../core/translation_service.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_state.dart';
import 'chat_screen.dart';
import 'community_detail_screen.dart';
import 'group_chat_screen.dart';
import 'my_requests_screen.dart';

// Reuse the shared feed. Never render a historical saved-search title
// from the inbox alone: its listing may now be private or inaccessible.
final _visibleAlertTitles =
    StreamProvider.autoDispose<Map<String, String>>((ref) {
  ref.watch(blockRevisionProvider);
  final repo = ref.watch(requestRepositoryProvider);
  return repo.watchRequests().map((rows) {
    final ids = repo.publicPreviewIds;
    return <String, String>{
      for (final listing in rows)
        if (!listing.isCommunityOnly &&
            ids.contains(listing.id) &&
            !DemoStore.instance.isBlocked(listing.ownerId))
          listing.id: listing.title
    };
  });
});

class NotificationsScreen extends ConsumerStatefulWidget {
  final ValueChanged<ApplicationModel>? onFocusConnection;
  final void Function(String bucket)? onOpenConnections;

  const NotificationsScreen({
    super.key,
    this.onFocusConnection,
    this.onOpenConnections,
  });

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  int _filter = 0;
  String? _opening;
  Future<void> _bulk({required bool clear}) async {
    final t = AppLocalizations.of(context)!;
    if (clear) {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(t.clearReadNotifications),
                  content: Text(t.inboxClearConfirm),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(t.commonCancel)),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(t.commonDelete))
                  ]));
      if (!mounted || confirmed != true) return;
    }
    try {
      final repo = ref.read(notificationRepositoryProvider);
      if (clear) {
        await repo.clearReadNotifications(_uid);
      } else {
        await repo.markAllRead(_uid);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t.actionFailedRetry)));
      }
    }
  }

  late Stream<List<AppNotification>> _notifications;
  Map<String, String> _alertTitles = const {};

  Stream<List<AppNotification>> _watch() =>
      ref.read(notificationRepositoryProvider).watchNotifications(_uid);

  void _retry() => setState(() => _notifications = _watch());

  @override
  void initState() {
    super.initState();
    _notifications = _watch();
  }

  final Map<String, String> _translatedTitles = {};

  /// Live actor names by uid: the actorName snapshot on a
  /// notification goes stale when that person renames, so the
  /// current profile name replaces it once resolved.
  final Map<String, String> _actorNames = {};
  final Set<String> _resolvingActors = {};

  void _ensureActorNames(List<AppNotification> list) {
    for (final n in list) {
      if (n.actorId.isEmpty ||
          _actorNames.containsKey(n.actorId) ||
          !_resolvingActors.add(n.actorId)) {
        continue;
      }
      ref.read(userRepositoryProvider).getDisplayName(n.actorId).then((name) {
        if (mounted && name.isNotEmpty) {
          setState(() => _actorNames[n.actorId] = name);
        }
      }).catchError((_) {});
    }
  }

  final Set<String> _translating = {};

  /// Listing titles inside notification bodies are other people's
  /// text, so they translate like listing cards do (reader's
  /// language, original kept in storage).
  void _ensureTitlesTranslated(List<AppNotification> list) {
    if (!DemoStore.instance.translateMessages) return;
    final locale = Localizations.localeOf(context).languageCode;
    for (final n in list) {
      // Seed titles already use the app's four localized listing copies.
      if (DemoStore.instance.demoMode && n.id.startsWith('demo-notif-')) {
        continue;
      }
      if (n.listingTitle.isEmpty || n.actorId == _uid) continue;
      if (_translatedTitles.containsKey(n.id) || !_translating.add(n.id)) {
        continue;
      }
      TranslationService.translateTo(_titleOf(n), locale).then((r) {
        if (r != null && mounted) {
          setState(() => _translatedTitles[n.id] = r.text);
        }
      });
    }
  }

  String _titleOf(AppNotification n) {
    if (DemoStore.instance.demoMode && n.id.startsWith('demo-notif-')) {
      final listing = DemoStore.instance.requests
          .where((r) => r.id == n.listingId)
          .firstOrNull;
      if (listing != null) return listing.displayTitle(context);
    }
    return _translatedTitles[n.id] ?? n.listingTitle;
  }

  String get _uid =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();

  String _time(DateTime d) {
    final l10n = AppLocalizations.of(context)!;
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return l10n.timeNow;
    if (diff.inMinutes < 60) return l10n.minutesAgo(diff.inMinutes);
    if (diff.inHours < 24) return l10n.hoursAgo(diff.inHours);
    return l10n.daysAgo(diff.inDays);
  }

  ({String title, String body, IconData icon}) _render(AppNotification n) {
    final l10n = AppLocalizations.of(context)!;
    final liveActor = _actorNames[n.actorId] ?? '';
    final actor = liveActor.isNotEmpty
        ? liveActor
        : (n.actorName.isNotEmpty ? n.actorName : l10n.userFallback);
    return switch (n.type) {
      NotificationType.applicationReceived => (
          title: l10n.notifApplicationReceivedTitle,
          body: l10n.notifApplicationReceivedBody(actor, _titleOf(n)),
          icon: Icons.favorite_rounded,
        ),
      NotificationType.applicationAccepted => (
          title: l10n.notifApplicationAcceptedTitle,
          body: l10n.notifApplicationAcceptedBody(_titleOf(n)),
          icon: Icons.handshake_rounded,
        ),
      NotificationType.applicationRejected => (
          title: l10n.notifApplicationRejectedTitle,
          body: l10n.notifApplicationRejectedBody(_titleOf(n)),
          icon: Icons.heart_broken_outlined,
        ),
      NotificationType.messageReceived => (
          title: l10n.notifMessageReceivedTitle,
          body: l10n.notifMessageReceivedBody(actor, _titleOf(n)),
          icon: Icons.chat_bubble_rounded,
        ),
      NotificationType.helpCompleted => (
          title: l10n.notifHelpCompletedTitle,
          body: n.stars > 0
              ? l10n.notifHelpCompletedBody(actor, _titleOf(n), n.stars)
              : l10n.notifHelpCompletedNoStarsBody(actor, _titleOf(n)),
          icon: Icons.celebration_rounded,
        ),
      NotificationType.listingExpired => (
          title: l10n.notifListingExpiredTitle,
          body: l10n.notifListingExpiredBody(_titleOf(n)),
          icon: Icons.schedule_rounded,
        ),
      NotificationType.groupMessage => (
          title: l10n.notifGroupMessageTitle,
          body: l10n.notifGroupMessageBody(actor, _titleOf(n)),
          icon: Icons.groups_rounded,
        ),
      NotificationType.eventCancelled => (
          title: l10n.notifEventCancelledTitle,
          body: l10n.notifEventCancelledBody(_titleOf(n)),
          icon: Icons.event_busy_rounded,
        ),
      NotificationType.participantRemoved => (
          title: l10n.notifParticipantRemovedTitle,
          body: l10n.notifParticipantRemovedBody(_titleOf(n)),
          icon: Icons.person_remove_rounded,
        ),
      NotificationType.eventCompleted => (
          title: l10n.notifEventCompletedTitle,
          body: l10n.notifEventCompletedBody(_titleOf(n)),
          icon: Icons.celebration_rounded,
        ),
      NotificationType.chatStarted => (
          title: l10n.notifChatStartedTitle,
          body: l10n.notifChatStartedBody(_titleOf(n)),
          icon: Icons.chat_bubble_rounded,
        ),
      NotificationType.notSelected => (
          title: l10n.notifNotSelectedTitle,
          body: l10n.notifNotSelectedBody(_titleOf(n)),
          icon: Icons.hourglass_top_rounded,
        ),
      NotificationType.listingClosed => (
          title: l10n.notifListingClosedTitle,
          body: l10n.notifListingClosedBody(_titleOf(n)),
          icon: Icons.lock_outline_rounded,
        ),
      NotificationType.applicantWithdrawn => (
          title: l10n.notifApplicantWithdrawnTitle,
          body: l10n.notifApplicantWithdrawnBody(_titleOf(n)),
          icon: Icons.undo_rounded,
        ),
      NotificationType.listingRepublished => (
          title: l10n.notifListingRepublishedTitle,
          body: l10n.notifListingRepublishedBody(_titleOf(n)),
          icon: Icons.autorenew_rounded,
        ),
      NotificationType.eventNoShow => (
          title: l10n.notifEventNoShowTitle,
          body: l10n.notifEventNoShowBody(_titleOf(n)),
          icon: Icons.event_busy_rounded,
        ),
      NotificationType.spotOpened => (
          title: l10n.notifSpotOpenedTitle,
          body: l10n.notifSpotOpenedBody(_titleOf(n)),
          icon: Icons.event_available_rounded,
        ),
      NotificationType.adminWarning => (
          title: l10n.notifAdminWarningTitle,
          body: l10n.notifAdminWarningBody(
                  warningReasonLabel(l10n, n.warningReason)) +
              (n.warningNote.isEmpty ? '' : '\n\u201c${n.warningNote}\u201d'),
          icon: Icons.warning_amber_rounded,
        ),
      NotificationType.savedSearchMatch => (
          title: l10n.notifSavedSearchTitle,
          body: _alertTitles.containsKey(n.listingId)
              ? l10n.notifSavedSearchBody(_alertTitles[n.listingId]!)
              : l10n.savedMatchAccess,
          icon: Icons.bookmark_rounded,
        ),
      NotificationType.communityJoinRequest => (
          title: l10n.notifCommunityJoinRequestTitle,
          body: l10n.notifCommunityJoinRequestBody(actor, _titleOf(n)),
          icon: Icons.group_add_rounded,
        ),
      NotificationType.communityJoinApproved => (
          title: l10n.notifCommunityJoinApprovedTitle,
          body: l10n.notifCommunityJoinApprovedBody(_titleOf(n)),
          icon: Icons.groups_rounded,
        ),
      NotificationType.communityJoinRejected => (
          title: l10n.notifCommunityJoinRejectedTitle,
          body: l10n.notifCommunityJoinRejectedBody(_titleOf(n)),
          icon: Icons.group_off_rounded,
        ),
      NotificationType.communityListingRemoved => (
          title: l10n.notifCommunityListingRemovedTitle,
          body: l10n.notifCommunityListingRemovedBody(_titleOf(n)),
          icon: Icons.group_off_rounded,
        ),
      NotificationType.communityOwnershipTransferred => (
          title: l10n.notifCommunityOwnershipTransferredTitle,
          body: l10n.notifCommunityOwnershipTransferredBody(_titleOf(n)),
          icon: Icons.groups_rounded,
        ),
      NotificationType.communityOwnerChanged => (
          title: l10n.notifCommunityOwnerChangedTitle,
          body: l10n.notifCommunityOwnerChangedBody(_titleOf(n)),
          icon: Icons.groups_rounded,
        ),
      NotificationType.chatReopenRequest => (
          title: l10n.notifChatReopenRequestTitle,
          body: l10n.notifChatReopenRequestBody(actor, _titleOf(n)),
          icon: Icons.mark_chat_unread_outlined,
        ),
      NotificationType.chatReopenAccepted => (
          title: l10n.notifChatReopenAcceptedTitle,
          body: l10n.notifChatReopenAcceptedBody(actor, _titleOf(n)),
          icon: Icons.mark_chat_read_outlined,
        ),
      NotificationType.chatReopenDeclined => (
          title: l10n.notifChatReopenDeclinedTitle,
          body: l10n.notifChatReopenDeclinedBody(actor, _titleOf(n)),
          icon: Icons.chat_bubble_outline_rounded,
        ),
      _ => (
          // Legacy free-text rows can carry empty title/body;
          // never render a blank card.
          title: n.title.isNotEmpty ? n.title : l10n.notifications,
          body: n.body.isNotEmpty ? n.body : _titleOf(n),
          icon: Icons.notifications_rounded,
        ),
    };
  }

  String? _action(AppLocalizations t, AppNotification n) =>
      switch (inboxTarget(n)) {
        InboxTarget.community => t.inboxCommunity,
        InboxTarget.manage =>
          inboxApplications.contains(n.type) ? t.inboxReview : t.myRequests,
        InboxTarget.chat ||
        InboxTarget.group ||
        InboxTarget.archive =>
          t.inboxChatOpen,
        InboxTarget.waiting => t.connFilterWaiting,
        InboxTarget.finished => t.connFilterFinished,
        InboxTarget.listing => t.viewListing,
        InboxTarget.none => null,
      };

  Future<ApplicationModel?> _application(
      AppNotification n, String uid, String ownerId) async {
    final repo = ref.read(applicationRepositoryProvider);
    if (n.applicationId.isEmpty && DemoStore.instance.demoMode) {
      // Seed applications predate the deterministic Firestore id convention.
      final apps = await repo.watchApplications(uid).first;
      return apps
          .where((a) =>
              a.requestId == n.listingId &&
              (a.applicantId == uid ||
                  (a.ownerId == uid && a.applicantId == n.actorId)))
          .firstOrNull;
    }
    final id = notificationApplicationId(n, ownerId, uid);
    return id == null ? null : await repo.getApplication(id, uid);
  }

  Future<void> _open(AppNotification n, {bool retry = false}) async {
    if (_opening != null) return;
    final uid = _uid;
    if (!n.read && !retry) {
      unawaited(ref
          .read(notificationRepositoryProvider)
          .markRead(uid, n.id)
          .catchError((Object _) {}));
    }
    final target = inboxTarget(n);
    final t = AppLocalizations.of(context)!;
    bool current() => ModalRoute.of(context)?.isCurrent == true && uid == _uid;
    void connections() {
      if (widget.onOpenConnections == null) return;
      final open = widget.onOpenConnections!;
      Navigator.of(context).pop();
      open(switch (target) {
        InboxTarget.archive || InboxTarget.finished => 'finished',
        InboxTarget.waiting => 'waiting',
        _ => ApplicationStatus.active,
      });
    }

    if (target == InboxTarget.none) return;
    if (DemoStore.instance.isBlocked(n.actorId) &&
        target != InboxTarget.community &&
        target != InboxTarget.group) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(target == InboxTarget.listing
              ? t.listingLinkBlocked
              : t.blockedChatNote)));
      return;
    }
    if (target == InboxTarget.community) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => CommunityDetailScreen(communityId: n.listingId)));
      return;
    }
    if (target == InboxTarget.manage) {
      final incoming = n.type == NotificationType.applicationReceived ||
          n.type == NotificationType.applicantWithdrawn;
      final focus = incoming && n.listingId.isNotEmpty
          ? (n.applicationId.isEmpty && DemoStore.instance.demoMode
              ? DemoStore.instance.applications
                  .where((a) =>
                      a.ownerId == uid &&
                      a.requestId == n.listingId &&
                      a.applicantId == n.actorId)
                  .firstOrNull
                  ?.id
              : notificationApplicationId(n, uid, uid))
          : null;
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MyRequestsScreen(
              focusApplicationId: focus,
              focusListingId: n.listingId.isEmpty ? null : n.listingId)));
      return;
    }
    final statusOnly =
        target == InboxTarget.waiting || target == InboxTarget.finished;
    if (statusOnly &&
        (widget.onFocusConnection == null || n.listingId.isEmpty)) {
      connections();
      return;
    }
    setState(() => _opening = n.id);
    const limit = Duration(seconds: 8);
    final blocked = DemoStore.instance.isBlocked;
    String reason = t.linkChatMissing;
    try {
      if (statusOnly) {
        // Status notifications are addressed to the applicant, including
        // older records with no application id.
        final app = await _application(n, uid, n.actorId).timeout(limit);
        if (!mounted || !current()) return;
        if (app != null &&
            app.requestId == n.listingId &&
            visibleApplication(app, uid, blocked)) {
          final focus = widget.onFocusConnection!;
          Navigator.of(context).pop();
          focus(app);
          return;
        }
        reason = t.linkApplicationMissing;
      } else {
        final listing = await ref
            .read(requestRepositoryProvider)
            .resolveLink(n.listingId)
            .timeout(limit);
        if (!mounted || !current()) return;
        if (listing == null ||
            listing.id != n.listingId ||
            DeletedListings.contains(n.listingId)) {
          reason = t.linkListingMissing;
        } else if (blocked(listing.ownerId)) {
          reason = t.listingLinkBlocked;
        } else if (target == InboxTarget.listing) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => RequestDetailScreen(request: listing)));
          return;
        } else {
          final group = n.type == NotificationType.groupMessage ||
              n.type == NotificationType.eventCompleted;
          final app = group
              ? null
              : await _application(n, uid, listing.ownerId).timeout(limit);
          if (!mounted || !current()) return;
          final destination = threadTarget(n, listing, app, uid, blocked);
          if (destination == InboxTarget.group) {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => GroupChatScreen(request: listing)));
            return;
          }
          if (destination == InboxTarget.chat && app != null) {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    ChatScreen(request: listing, application: app)));
            return;
          }
        }
      }
    } on TimeoutException {
      reason = t.linkCheckFailed;
    } catch (_) {
      reason = statusOnly ? t.linkApplicationMissing : t.linkCheckFailed;
    } finally {
      if (mounted) setState(() => _opening = null);
    }
    if (!mounted || !current()) return;
    final action = await showLinkFailure(context, reason,
        connections:
            target != InboxTarget.listing && widget.onOpenConnections != null);
    if (!mounted || !current()) return;
    if (action == LinkAction.retry) await _open(n, retry: true);
    if (action == LinkAction.connections) connections();
  }

  @override
  Widget build(BuildContext context) {
    _alertTitles = ref.watch(_visibleAlertTitles).asData?.value ?? const {};
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    return Scaffold(
      backgroundColor: feedSurface(context),
      appBar: sectionBar(
        context,
        AppLocalizations.of(context)!.notifications,
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context)!.markAllRead,
            icon: const Icon(Icons.done_all_rounded),
            onPressed: () => _bulk(clear: false),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context)!.clearReadNotifications,
            icon: const Icon(Icons.cleaning_services_rounded),
            onPressed: () => _bulk(clear: true),
          ),
        ],
      ),
      body: StreamBuilder<List<AppNotification>>(
        stream: _notifications,
        builder: (context, snap) {
          final list = snap.data ?? const <AppNotification>[];
          if (snap.hasData) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _ensureTitlesTranslated(list);
                _ensureActorNames(list);
              }
            });
          }
          if (snap.hasError && list.isEmpty) {
            return ErrorState(onRetry: _retry);
          }
          if (snap.connectionState == ConnectionState.waiting &&
              !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (list.isEmpty) {
            return Center(
              child: EmptyState(
                icon: Icons.notifications_none_rounded,
                title: AppLocalizations.of(context)!.noNotifications,
                hint: AppLocalizations.of(context)!.noNotificationsHint,
              ),
            );
          }
          final l10n = AppLocalizations.of(context)!;
          final unread = list.where((n) => !n.read).toList();
          final visible = (switch (_filter) {
            1 => unread,
            2 => list.where((n) => inboxChats.contains(n.type)).toList(),
            3 => list.where((n) => inboxApplications.contains(n.type)).toList(),
            _ => [...list]
          })
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          final now = DateTime.now();
          ChatDayBucket day(AppNotification n) =>
              chatDayBucket(n.createdAt.toLocal(), now);
          return ListView.builder(
            padding: sectionInsets(context),
            itemCount: visible.isEmpty ? 2 : visible.length + 1,
            itemBuilder: (ctx, i) {
              if (i == 0) {
                return Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: SectionFilters([
                      l10n.categoryAll,
                      l10n.unreadCount(unread.length),
                      l10n.inboxChats,
                      l10n.inboxApplications
                    ], _filter, (index) => setState(() => _filter = index)));
              }
              if (visible.isEmpty) {
                return Column(children: [
                  SectionIntro(_filter == 1 ? l10n.inboxDone : l10n.inboxEmpty,
                      l10n.noNotificationsHint, 'social'),
                  TextButton(
                      onPressed: () => setState(() => _filter = 0),
                      child: Text(l10n.categoryAll)),
                ]);
              }
              final n = visible[i - 1];
              final rendered = _render(n);
              final action = _action(l10n, n);
              return Column(
                  key: ValueKey(n.id),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (i == 1 || day(visible[i - 2]) != day(n))
                      Padding(
                          padding: const EdgeInsets.only(
                              top: 4, bottom: 10, left: 3),
                          child: Text(
                              switch (day(n)) {
                                ChatDayBucket.today => l10n.chatToday,
                                ChatDayBucket.yesterday => l10n.chatYesterday,
                                _ => l10n.inboxEarlier
                              },
                              style: TextStyle(
                                  color: feedForeground(context),
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800))),
                    Dismissible(
                      key: ValueKey('notif-${n.id}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFC62828),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                        ),
                        child: const Icon(Icons.delete_rounded,
                            color: Colors.white),
                      ),
                      onDismissed: (_) => ref
                          .read(notificationRepositoryProvider)
                          .deleteNotification(_uid, n.id),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: n.read
                              ? surface
                              : Color.alphaBlend(
                                  feedOrange.withAlpha(25), surface),
                          borderRadius: BorderRadius.circular(AppRadius.lg),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadius.lg),
                            onTap: () => _open(n),
                            onLongPress: () async {
                              final l10n = AppLocalizations.of(context)!;
                              final choice = await showModalBottomSheet<String>(
                                context: context,
                                builder: (ctx) => SafeArea(
                                  child: ListTile(
                                    leading: const Icon(Icons.delete_rounded,
                                        color: Color(0xFFC62828)),
                                    title: Text(l10n.deleteNotification),
                                    onTap: () => Navigator.pop(ctx, 'delete'),
                                  ),
                                ),
                              );
                              if (choice == 'delete') {
                                await ref
                                    .read(notificationRepositoryProvider)
                                    .deleteNotification(_uid, n.id);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color:
                                          AppColors.primary.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      rendered.icon,
                                      color: AppColors.primaryOf(context),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                rendered.title,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: text,
                                                ),
                                              ),
                                            ),
                                            if (!n.read)
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: const BoxDecoration(
                                                  color: feedOrange,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          rendered.body,
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: muted,
                                              height: 1.3),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _time(n.createdAt),
                                          style: TextStyle(
                                              fontSize: 11, color: muted),
                                        ),
                                        if (_opening == n.id)
                                          const Padding(
                                              padding: EdgeInsets.only(top: 10),
                                              child: LinearProgressIndicator())
                                        else if (action != null)
                                          Padding(
                                              padding:
                                                  const EdgeInsets.only(top: 6),
                                              child: Row(children: [
                                                Flexible(
                                                    child: Text(action,
                                                        style: TextStyle(
                                                            color: text,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            fontSize: 13))),
                                                const SizedBox(width: 4),
                                                Icon(
                                                    Icons.arrow_forward_rounded,
                                                    size: 16,
                                                    color: text),
                                              ])),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  ]);
            },
          );
        },
      ),
    );
  }
}
