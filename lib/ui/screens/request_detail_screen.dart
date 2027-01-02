import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/event_time.dart';
import '../widgets/event_details.dart';
import '../../core/demo_listing_copy.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/demo/demo_store.dart';
import '../../core/status.dart';
import '../../core/application_flow.dart';
import '../../core/listing_discovery.dart';
import '../../core/models/application_model.dart';
import '../../core/models/user_model.dart';
import '../widgets/neighbour_history.dart';
import '../../core/models/request_model.dart';
import '../../core/models/community_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/category_style.dart';
import '../widgets/category_art.dart';
import '../widgets/elver_feed.dart';
import '../widgets/decorative_pattern.dart';
import '../widgets/listing_photo.dart';
import '../widgets/safety_menu.dart';
import '../widgets/translatable_text.dart';
import '../widgets/map_view.dart';
import '../widgets/request_card.dart';
import '../widgets/interest_flow.dart';
import '../widgets/application_intro.dart';
import '../widgets/live_name.dart';
import 'chat_screen.dart';
import 'group_chat_screen.dart';
import 'my_requests_screen.dart';
import 'public_profile_screen.dart';
import '../../core/providers.dart';
import '../../core/inbox.dart';

class RequestDetailScreen extends ConsumerWidget {
  final RequestModel request;

  const RequestDetailScreen({super.key, required this.request});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid =
        DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
    ref.watch(blockRevisionProvider);
    if (request.ownerId != uid &&
        DemoStore.instance.isBlocked(request.ownerId)) {
      return Scaffold(
          appBar: AppBar(),
          body: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Text(AppLocalizations.of(context)!.listingLinkBlocked,
                      textAlign: TextAlign.center))));
    }
    return _VisibleDetail(request: request, key: ValueKey(request.id));
  }
}

class _VisibleDetail extends ConsumerStatefulWidget {
  final RequestModel request;
  const _VisibleDetail({super.key, required this.request});
  @override
  ConsumerState<_VisibleDetail> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<_VisibleDetail> {
  RequestModel get request => widget.request;
  // Streams created once, not per build.
  late final Stream<Set<String>> _favorites;
  // Membership gate for community-only listings (see build).
  late final Stream<CommunityModel?> _community;

  String get _myUid =>
      DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();

  @override
  void initState() {
    super.initState();
    _favorites = ref.read(personalRepositoryProvider).watchFavorites(_myUid);
    // Only the membership gate below needs the community stream.
    // Public listings carry communityId '' and the live Firestore
    // repository throws synchronously on doc('') — watching
    // unconditionally crashed every public listing detail in
    // live mode (2026-12-27 broken-heart screen); the tolerant
    // demo repository hid it from widget tests.
    _community = (request.isCommunityOnly &&
            request.ownerId != _myUid &&
            request.communityId.isNotEmpty)
        ? ref
            .read(communityRepositoryProvider)
            .watchCommunity(request.communityId, confirmedOnly: true)
        : Stream<CommunityModel?>.value(null);
  }

  @override
  Widget build(BuildContext context) {
    // Community-only detail gate: the listing object can arrive
    // stale (opened before leaving/being removed, or handed in
    // from another surface), so re-verify membership live
    // instead of trusting the object. Owner always passes;
    // non-members get a locked placeholder, never the content.
    if (request.isCommunityOnly && request.ownerId != _myUid) {
      return StreamBuilder<CommunityModel?>(
        stream: _community,
        builder: (context, snap) {
          final community = snap.data;
          if (community == null &&
              snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(
                body: Center(child: CircularProgressIndicator()));
          }
          if (community != null && community.isMember(_myUid)) {
            return _buildDetail(context);
          }
          final l10n = AppLocalizations.of(context)!;
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 40, color: AppColors.mutedOf(context)),
                    const SizedBox(height: 12),
                    Text(l10n.communityListingsMembersOnly,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 14, color: AppColors.mutedOf(context))),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }
    return _buildDetail(context);
  }

  Widget _buildDetail(BuildContext context) {
    final style = categoryStyle(request.offerCategory);
    final remaining = request.expiresAt.difference(DateTime.now());
    final l10n = AppLocalizations.of(context)!;
    final daysLabel = switch (request.status) {
      'cancelled' => l10n.cancelledLabel,
      'completed' => l10n.completed,
      'expired' => l10n.expired,
      'open' => remaining.isNegative
          ? l10n.expired
          : l10n.daysLeft((remaining.inSeconds / Duration.secondsPerDay)
              .ceil()
              .clamp(1, 100000)),
      _ => l10n.statusClosed,
    };
    final text = AppColors.textOf(context);
    final myUid =
        DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
    final demo = request.sampleCopy(context);
    final event = kIsWeb && request.isGroup;
    final description = demo?.body ?? request.description;
    final translateContent = demo == null &&
        request.ownerId != myUid &&
        DemoStore.instance.translateMessages;
    final webPhoto = kIsWeb && (request.hasPhoto || isGrocerySample(request));
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    final pinned = kIsWeb &&
        MediaQuery.sizeOf(context).height >= 540 &&
        MediaQuery.textScalerOf(context).scale(16) <= 21;
    final action = _DetailCta(request: request, myUid: myUid);

    return Scaffold(
      bottomNavigationBar: !pinned
          ? null
          : Material(
              color: surface,
              elevation: 8,
              child: SafeArea(
                  top: false,
                  child: Center(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            maxWidth: 800,
                            maxHeight: MediaQuery.sizeOf(context).height * .38),
                        child: SingleChildScrollView(
                            primary: false,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 10),
                            child: action),
                      )))),
      backgroundColor: kIsWeb
          ? feedSurface(context)
          : AppColors.isDark(context)
              ? AppColors.darkBackground
              : AppColors.background,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: kIsWeb ? kToolbarHeight : 218,
            pinned: true,
            title: kIsWeb
                ? Text(
                    event
                        ? l10n.groupActivity
                        : request.isOffer
                            ? l10n.badgeOffer
                            : l10n.feedRequest,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis)
                : null,
            backgroundColor: AppColors.primaryDark,
            foregroundColor: Colors.white,
            actions: [
              if (request.ownerId != myUid)
                StreamBuilder<Set<String>>(
                  stream: _favorites,
                  builder: (context, snap) {
                    final fav =
                        (snap.data ?? const <String>{}).contains(request.id);
                    return IconButton(
                      tooltip: fav ? l10n.favoriteRemove : l10n.favoriteAdd,
                      icon: Icon(fav
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded),
                      color: fav ? const Color(0xFFD32F2F) : Colors.white,
                      style:
                          IconButton.styleFrom(backgroundColor: Colors.black26),
                      onPressed: () => ref
                          .read(personalRepositoryProvider)
                          .setFavorite(myUid, request.id, !fav),
                    );
                  },
                ),
              IconButton(
                tooltip: l10n.shareListing,
                icon: const Icon(Icons.share_rounded),
                color: Colors.white,
                style: IconButton.styleFrom(backgroundColor: Colors.black26),
                onPressed: () => _shareListing(context),
              ),
              SafetyMenu(
                listingId: request.id,
                ownerId: request.ownerId,
                ownerName: request.ownerName,
                reporterId: DemoStore.instance.demoMode
                    ? DemoStore.demoUid
                    : (FirebaseAuth.instance.currentUser?.uid ?? ''),
                hasPhoto: request.hasPhoto,
                onBlocked: () => Navigator.of(context).pop(),
              ),
            ],
            flexibleSpace: kIsWeb
                ? null
                : FlexibleSpaceBar(
                    background: Container(
                      decoration: BoxDecoration(
                        // Brand banner: deep pine standard, category is
                        // only a subtle icon accent — never a light
                        // category gradient washing the whole header.
                        gradient: AppColors.heroGradient,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Brand banner only: the listing photo lives in
                          // the content as a proper image card — as a
                          // narrow header it crops meaninglessly.
                          const Positioned.fill(
                            child: DecorativePattern(opacity: 0.14),
                          ),
                          Hero(
                            tag: 'req-icon-${request.id}',
                            child: ListingPhoto(
                              request: request,
                              width: 132,
                              height: 132,
                              borderRadius: 28,
                              fallback:
                                  CategoryArt(request.offerCategory, size: 132),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                  vertical: 22,
                  horizontal: ((MediaQuery.sizeOf(context).width - 760) / 2)
                      .clamp(20.0, double.infinity)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (webPhoto) ...[
                    if (request.hasPhoto)
                      ListingPhotoGallery(request: request)
                    else
                      Hero(
                          tag: 'req-icon-${request.id}',
                          child: ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: AspectRatio(
                                  aspectRatio: 2.15,
                                  child: Image.asset(
                                      'assets/illustrations/groceries.jpg',
                                      fit: BoxFit.cover)))),
                    const SizedBox(height: 18),
                  ],
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: style.color.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            localizedCategory(context, request.offerCategory),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.isDark(context)
                                    ? Color.lerp(
                                        style.color, Colors.white, 0.45)
                                    : style.color),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Icon(Icons.schedule_rounded, size: 16, color: muted),
                      const SizedBox(width: 4),
                      Text(daysLabel,
                          style: TextStyle(fontSize: 12, color: muted)),
                    ],
                  ),
                  if (!kIsWeb) ...[
                    const SizedBox(height: 18),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: request.isOffer
                              ? const Color(0xFFFF8F00).withOpacity(0.14)
                              : AppColors.primary.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              request.isOffer
                                  ? Icons.volunteer_activism_rounded
                                  : Icons.front_hand_rounded,
                              size: 15,
                              color: request.isOffer
                                  ? const Color(0xFFBF360C)
                                  : AppColors.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              request.isOffer
                                  ? l10n.badgeOffer
                                  : l10n.badgeRequest,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: request.isOffer
                                    ? const Color(0xFFBF360C)
                                    : AppColors.primaryOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Builder(builder: (ctx) {
                    final title = translateContent
                        ? TranslatableText(
                            original: request.title,
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: text,
                                height: 1.25),
                            mutedColor: muted,
                          )
                        : Text(
                            demo?.title ?? request.title,
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: text,
                                height: 1.25),
                          );
                    if (!kIsWeb || event || webPhoto) return title;
                    return Row(children: [
                      Expanded(child: title),
                      const SizedBox(width: 12),
                      Hero(
                          tag: 'req-icon-${request.id}',
                          child: CategoryArt(request.offerCategory,
                              size: MediaQuery.sizeOf(ctx).width < 400
                                  ? 72
                                  : 98)),
                    ]);
                  }),
                  const SizedBox(height: 12),
                  if (event)
                    EventDetails(
                        request: request, title: demo?.title ?? request.title),
                  if (translateContent)
                    TranslatableText(
                      original: event ? eventBody(description) : description,
                      style:
                          TextStyle(fontSize: 15, height: 1.55, color: muted),
                      mutedColor: muted,
                    )
                  else
                    Text(
                      event ? eventBody(description) : description,
                      style:
                          TextStyle(fontSize: 15, height: 1.55, color: muted),
                    ),
                  if (!kIsWeb && request.hasPhoto) ...[
                    const SizedBox(height: 20),
                    ListingPhotoGallery(request: request),
                  ],
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(18)),
                    child: Column(
                      children: [
                        InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PublicProfileScreen(
                                uid: request.ownerId,
                                fallbackName: request.ownerName,
                              ),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: LiveName(
                                    uid: request.ownerId,
                                    fallback: request.ownerName,
                                    builder: (ownerName) => _infoRow(
                                        Icons.person_rounded,
                                        request.isOffer
                                            ? l10n.offeredBy
                                            : l10n.requestedBy,
                                        (request.ownerVerified &&
                                                !DemoStore.instance.demoMode)
                                            ? '$ownerName · ${l10n.verifiedBadge}'
                                            : ownerName,
                                        text,
                                        muted),
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded,
                                    size: 18, color: muted),
                              ],
                            ),
                          ),
                        ),
                        NeighbourHistory(request.ownerId),
                        _OwnerExtras(
                          ownerId: request.ownerId,
                          text: text,
                          muted: muted,
                          rowBuilder: _infoRow,
                        ),
                        Divider(height: 26, color: AppColors.borderOf(context)),
                        _infoRow(
                            Icons.category_rounded,
                            l10n.category,
                            request.subcategory.isEmpty
                                ? localizedCategory(
                                    context, request.offerCategory)
                                : '${localizedCategory(context, request.offerCategory)} · ${localizedSkill(context, request.subcategory)}',
                            text,
                            muted),
                        if (request.isGroup) ...[
                          Divider(
                              height: 26, color: AppColors.borderOf(context)),
                          _infoRow(
                            Icons.groups_rounded,
                            l10n.groupActivity,
                            request.isUnlimited
                                ? l10n.unlimitedBadge
                                : l10n.spotsUpTo(request.capacity),
                            text,
                            muted,
                          ),
                        ] else if (request.capacity > 1) ...[
                          Divider(
                              height: 26, color: AppColors.borderOf(context)),
                          _infoRow(
                            Icons.people_outline_rounded,
                            l10n.participantsOf(
                                request.acceptedCount, request.capacity),
                            l10n.spotsUpTo(request.capacity),
                            text,
                            muted,
                          ),
                        ],
                        if (request.isUnlimited && !request.isGroup) ...[
                          Divider(
                              height: 26, color: AppColors.borderOf(context)),
                          _infoRow(
                            Icons.all_inclusive_rounded,
                            l10n.capacityUnlimited,
                            l10n.unlimitedBadge,
                            text,
                            muted,
                          ),
                        ],
                        if (request.locationLabel.isNotEmpty) ...[
                          Divider(
                              height: 26, color: AppColors.borderOf(context)),
                          InkWell(
                            onTap: () => _showApproximateMap(context),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _infoRow(
                                      Icons.location_on_outlined,
                                      l10n.location,
                                      request.countryCode.isEmpty
                                          ? request.locationLabel
                                          : '${request.locationLabel}, ${request.countryCode}',
                                      text,
                                      muted,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(Icons.map_outlined,
                                      size: 18, color: muted),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (request.rewardNote.isNotEmpty) ...[
                          Divider(
                              height: 26, color: AppColors.borderOf(context)),
                          if (translateContent)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.card_giftcard_rounded,
                                      size: 20, color: AppColors.primary),
                                ),
                                const SizedBox(width: 12),
                                Text(l10n.inReturn,
                                    style:
                                        TextStyle(fontSize: 13, color: muted)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TranslatableText(
                                    original: request.rewardNote,
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: text),
                                    mutedColor: muted,
                                  ),
                                ),
                              ],
                            )
                          else
                            _infoRow(
                                Icons.card_giftcard_rounded,
                                l10n.inReturn,
                                demo?.reward ?? request.rewardNote,
                                text,
                                muted),
                        ],
                        Divider(height: 26, color: AppColors.borderOf(context)),
                        _infoRow(
                          Icons.event_rounded,
                          l10n.deadline,
                          DateFormat.yMMMd(
                                  Localizations.localeOf(context).languageCode)
                              .format(request.expiresAt),
                          text,
                          muted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (!pinned) action,
                  _SimilarListings(current: request),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// No share_plus dependency: copy title + location + public web
  /// link to the clipboard so it can be pasted anywhere.
  Future<void> _shareListing(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    await Clipboard.setData(ClipboardData(text: listingShareText(request)));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.listingLinkCopied)),
    );
  }

  void _showApproximateMap(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${request.locationLabel} · ${l10n.mapApproximateArea}',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(l10n.locationPrivacyNote,
                  style:
                      TextStyle(fontSize: 12, color: AppColors.mutedOf(ctx))),
              const SizedBox(height: 12),
              SizedBox(
                height: 380,
                child: ListingMap(
                  requests: [request],
                  onTapRequest: (_) {},
                  centerLat: request.latitude ?? 0,
                  centerLng: request.longitude ?? 0,
                  centerLabel: request.locationLabel,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(
      IconData icon, String label, String value, Color text, Color muted) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 13, color: muted)),
        ),
        const SizedBox(width: 12),
        // Flexible, not a fixed 200px box: label + value + icon
        // overflowed narrow screens (27-64px in widget tests),
        // which in debug paints the row as an error.
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: text),
          ),
        ),
      ],
    );
  }
}

/// Member-since / completed-helps rows for the listing owner, from
/// the same public profile data the public profile screen reads.
/// Renders nothing while loading or when no profile is available;
/// in demo mode seed owners have no profile document (the demo
/// repository would return the demo user's own profile), so only
/// the demo user's own listings show these rows there.
class _OwnerExtras extends ConsumerStatefulWidget {
  final String ownerId;
  final Color text;
  final Color muted;
  final Widget Function(
          IconData icon, String label, String value, Color text, Color muted)
      rowBuilder;

  const _OwnerExtras({
    required this.ownerId,
    required this.text,
    required this.muted,
    required this.rowBuilder,
  });

  @override
  ConsumerState<_OwnerExtras> createState() => _OwnerExtrasState();
}

class _OwnerExtrasState extends ConsumerState<_OwnerExtras> {
  Future<UserModel?>? _future;

  @override
  void initState() {
    super.initState();
    final demo = DemoStore.instance.demoMode;
    if (!demo || widget.ownerId == DemoStore.demoUid) {
      _future = ref
          .read(userRepositoryProvider)
          .getUser(widget.ownerId)
          .catchError((_) => null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final future = _future;
    if (future == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return FutureBuilder<UserModel?>(
      future: future,
      builder: (context, snap) {
        final user = snap.data;
        if (user == null || user.uid != widget.ownerId) {
          return const SizedBox.shrink();
        }
        return Column(
          children: [
            Divider(height: 26, color: AppColors.borderOf(context)),
            widget.rowBuilder(
              Icons.calendar_month_rounded,
              l10n.memberSince(
                  DateFormat.yMMMM(Localizations.localeOf(context).languageCode)
                      .format(user.createdAt)),
              '',
              widget.text,
              widget.muted,
            ),
            if (user.helpGiven > 0) ...[
              Divider(height: 26, color: AppColors.borderOf(context)),
              widget.rowBuilder(
                Icons.volunteer_activism_rounded,
                l10n.completedHelpsLabel,
                '${user.helpGiven}',
                widget.text,
                widget.muted,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// "Similar listings": same category, newest relevant first, at
/// most four. Tapping one opens its detail; an interest expressed
/// there pops back through this screen to the original caller.
class _SimilarListings extends ConsumerStatefulWidget {
  final RequestModel current;

  const _SimilarListings({required this.current});

  @override
  ConsumerState<_SimilarListings> createState() => _SimilarListingsState();
}

class _SimilarListingsState extends ConsumerState<_SimilarListings> {
  late final Stream<List<RequestModel>> _stream;
  late final Stream<List<ApplicationModel>> _apps;

  @override
  void initState() {
    super.initState();
    _stream = ref.read(requestRepositoryProvider).watchRequests();
    final uid =
        DemoStore.instance.demoMode ? DemoStore.demoUid : currentFirebaseUid();
    _apps = ref.read(applicationRepositoryProvider).watchApplications(uid);
  }

  Future<void> _openSimilar(RequestModel similar) async {
    final interested = await Navigator.of(context).push<RequestModel>(
      MaterialPageRoute(builder: (_) => RequestDetailScreen(request: similar)),
    );
    if (interested != null && mounted) {
      Navigator.of(context).pop(interested);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return StreamBuilder<List<RequestModel>>(
      stream: _stream,
      builder: (context, snap) {
        final similar = similarListings(
          widget.current,
          snap.data ?? const [],
          isBlockedOwner: DemoStore.instance.isBlocked,
        );
        if (similar.isEmpty) return const SizedBox.shrink();
        return StreamBuilder<List<ApplicationModel>>(
          stream: _apps,
          builder: (context, appSnap) {
            final myUid = DemoStore.instance.demoMode
                ? DemoStore.demoUid
                : currentFirebaseUid();
            final statusByListing = {
              for (final a in appSnap.data ?? const <ApplicationModel>[])
                if (a.applicantId == myUid) a.requestId: a.status,
            };
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 30),
                Text(
                  l10n.similarListings,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textOf(context),
                  ),
                ),
                const SizedBox(height: 12),
                for (final r in similar)
                  RequestCard(
                    request: r,
                    isOwn: r.ownerId == myUid,
                    myStatus: statusByListing[r.id],
                    showInterestButton: false,
                    onInterest: () {},
                    onTap: () => _openSimilar(r),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Detail call-to-action with the viewer's own application state:
/// pending/chatting/active/waitlisted/completed/ended are shown
/// explicitly (with withdraw and open-chat actions) instead of
/// repeating the generic interest button, which previously just
/// answered "saved" on a repeat tap.
class _DetailCta extends ConsumerStatefulWidget {
  final RequestModel request;
  final String myUid;
  const _DetailCta({required this.request, required this.myUid});

  @override
  ConsumerState<_DetailCta> createState() => _DetailCtaState();
}

class _DetailCtaState extends ConsumerState<_DetailCta> {
  RequestModel get request => widget.request;
  String get myUid => widget.myUid;
  late Stream<List<ApplicationModel>> _applications;

  @override
  void initState() {
    super.initState();
    _applications = ref.read(applicationRepositoryProvider).watchApplications(
        myUid,
        requireConfirmation: true,
        focusId: myUid.isEmpty || request.ownerId == myUid
            ? null
            : '${request.id}_$myUid');
  }

  Future<void> _withdraw(
      BuildContext context, WidgetRef ref, ApplicationModel app) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.withdrawConfirmTitle),
        content: Text(l10n.withdrawConfirmBody),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.withdrawInterest)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final notices = ref.read(notificationRepositoryProvider);
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(app.id, ApplicationStatus.withdrawn);
      unawaited(Future<void>.sync(() => notices.notify(
            recipientId: request.ownerId,
            type: NotificationType.applicantWithdrawn,
            actorId: myUid,
            actorName: '',
            listingId: request.id,
            listingTitle: request.title,
            applicationId: app.id,
          )).catchError((Object _) {}));
      unawaited(Future<void>.sync(() => notices.removeNotification(
              request.ownerId, 'interest_${request.id}_$myUid'))
          .catchError((Object _) {}));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.withdrawnSnack)));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.actionFailedRetry)));
    }
  }

  void _openChat(BuildContext context, ApplicationModel app) {
    final destination =
        connectionTarget(request, app, myUid, DemoStore.instance.isBlocked);
    if (destination == InboxTarget.none) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.linkChatMissing)));
      return;
    }
    if (destination == InboxTarget.group) {
      Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GroupChatScreen(request: request)));
    } else {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ChatScreen(request: request, application: app)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (request.ownerId == myUid) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => MyRequestsScreen(focusListingId: request.id),
          )),
          icon: const Icon(Icons.list_alt_rounded),
          label: Text(l10n.ownListingManage),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: const Color(0xff105b49),
            foregroundColor: Colors.white,
          ),
        ),
      );
    }
    return StreamBuilder<List<ApplicationModel>>(
      stream: _applications,
      builder: (context, snap) {
        if (snap.hasError) {
          return OutlinedButton.icon(
              icon: const Icon(Icons.refresh_rounded),
              label: Text(l10n.commonRetry),
              onPressed: () => setState(() {
                    final repo = ref.read(applicationRepositoryProvider);
                    repo.refreshApplications();
                    _applications = repo.watchApplications(myUid,
                        requireConfirmation: true,
                        focusId: myUid.isEmpty || request.ownerId == myUid
                            ? null
                            : '${request.id}_$myUid');
                  }));
        }
        if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
          return const Padding(
              padding: EdgeInsets.all(14), child: LinearProgressIndicator());
        }
        final apps = snap.data ?? const <ApplicationModel>[];
        ApplicationModel? mine;
        for (final a in apps) {
          if (a.requestId == request.id && a.applicantId == myUid) {
            mine = a;
          }
        }
        final closed = !request.isOpen || request.isExpired;
        final status = mine?.status;
        final live = status != null &&
            [
              ApplicationStatus.pending,
              ApplicationStatus.chatting,
              ApplicationStatus.active,
              ApplicationStatus.waitlisted,
              'completed'
            ].contains(status);
        final statusText = switch (status) {
          ApplicationStatus.active when request.isCancelled =>
            l10n.cancelledArchive,
          ApplicationStatus.active when request.isEndedGroup =>
            l10n.expiredArchive,
          ApplicationStatus.pending => l10n.ownStatusPending,
          ApplicationStatus.chatting => l10n.ownStatusChatting,
          ApplicationStatus.active => l10n.ownStatusActive,
          ApplicationStatus.waitlisted => l10n.ownStatusWaitlisted,
          'completed' => l10n.ownStatusCompleted,
          _ => (mine == null ? null : l10n.ownStatusEnded),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (statusText != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.primary
                      .withOpacity(AppColors.isDark(context) ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: AppColors.primary.withOpacity(0.35)),
                ),
                child: Row(
                  children: [
                    Icon(
                      switch (status) {
                        ApplicationStatus.pending ||
                        ApplicationStatus.waitlisted =>
                          Icons.hourglass_top_rounded,
                        ApplicationStatus.chatting =>
                          Icons.chat_bubble_outline_rounded,
                        ApplicationStatus.active ||
                        'completed' =>
                          Icons.check_circle_outline_rounded,
                        _ => Icons.info_outline_rounded,
                      },
                      color: AppColors.primaryOf(context),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        statusText,
                        style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: AppColors.textOf(context)),
                      ),
                    ),
                  ],
                ),
              ),
              if (status != ApplicationStatus.pending)
                const SizedBox(height: 10),
            ],
            if (status != ApplicationStatus.pending &&
                (!live ||
                    visibleApplication(
                        mine!, myUid, DemoStore.instance.isBlocked)))
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: live
                    ? FilledButton.icon(
                        onPressed: () => _openChat(context, mine!),
                        icon: const Icon(Icons.chat_bubble_rounded),
                        label: Text(status == ApplicationStatus.waitlisted
                            ? l10n.chatHistoryOnly
                            : l10n.chat),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff105b49),
                          foregroundColor: Colors.white,
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: closed
                            ? null
                            : () async {
                                final me = await ref
                                    .read(userRepositoryProvider)
                                    .getUser(myUid)
                                    .catchError((Object _) => null);
                                if (!context.mounted) return;
                                await showInterestFlow(context, ref, request,
                                    uid: myUid,
                                    actorName: (me?.name.isNotEmpty ?? false)
                                        ? me!.name
                                        : (currentFirebaseUser()?.displayName ??
                                            ''));
                              },
                        icon: const Icon(Icons.favorite_rounded),
                        label: Text(closed
                            ? switch (request.status) {
                                'cancelled' => l10n.cancelledLabel,
                                'completed' => l10n.completed,
                                'expired' || 'open' => l10n.expired,
                                _ => l10n.statusClosed,
                              }
                            : request.isFull
                                ? l10n.joinWaitlist
                                : request.isGroup
                                    ? l10n.joinGroup
                                    : (request.isOffer
                                        ? l10n.iAmInterested
                                        : l10n.iCanHelp)),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xff105b49),
                          foregroundColor: Colors.white,
                        ),
                      ),
              ),
            if (mine != null &&
                !request.isEndedGroup &&
                canWithdraw(mine.status))
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (mine.intro.isNotEmpty &&
                      (status == ApplicationStatus.pending ||
                          status == ApplicationStatus.waitlisted))
                    SentNoteButton(application: mine),
                  TextButton.icon(
                    onPressed: () => _withdraw(context, ref, mine!),
                    icon: const Icon(Icons.undo_rounded, size: 16),
                    label: Text(mine.status == ApplicationStatus.active
                        ? l10n.giveUpSpot
                        : l10n.withdrawInterest),
                  )
                ],
              ),
          ],
        );
      },
    );
  }
}
