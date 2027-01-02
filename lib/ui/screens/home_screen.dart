import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/deep_link.dart';
import '../../core/inbox.dart';
import '../../core/deleted_listings.dart';
import '../widgets/link_failure.dart';
import '../../core/locale_provider.dart' show languageNativeNames;
import '../../core/expiry_sweep.dart';
import '../widgets/owner_feedback.dart';
import '../../core/pagination.dart';
import '../../core/install_prompt.dart';
import '../../core/saved_search.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/elver_feed.dart';
import '../widgets/neighbourhood_feed.dart';
import '../widgets/community_headers.dart';
import '../widgets/profile_activity.dart';
import '../widgets/category_art.dart';
import '../widgets/listing_photo.dart';
import '../../core/status.dart';
import '../../core/demo/demo_store.dart';
import '../../core/demo_listing_copy.dart';
import '../../core/feed_personalization.dart';
import '../widgets/feed_interests.dart';
import '../../core/listing_discovery.dart';
import '../../core/translation_service.dart';
import '../../core/map_discovery.dart';
import '../../core/local_notifications.dart';
import '../../core/models/application_model.dart';
import '../../core/models/request_model.dart';
import '../../core/models/user_model.dart';
import '../../core/application_flow.dart';
import '../../core/connections_logic.dart';
import '../../core/models/message_model.dart';
import '../../core/providers.dart';
import '../../core/repositories/safety_repository.dart';
import '../../core/taxonomy.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/app_logo.dart';
import '../widgets/category_style.dart';
import '../widgets/decorative_pattern.dart';
import '../widgets/map_view.dart';
import '../widgets/request_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/interest_flow.dart';
import '../widgets/application_intro.dart';
import '../widgets/error_state.dart';
import '../widgets/translatable_text.dart';
import '../widgets/shimmer_card.dart';
import '../widgets/live_name.dart';
import '../widgets/tab_back_scope.dart';
import 'chat_screen.dart';
import 'invite_screen.dart';
import '../../core/invite.dart';
import 'weekly_screen.dart';
import '../../core/weekly_digest.dart';
import 'events_screen.dart';
import 'arrival_screen.dart';
import 'communities_screen.dart';
import 'community_detail_screen.dart';
import 'group_chat_screen.dart';
import 'login_screen.dart';
import 'my_requests_screen.dart';
import 'notifications_screen.dart';
import 'public_profile_screen.dart';
import 'my_reviews_screen.dart';
import 'profile_edit_screen.dart';
import 'request_detail_screen.dart';
import 'new_listing.dart';
import 'saved_searches_screen.dart';
import '../../core/repositories/personal_repository.dart';
import '../widgets/install_sheet.dart';
import 'settings_screen.dart';
import 'signup_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final List<RequestModel> _allRequests = [];
  final List<ApplicationModel> _applications = [];
  String _connFilter = ApplicationStatus.active;
  bool _connFilterTouched = false;
  final _connectionQuery = TextEditingController();
  bool _onlyUnreadThreads = false;
  bool _completedOnly = false;
  bool _interestOnly = false;
  void _clearConnectionSearch() {
    _connectionQuery.clear();
    _onlyUnreadThreads = false;
    _completedOnly = false;
    _interestOnly = false;
    _connVisibleCount = PageSizes.connectionsReveal;
    _connAutoLoadsUsed = 0;
  }

  final Set<String> _expandedConnGroups = {};
  StreamSubscription<List<RequestModel>>? _reqSub;
  StreamSubscription<List<ApplicationModel>>? _appSub;
  // Stream failures with nothing loaded yet surface as an
  // error state with retry instead of a misleading empty feed.
  bool _feedError = false;
  bool _appsError = false;
  late final StreamSubscription<void> _storeSub;
  StreamSubscription<void>? _blocksSub;
  final _blocksReady = Completer<void>();
  late final StreamSubscription<List<AppNotification>> _notifSub;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _mapSearchFocus = FocusNode();
  int _mapResetVersion = 0;
  final _feedScroll = ScrollController();
  // Incremental feed reveal: render the first page of cards, then
  // grow on scroll / "show more" instead of building every card
  // (and firing every photo load) up front.
  static const _feedPageSize = PageSizes.feedReveal;
  int _visibleCount = _feedPageSize;
  int _filteredCount = 0;
  String _feedSignature = '';
  bool _loadingMoreFeed = false;
  int _autoLoadsUsed = 0;
  // Connections reveal window + cursor paging state.
  final _connScroll = ScrollController();
  int _connVisibleCount = PageSizes.connectionsReveal;
  int _connFilteredCount = 0;
  bool _loadingMoreApps = false;
  int _connAutoLoadsUsed = 0;
  String _connAutoLoadBucket = '';
  List<String> _recentSearches = [];
  bool _loading = true;
  int _tab = 0;
  String _category = 'all';
  bool _myCommunitiesOnly = false;
  bool _webFiltersOpen = false;
  final Map<String, int> _topicCounts = {};
  Set<String> _myCommunityIds = {};
  String _kindFilter = 'all'; // all | request | offer
  String _query = '';
  String _sort = 'new';
  Set<String> _interests = {};
  SharedPreferences? _weeklyPrefs;
  Map<String, FeedRank> _ranks = {};
  int _preferenceVersion = 0;
  String get _preferenceKey => 'elver_feed_v1_$_uid';

  Future<void> _readFeedPreferences() async {
    final key = _preferenceKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || key != _preferenceKey || _preferenceVersion != 0) return;
      _weeklyPrefs = prefs;
      final saved = prefs.getStringList(key);
      if (saved == null || saved.isEmpty) return;
      if (!{
        'new',
        'personal',
        'distance',
        'soon',
        if (DemoStore.instance.demoMode) 'featured'
      }.contains(saved.first)) {
        return;
      }
      setState(() {
        _sort = saved.first;
        _interests = saved.skip(1).where(kCategories.contains).toSet();
        _filteredCache = null;
      });
    } catch (_) {/* Keep the default order if storage is unavailable. */}
  }

  Future<void> _selectOrder(String order,
      {Set<String>? topics, bool scroll = true}) async {
    final version = ++_preferenceVersion;
    setState(() {
      _sort = order;
      if (topics != null) _interests = topics;
      _filteredCache = null;
    });
    if (!kIsWeb) return;
    if (scroll && _feedScroll.hasClients && _feedScroll.offset > 265) {
      _feedScroll.jumpTo(0);
    }
    final key = _preferenceKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || version != _preferenceVersion || key != _preferenceKey) {
        return;
      }
      if (await prefs.setStringList(key, [order, ..._interests])) return;
    } catch (_) {/* Apply the choice for this session. */}
    if (mounted && version == _preferenceVersion) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(AppLocalizations.of(context)!.feedPreferenceError)));
    }
  }

  Future<void> _chooseInterests() async {
    final choices = await showDialog<Set<String>>(
        context: context, builder: (_) => FeedInterests(initial: _interests));
    if (choices != null && mounted) {
      await _selectOrder('personal', topics: choices);
    }
  }

  Timer? _debounce;
  int? _radiusKm;
  bool _verifyBannerDismissed = false;
  bool _verifyBusy = false;
  UserModel _profile = UserModel(uid: '', name: '');
  final Set<String> _expiryNotified = {};
  // Listings/applications this session already sweep-attempted, so
  // a denied transition (legacy listing without expiresAtTs) is
  // not retried on every feed emission.
  final Set<String> _sweepTried = {};
  final Set<String> _ownerEndTried = {};
  Future<void> _ownerEnds = Future.value();

  // A different client may have swept the listing before the owner returned.
  // Serialize listing queries and coalesce the local sweep and its live echo.
  void _resumeOwnerEnd(RequestModel r) {
    if (r.ownerId != _uid ||
        _uid.isEmpty ||
        !_ownerEndTried.add(expiryNoticeKey(r))) {
      return;
    }
    _ownerEnds = _ownerEnds.then((_) async {
      if (!mounted || r.ownerId != _uid) return;
      final actions = ref.read(ownerActionsProvider);
      final result = await actions.resumeEnd(r,
          now: DateTime.now(),
          pendingVisible: _applications.any((a) =>
              a.requestId == r.id &&
              a.ownerId == _uid &&
              endsOnListingClose(a.status)));
      if (mounted && result.incomplete) {
        showOwnerResult(
            context,
            actions,
            r,
            InterestUpdate.close,
            result,
            r.isCancelled
                ? AppLocalizations.of(context)!.notifEventCancelledTitle
                : AppLocalizations.of(context)!.expired);
      }
    });
  }

  final Set<String> _applicantEndTried = {};
  int _unread = 0;
  Set<String> _favorites = {};
  Map<String, DateTime> _readState = {};
  final Map<String, List<MessageModel>> _threadMessages = {};
  final Map<String, StreamSubscription<List<MessageModel>>> _threadSubs = {};
  StreamSubscription<Set<String>>? _favSub;
  StreamSubscription<User?>? _authSub;
  bool _sessionEnded = false;
  StreamSubscription<Map<String, DateTime>>? _readSub;
  final Map<String, String> _nameCache = {};
  // Tabs build lazily on first visit, then stay alive in an
  // IndexedStack (scroll state preserved, map tiles not refetched
  // on every tab switch).
  final Set<int> _visitedTabs = {0};

  // Filtered-feed cache: _filteredRequests() is called several
  // times per build (header count, feed, map) and sorts with a
  // match-score lookup; recompute only when inputs change.
  final _checkedSearchIds = <String>{};
  final _moreAlertIds = <String>{};
  bool _wasConfirmed = false;
  bool _savedSearchesChecked = false;
  bool _checkingAlerts = false;
  bool _alertsFailed = false;
  bool _pageFailed = false;
  SavedSearch? _waitingSearch;
  bool _profileLoaded = false;
  List<RequestModel>? _filteredCache;
  String _filteredCacheKey = '';
  int _requestsVersion = 0;

  String get _uid {
    if (DemoStore.instance.demoMode) return DemoStore.demoUid;
    try {
      return FirebaseAuth.instance.currentUser?.uid ?? '';
    } catch (_) {
      return '';
    }
  }

  void _listenBlocks() {
    _blocksSub?.cancel();
    _blocksSub = SafetyRepository().watchBlocks(_uid).listen((_) {
      if (!_blocksReady.isCompleted) _blocksReady.complete();
      if (mounted && _profileLoaded) _checkSavedSearches();
    }, onError: (_) {});
  }

  void _subscribeRequests() {
    _reqSub?.cancel();
    _reqSub =
        ref.read(requestRepositoryProvider).watchRequests().listen((list) {
      if (!mounted) return;
      setState(() {
        _allRequests
          ..clear()
          ..addAll(list);
        _requestsVersion++;
        _loading = false;
        _feedError = false;
      });
      _syncThreads();
      _consumeDeepLink();
      final confirmed = ref.read(requestRepositoryProvider).feedConfirmed;
      if (confirmed && !_wasConfirmed) {
        _alertsFailed = false;
        _waitingSearch = null;
        _savedSearchesChecked = false;
        _checkedSearchIds.clear();
        _moreAlertIds.clear();
      }
      _wasConfirmed = confirmed;
      _checkSavedSearches();
      if (confirmed) {
        _handleExpiredListings(list);
      }
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        if (l10n != null) {
          LocalNotifications.sync(
            requests: list,
            uid: _uid,
            expiryTitle: l10n.notifListingExpiredTitle,
            expiryBody: l10n.notifListingExpiredBody,
          );
        }
      }
    }, onError: (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _feedError = true;
        });
      }
    });
  }

  String? _focusedConnection;
  void _subscribeApplications() {
    final previous = _appSub;
    _appSub = ref
        .read(applicationRepositoryProvider)
        .watchApplications(_uid, focusId: _focusedConnection)
        .listen((list) {
      if (!mounted) return;
      setState(() {
        _applications
          ..clear()
          ..addAll(list);
        _appsError = false;
      });
      _syncThreads();
      _endOwnExpiredInterest();
    }, onError: (_) {
      // Signing out revokes Firestore access while listeners are
      // closing; that expected permission error is not user-facing,
      // hence the uid guard.
      if (mounted && _uid.isNotEmpty) setState(() => _appsError = true);
    });
    previous?.cancel();
  }

  /// Recheck access even for a link to a cached card.
  void _consumeDeepLink() {
    final visit = DeepLink.pendingVisit;
    if (visit != null) {
      DeepLink.pendingVisit = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (visit == InviteVisit.week) {
          _openWeek(eindhoven: true);
        } else if (visit == InviteVisit.eindhoven) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  const ArrivalScreen(city: 'Eindhoven', country: 'NL')));
        }
      });
      return;
    }
    // Community invite link (?community=<id>&code=<code>): open
    // the community once; the screen auto-joins with a valid code.
    final communityId = DeepLink.pendingCommunityId;
    if (communityId != null) {
      final code = DeepLink.pendingCommunityCode;
      DeepLink.pendingCommunityId = null;
      DeepLink.pendingCommunityCode = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => CommunityDetailScreen(
                communityId: communityId, inviteCode: code),
          ));
        }
      });
    }
    final id = DeepLink.pendingListingId;
    if (id == null) return;
    DeepLink.pendingListingId = null;
    final uid = _uid;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _uid == uid) _openListingLink(id);
    });
  }

  Future<void> _openListingLink(String id) async {
    final uid = _uid;
    final t = AppLocalizations.of(context)!;
    String reason;
    try {
      await _blocksReady.future.timeout(const Duration(seconds: 8));
      if (!mounted || uid != _uid) return;
      final listing = await ref
          .read(requestRepositoryProvider)
          .resolveLink(id)
          .timeout(const Duration(seconds: 10));
      if (!mounted || uid != _uid) return;
      if (listing == null || DeletedListings.contains(id)) {
        reason = t.linkListingMissing;
      } else if (listing.ownerId != uid &&
          DemoStore.instance.isBlocked(listing.ownerId)) {
        reason = t.listingLinkBlocked;
      } else {
        _openDetail(listing);
        return;
      }
    } catch (_) {
      reason = t.linkCheckFailed;
    }
    if (!mounted || _uid != uid) return;
    final action = await showLinkFailure(context, reason, connections: false);
    if (mounted && _uid == uid && action == LinkAction.retry) {
      if (!_blocksReady.isCompleted) _listenBlocks();
      await _openListingLink(id);
    }
  }

  void _onFeedScroll() {
    if (!_feedScroll.hasClients) return;
    final pos = _feedScroll.position;
    if (pos.pixels < pos.maxScrollExtent - 600) return;
    if (_visibleCount < _filteredCount) {
      setState(() => _visibleCount += _feedPageSize);
    } else if (!_pageFailed) {
      _loadMoreFeed();
    }
  }

  Future<void> _loadMoreFeed({SavedSearch? search}) async {
    final repo = ref.read(requestRepositoryProvider);
    if (_loadingMoreFeed || !repo.hasMoreRequests) return;
    setState(() {
      _loadingMoreFeed = true;
      _pageFailed = false;
    });
    try {
      if (search == null) {
        await repo.loadMoreRequests();
      } else {
        await repo.loadSearchPage(search.lastCheckedAt,
            includeBoundary: search.lastCheckedId.isNotEmpty,
            publicOnly: search.local);
      }
      if (mounted) setState(() => _visibleCount += _feedPageSize);
    } catch (_) {
      if (mounted) setState(() => _pageFailed = true);
    } finally {
      if (mounted) setState(() => _loadingMoreFeed = false);
    }
  }

  void _onConnScroll() {
    if (!_connScroll.hasClients) return;
    final pos = _connScroll.position;
    if (pos.pixels < pos.maxScrollExtent - 600) return;
    if (_connVisibleCount < _connFilteredCount) {
      setState(() => _connVisibleCount += PageSizes.connectionsReveal);
    } else {
      _loadMoreApps();
    }
  }

  Future<void> _loadMoreApps() async {
    final repo = ref.read(applicationRepositoryProvider);
    if (_loadingMoreApps || !repo.hasMoreApplications) return;
    setState(() => _loadingMoreApps = true);
    try {
      await repo.loadMoreApplications(_uid);
      if (mounted) {
        setState(() => _connVisibleCount += PageSizes.connectionsReveal);
      }
    } finally {
      if (mounted) setState(() => _loadingMoreApps = false);
    }
  }

  void _retryFeed() {
    setState(() {
      _pageFailed = false;
      _alertsFailed = false;
      _autoLoadsUsed = 0;
      _feedError = false;
      _loading = _allRequests.isEmpty;
    });
    if (!_blocksReady.isCompleted) _listenBlocks();
    if (_reqSub != null) {
      // Shared feed stream: restart its queries from page one
      // instead of resubscribing (other screens share it too).
      ref.read(requestRepositoryProvider).refreshRequests();
    } else {
      _subscribeRequests();
    }
  }

  void _retryApplications() {
    setState(() => _appsError = false);
    if (_appSub != null) {
      ref.read(applicationRepositoryProvider).refreshApplications();
    } else {
      _subscribeApplications();
    }
  }

  @override
  void initState() {
    super.initState();
    _feedScroll.addListener(_onFeedScroll);
    _connScroll.addListener(_onConnScroll);
    _loadRecentSearches();
    _mapSearchFocus.addListener(() {
      if (mounted && !_mapSearchFocus.hasFocus) {
        _commitRecentSearch(_searchController.text);
      }
    });
    if (kIsWeb) {
      if (DemoStore.instance.demoMode) _sort = 'featured';
      _readFeedPreferences();
    }
    _searchFocus.addListener(() {
      if (!mounted) return;
      // Leaving the field commits the typed query as a recent
      // search (typing alone would record partial queries).
      if (!_searchFocus.hasFocus) {
        _commitRecentSearch(_searchController.text);
      }
      setState(() {});
    });
    _listenBlocks();
    _subscribeRequests();
    _subscribeApplications();
    ref.listenManual(joinedGroupsProvider(_uid), (_, next) {
      final list = next.asData?.value;
      if (!mounted || list == null) return;
      final mine = list.where((c) => c.isMember(_uid)).map((c) => c.id).toSet();
      setState(() {
        _myCommunityIds = mine;
        _filteredCache = null;
      });
    }, fireImmediately: true);
    _notifSub = ref
        .read(notificationRepositoryProvider)
        .watchNotifications(_uid)
        .listen((list) {
      if (!mounted) return;
      setState(() => _unread = list.where((n) => !n.read).length);
    }, onError: (_) {});
    if (DemoStore.instance.demoMode) {
      _profile = DemoStore.instance.demoUser();
    }
    var blockRevision = DemoStore.instance.blockRevision;
    _storeSub = DemoStore.instance.changes.listen((_) {
      if (!mounted) return;
      if (blockRevision != DemoStore.instance.blockRevision) {
        blockRevision = DemoStore.instance.blockRevision;
        _syncThreads();
      }
      setState(() {
        if (DemoStore.instance.demoMode) {
          _profile = DemoStore.instance.demoUser();
        }
      });
    });
    final personal = ref.read(personalRepositoryProvider);
    _favSub = personal.watchFavorites(_uid).listen((fav) {
      if (mounted) {
        setState(() {
          _favorites = fav;
          _filteredCache = null;
        });
      }
    }, onError: (_) {});
    _readSub = personal.watchReadState(_uid).listen((state) {
      if (mounted) setState(() => _readState = state);
    }, onError: (_) {});
    _loadProfile();
    // Revoked/expired session (password changed elsewhere, account
    // disabled, token revoked): leave Home for the login screen
    // instead of sitting on stale data with failing streams.
    // Demo mode has no Firebase session and is exempt.
    if (!DemoStore.instance.demoMode) {
      try {
        _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
          if (user == null && mounted && !_sessionEnded) {
            _sessionEnded = true;
            final l10n = AppLocalizations.of(context);
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (route) => false,
            );
            if (l10n != null) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(l10n.sessionExpired)));
            }
          }
        }, onError: (_) {});
      } catch (_) {}
    }
  }

  /// Chat threads the user can see: 1:1 per application in a chat
  /// status, group thread per group listing (deduped across the
  /// user's applications on it). Bounded: one listener per thread,
  /// messages capped at kPreviewMessageLimit; preview/unread derive
  /// from the same stream the chat screen uses.
  String? _threadKeyFor(ApplicationModel app) {
    // Waitlisted after chatting keeps the (read-only) history
    // reachable; writing stays gated by status in ChatScreen.
    if (![
      ApplicationStatus.chatting,
      ApplicationStatus.active,
      'completed',
      ApplicationStatus.waitlisted
    ].contains(app.status)) {
      return null;
    }
    if (!visibleApplication(app, _uid, DemoStore.instance.isBlocked)) {
      return null;
    }
    final req = _requestById(app.requestId);
    if (req != null &&
        req.isGroup &&
        app.status != ApplicationStatus.chatting &&
        app.status != ApplicationStatus.waitlisted) {
      return groupThreadKey(req.id);
    }
    return appThreadKey(app.id);
  }

  void _syncThreads() {
    final wanted = <String, bool>{}; // key -> isGroup
    for (final app in _applications) {
      final key = _threadKeyFor(app);
      if (key != null) wanted[key] = key.startsWith('group_');
    }
    for (final key in _threadSubs.keys.toList()) {
      if (!wanted.containsKey(key)) {
        _threadSubs.remove(key)?.cancel();
        _threadMessages.remove(key);
      }
    }
    final repo = ref.read(messageRepositoryProvider);
    wanted.forEach((key, isGroup) {
      if (_threadSubs.containsKey(key)) return;
      final stream = isGroup
          ? repo.watchGroupMessages(key.substring(6),
              limit: kPreviewMessageLimit)
          : repo.watchMessages(key, limit: kPreviewMessageLimit);
      _threadSubs[key] = stream.listen((msgs) {
        if (!mounted) return;
        // Skip the whole-home rebuild when nothing visible
        // changed (same last message + count): thread streams
        // re-emit on unrelated writes.
        final previous = _threadMessages[key];
        if (previous != null &&
            previous.length == msgs.length &&
            (msgs.isEmpty || previous.last.id == msgs.last.id)) {
          _threadMessages[key] = msgs;
          return;
        }
        setState(() => _threadMessages[key] = msgs);
      }, onError: (_) {});
    });
  }

  int _threadUnread(String? key) {
    if (key == null) return 0;
    return unreadCount(_threadMessages[key] ?? const [], _uid, _readState[key]);
  }

  int get _totalUnread =>
      _threadMessages.keys.fold(0, (sum, k) => sum + _threadUnread(k));

  /// No server scheduler on the free plan, so expiry is handled
  /// client-side by whoever encounters the listing (feed,
  /// community page, saved-search check): any signed-in user
  /// flips an expired open listing to `expired` — rules allow
  /// exactly that transition once the expiry instant passed —
  /// and the owner is notified once (deterministic dedupe id
  /// shared by owner and sweeper). A listing nobody views stays
  /// open in storage but hidden by the date filter everywhere.
  void _handleExpiredListings(List<RequestModel> list) {
    final now = DateTime.now();
    for (final r in list) {
      if (r.status == 'expired' || r.isCancelled) {
        _resumeOwnerEnd(r);
      }
      // Weekly-recurring offers/groups republish themselves
      // instead of expiring; applicants stay attached. Only the
      // owner republishes, so others never sweep these.
      if (shouldAutoRepublish(r, _uid, now)) {
        final key = 'repub_${r.id}_${r.expiresAt.millisecondsSinceEpoch}';
        if (!_expiryNotified.add(key)) continue;
        _renew(r, now, key);
      }
    }
    for (final r in sweepCandidates(list, now, alreadyTried: _sweepTried)) {
      _sweepTried.add(r.id);
      _sweepOne(r);
    }
    _endOwnExpiredInterest();
  }

  Future<void> _renew(RequestModel r, DateTime now, String key) async {
    final notices = ref.read(notificationRepositoryProvider);
    try {
      if (!await ref.read(requestRepositoryProvider).renewIfExpired(r, now)) {
        return;
      }
    } catch (_) {
      _expiryNotified.remove(key);
      return;
    }
    try {
      await notices.notify(
          recipientId: r.ownerId,
          type: NotificationType.listingRepublished,
          actorId: r.ownerId,
          listingId: r.id,
          listingTitle: r.title,
          dedupeKey: key);
    } catch (_) {
      // A missed notification must never repeat a committed renewal.
    }
  }

  Future<void> _sweepOne(RequestModel r) async {
    final done = await ref
        .read(requestRepositoryProvider)
        .sweepExpiredListing(r, actorId: _uid, actorName: _profile.name);
    if (done && mounted) _resumeOwnerEnd(r.copyWith(status: 'expired'));
  }

  /// My own open interest on a listing that expired (whoever
  /// swept it) or closed without the owner ending it: end it and
  /// notify myself once. A third-party sweeper cannot enumerate
  /// or touch other people's applications — that would leak
  /// applicant ids/intros — so applicants close their own here;
  /// rules allow exactly that transition.
  void _endOwnExpiredInterest() {
    if (_uid.isEmpty) return;
    for (final app in _applications) {
      if (app.applicantId != _uid || !endsOnListingClose(app.status)) {
        continue;
      }
      final listing = _requestById(app.requestId);
      if (listing == null) continue;
      final ended = listing.isCancelled ||
          listing.status == 'expired' ||
          listing.status == 'closed' ||
          (listing.isOpen && listing.isExpired && !listing.repeatWeekly);
      if (!ended || !_applicantEndTried.add(app.id)) continue;
      _finishInterest(app.id, listing);
    }
  }

  Future<void> _finishInterest(String id, RequestModel listing) async {
    final notices = ref.read(notificationRepositoryProvider);
    final uid = _uid;
    try {
      await ref
          .read(applicationRepositoryProvider)
          .setStatus(id, ApplicationStatus.notSelected);
      await notices.notify(
        recipientId: uid,
        type: NotificationType.listingClosed,
        actorId: uid,
        actorName: listing.ownerName,
        listingId: listing.id,
        listingTitle: listing.title,
        applicationId: id,
        dedupeKey: expiryClosedNoticeKey(id, listing),
      );
    } catch (_) {
      _applicantEndTried.remove(id);
    }
  }

  Future<void> _loadProfile() async {
    try {
      final user = await ref.read(userRepositoryProvider).getUser(_uid);
      if (user != null && mounted) setState(() => _profile = user);
    } catch (_) {}
    if (!mounted) return;
    _profileLoaded = true;
    _checkSavedSearches();
  }

  /// Check on open, on reconnection and on explicit continuation. A missing
  /// source must never move a checkpoint past an unexamined page.
  Future<void> _checkSavedSearches() async {
    final uid = _uid;
    if (!mounted ||
        uid.isEmpty ||
        _savedSearchesChecked ||
        _checkingAlerts ||
        _alertsFailed) {
      return;
    }
    if (!DemoStore.instance.demoMode &&
        (!_profileLoaded || !_blocksReady.isCompleted)) {
      return;
    }
    final repo = ref.read(requestRepositoryProvider);
    if (!repo.feedConfirmed) return;
    bool covered(SavedSearch s) => repo.coversSearchFeed(s.lastCheckedAt,
        publicOnly: s.local, includeBoundary: s.lastCheckedId.isNotEmpty);
    final waiting = _waitingSearch;
    if (waiting != null && !covered(waiting)) return;
    _checkingAlerts = true;
    final version = _requestsVersion;
    final now = DateTime.now().toUtc();
    try {
      final personal = ref.read(personalRepositoryProvider);
      final searches = await personal.searchesForAlerts(uid);
      if (!mounted || uid != _uid || !repo.feedConfirmed) return;
      final notified = <String>{};
      _moreAlertIds.removeWhere((id) => !searches.any((s) => s.id == id));
      SavedSearch? pending;
      for (final search in searches) {
        if (!mounted || uid != _uid || !repo.feedConfirmed) return;
        if (_checkedSearchIds.contains(search.id)) continue;
        // Don't skip older, unloaded results by checkpointing a partial window.
        if (!covered(search)) {
          if (pending == null ||
              search.lastCheckedAt.isAfter(pending.lastCheckedAt)) {
            pending = search;
          }
          continue;
        }
        try {
          final notices = ref.read(notificationRepositoryProvider);
          final more = await deliverSearchBatch(
              search: search,
              listings: _allRequests,
              uid: uid,
              now: now,
              distanceKm: _distanceKm,
              valid: () =>
                  mounted &&
                  uid == _uid &&
                  (DemoStore.instance.demoMode ||
                      version == _requestsVersion) &&
                  covered(search),
              blocked: DemoStore.instance.isBlocked,
              delivered: notified,
              resolve: repo.resolveLink,
              notify: (r) => notices.notify(
                  recipientId: uid,
                  type: NotificationType.savedSearchMatch,
                  actorId: uid,
                  listingId: r.id,
                  listingTitle: r.isCommunityOnly ? '' : r.title,
                  dedupeKey: 'ss_listing_${r.id}'),
              commit: (checkpoint) =>
                  personal.markSearchChecked(uid, checkpoint));
          if (more == null || !mounted || uid != _uid) return;
          if (more) {
            _moreAlertIds.add(search.id);
          } else {
            _moreAlertIds.remove(search.id);
          }
          _checkedSearchIds.add(search.id);
        } catch (_) {
          _alertsFailed = true;
        }
      }
      if (!mounted || uid != _uid || !repo.feedConfirmed) return;
      _waitingSearch = pending;
      _savedSearchesChecked = pending == null && !_alertsFailed;
    } catch (_) {
      _alertsFailed = true;
    } finally {
      _checkingAlerts = false;
      if (mounted) {
        setState(() {});
        if (version != _requestsVersion && !_savedSearchesChecked) {
          _checkSavedSearches();
        }
      }
    }
  }

  bool _savingSearch = false;
  Future<void> _saveCurrentSearch() async {
    if (_savingSearch) return;
    final l10n = AppLocalizations.of(context)!;
    final uid = _uid;
    void hint(String label) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(label)));
      }
    }

    if (_kindFilter == 'favorites' || _myCommunitiesOnly) {
      hint(l10n.searchFilterScope);
      return;
    }
    final now = DateTime.now();
    final search = SavedSearch(
      id: 'ss${now.microsecondsSinceEpoch}',
      query: _searchController.text.trim(),
      category: _category,
      kind: _kindFilter == 'favorites' ? 'all' : _kindFilter,
      radiusKm: _radiusKm,
      createdAt: now,
      // Only listings from now on alert; the current feed is
      // already visible to the user.
      lastCheckedAt: now,
    );
    if (search.query.length > 120) {
      hint(l10n.searchTooLong);
      return;
    }
    if (search.query.isEmpty &&
        search.category == 'all' &&
        search.kind == 'all' &&
        search.radiusKm == null) {
      return;
    }
    _savingSearch = true;
    try {
      final personal = ref.read(personalRepositoryProvider);
      final current = await personal.watchSavedSearches(uid).first;
      if (!mounted || uid != _uid || uid.isEmpty) return;
      if (current.any(search.sameCriteria)) {
        hint(l10n.searchExists);
      } else if (current.length >= PersonalRepository.savedSearchLimit) {
        hint(l10n.searchLimit);
      } else {
        await personal.saveSavedSearch(uid, search);
        hint(l10n.savedSearchSaved);
      }
    } catch (_) {
      hint(l10n.actionFailedRetry);
    } finally {
      _savingSearch = false;
    }
  }

  Future<void> _openSettings() async {
    final picked = await Navigator.of(context).push<SavedSearch>(
        MaterialPageRoute(builder: (_) => const SettingsScreen()));
    _refreshPendingSearches();
    if (picked != null && mounted) _applySearch(picked);
  }

  Future<void> _openSavedSearches() async {
    final picked = await Navigator.of(context).push<SavedSearch>(
      MaterialPageRoute(builder: (_) => const SavedSearchesScreen()),
    );
    _refreshPendingSearches();
    if (picked == null || !mounted) return;
    _applySearch(picked);
  }

  void _refreshPendingSearches() {
    if (!mounted || _checkingAlerts) return;
    _waitingSearch = null;
    _alertsFailed = false;
    _savedSearchesChecked = false;
    _checkedSearchIds.removeAll(_moreAlertIds);
    _checkSavedSearches();
  }

  void _applySearch(SavedSearch picked) {
    _debounce?.cancel();
    _searchFocus.unfocus();
    if (_feedScroll.hasClients) _feedScroll.jumpTo(0);
    setState(() {
      _tab = 0;
      _visitedTabs.add(0);
      _myCommunitiesOnly = false;
      _webFiltersOpen = false;
      _query = picked.query.trim().toLowerCase();
      _searchController.text = picked.query;
      _category = picked.category;
      _kindFilter = picked.kind;
      _radiusKm = picked.radiusKm;
    });
  }

  static const _recentSearchesKey = 'recent_searches_v1';

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(_recentSearchesKey) ?? const [];
      if (mounted) {
        setState(() => _recentSearches = normalizeRecentSearches(stored));
      }
    } catch (_) {}
  }

  Future<void> _persistRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentSearchesKey, _recentSearches);
    } catch (_) {}
  }

  void _commitRecentSearch(String raw) {
    final next = addRecentSearch(_recentSearches, raw);
    if (next.length == _recentSearches.length &&
        next.every(_recentSearches.contains)) {
      // Still refresh order when an existing entry moved to front.
      if (next.isEmpty || next.first == _recentSearches.first) return;
    }
    setState(() => _recentSearches = next);
    _persistRecentSearches();
  }

  void _applyRecentSearch(String query) {
    _debounce?.cancel();
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    setState(() => _query = query.trim().toLowerCase());
    _commitRecentSearch(query);
    _searchFocus.unfocus();
  }

  void _removeRecentSearch(String query) {
    setState(() =>
        _recentSearches = _recentSearches.where((e) => e != query).toList());
    _persistRecentSearches();
  }

  void _clearRecentSearches() {
    setState(() => _recentSearches = []);
    _persistRecentSearches();
  }

  bool get _filtersActive =>
      _query.isNotEmpty ||
      _kindFilter != 'all' ||
      _category != 'all' ||
      _radiusKm != null ||
      _myCommunitiesOnly ||
      (!kIsWeb && _sort != 'new');

  void _clearAllFilters() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() {
      _mapResetVersion++;
      _query = '';
      _kindFilter = 'all';
      _category = 'all';
      _radiusKm = null;
      _myCommunitiesOnly = false;
      if (!kIsWeb) _sort = 'new';
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _reqSub?.cancel();
    _appSub?.cancel();
    _blocksSub?.cancel();
    _storeSub.cancel();
    _notifSub.cancel();
    _favSub?.cancel();
    _authSub?.cancel();
    _readSub?.cancel();
    for (final s in _threadSubs.values) {
      s.cancel();
    }
    _searchController.dispose();
    _searchFocus.dispose();
    _mapSearchFocus.dispose();
    _feedScroll.dispose();
    _connScroll.dispose();
    _connectionQuery.dispose();
    super.dispose();
  }

  List<RequestModel> get _openRequests =>
      _allRequests.where((r) => r.isOpen && !r.isExpired).toList();

  List<ApplicationModel> get _myApplications =>
      _applications.where((a) => a.applicantId == _uid).toList();

  ApplicationModel? _myApplicationFor(String requestId) {
    for (final a in _applications) {
      if (a.requestId == requestId && a.applicantId == _uid) return a;
    }
    return null;
  }

  String? _myStatusFor(String requestId) =>
      _myApplicationFor(requestId)?.status;

  RequestModel? _requestById(String id) {
    for (final r in _allRequests) {
      if (r.id == id) return r;
    }
    return null;
  }

  List<RequestModel> _filteredRequests() {
    final locale = Localizations.localeOf(context).languageCode;
    final cacheKey = '$_requestsVersion|$_kindFilter|$_category|$_query|'
        '$_radiusKm|$_sort|$locale|${_favorites.length}|'
        '${DemoStore.instance.blockRevision}|'
        '${_profile.skills.join(',')}|${_profile.latitude}|'
        '${_profile.longitude}|$_uid|$_myCommunitiesOnly|'
        '${_myCommunityIds.length}';
    final cached = _filteredCache;
    if (cached != null && _filteredCacheKey == cacheKey) return cached;
    _topicCounts.clear();
    final list = _openRequests.where((r) {
      if (r.ownerId != _uid && DemoStore.instance.isBlocked(r.ownerId)) {
        return false;
      }
      final matchesKind = _kindFilter == 'all' ||
          r.kind == _kindFilter ||
          (_kindFilter == 'favorites' && _favorites.contains(r.id));
      final matchesCategory =
          _category == 'all' || r.offerCategory == _category;
      final sample = r.sampleCopy(context);
      final matchesQuery = listingMatchesQuery(
        r,
        _query,
        translatedTitle: sample?.title ??
            TranslationService.cachedTranslation(r.title, locale),
        translatedDescription: sample?.body ??
            TranslationService.cachedTranslation(r.description, locale),
        categoryLabel: localizedCategory(context, r.offerCategory),
        skillLabel:
            r.subcategory.isEmpty ? '' : localizedSkill(context, r.subcategory),
      );
      final dist = _distanceKm(r);
      // Without a profile location a radius cannot be applied;
      // show everything (with a prompt to set the city) instead of
      // filtering the whole feed out.
      final matchesRadius = _radiusKm == null ||
          !_hasProfileLocation ||
          (dist != null && dist <= _radiusKm!);
      final matchesCommunity =
          !_myCommunitiesOnly || _myCommunityIds.contains(r.communityId);
      if (!matchesKind ||
          !matchesQuery ||
          !matchesRadius ||
          !matchesCommunity) {
        return false;
      }
      if (kIsWeb) {
        _topicCounts.update(r.offerCategory, (n) => n + 1, ifAbsent: () => 1);
      }
      return matchesCategory;
    }).toList();
    // Precompute match scores once (was O(n^2 log n): the sort
    // comparator rescanned all requests per comparison).
    final ownRequestCategories = {
      for (final o in _openRequests)
        if (o.ownerId == _uid && !o.isOffer) o.offerCategory,
    };
    int matchScore(RequestModel r) {
      if (r.ownerId == _uid) return 0;
      if (!r.isOffer && skillsCoverCategory(_profile.skills, r.offerCategory)) {
        return 1;
      }
      if (r.isOffer && ownRequestCategories.contains(r.offerCategory)) {
        return 1;
      }
      return 0;
    }

    final personal = kIsWeb && _sort == 'personal';
    _ranks = {};
    if (personal) {
      final ranking = FeedPersonalization(
          uid: _uid,
          skills: _profile.skills,
          interests: _interests,
          openRequests: _openRequests);
      _ranks = {for (final r in list) r.id: ranking.rank(r, _distanceKm(r))};
    }
    final scores = {
      for (final r in list)
        r.id: personal
            ? _ranks[r.id]!.score
            : !kIsWeb
                ? matchScore(r)
                : 0
    };
    list.sort((a, b) => compareListings(
          a,
          b,
          _sort,
          distanceKm: _distanceKm,
          matchScore: (r) => scores[r.id] ?? 0,
        ));
    // Keep the two example card formats together in the unfiltered demo.
    if (kIsWeb &&
        DemoStore.instance.demoMode &&
        !_filtersActive &&
        _sort == 'featured' &&
        list.isNotEmpty) {
      final grocery = list.indexWhere(isGrocerySample);
      if (grocery > 0) list.insert(0, list.removeAt(grocery));
      final bike = list.indexWhere((r) => r.id == 'demo-2');
      if (bike > 1) list.insert(1, list.removeAt(bike));
    }
    _filteredCache = list;
    _filteredCacheKey = cacheKey;
    return list;
  }

  bool get _hasProfileLocation =>
      hasAreaCoordinates(_profile.latitude, _profile.longitude);

  double? _distanceKm(RequestModel r) =>
      areaDistanceKm(_profile.latitude, _profile.longitude, r);

  String? _matchLabel(RequestModel r) {
    if (r.ownerId == _uid) return null;
    final l10n = AppLocalizations.of(context)!;
    if (kIsWeb) {
      return switch (_ranks[r.id]?.reason) {
        FeedReason.skill => l10n.matchesYourSkills,
        FeedReason.request => l10n.matchesYourRequest,
        FeedReason.interest =>
          '${l10n.feedTopicMatch} · ${localizedCategory(context, r.offerCategory)}',
        FeedReason.nearby => l10n.feedNearbyMatch,
        null => null,
      };
    }
    if (!r.isOffer && skillsCoverCategory(_profile.skills, r.offerCategory)) {
      return l10n.matchesYourSkills;
    }
    if (r.isOffer &&
        _openRequests.any((o) =>
            o.ownerId == _uid &&
            !o.isOffer &&
            o.offerCategory == r.offerCategory)) {
      return l10n.matchesYourRequest;
    }
    return null;
  }

  Future<void> _interest(RequestModel request) => showInterestFlow(
        context,
        ref,
        request,
        uid: _uid,
        actorName: _profile.name.isNotEmpty
            ? _profile.name
            : (currentFirebaseUser()?.displayName ?? ''),
      );

  void _showConnections(String bucket, {ApplicationModel? focus}) {
    if (!mounted) return;
    final changed = _focusedConnection != focus?.id;
    setState(() {
      _clearConnectionSearch();
      _tab = 2;
      _visitedTabs.add(2);
      _connFilter = bucket;
      _connFilterTouched = true;
      _connVisibleCount = PageSizes.connectionsReveal;
      _connAutoLoadsUsed = 0;
      _focusedConnection = focus?.id;
      if (focus != null) {
        _expandedConnGroups.add(focus.requestId);
        _applications.removeWhere((a) => a.id == focus.id);
        _applications.insert(0, focus);
      }
    });
    if (changed) _subscribeApplications();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _connScroll.hasClients) _connScroll.jumpTo(0);
    });
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NotificationsScreen(
          onFocusConnection: (app) =>
              _showConnections(_connectionBucket(app), focus: app),
          onOpenConnections: _showConnections,
        ),
      ),
    );
  }

  Future<void> _showAddDialog({bool offer = false}) async {
    await showNewListing(context, startWithOffer: offer);
  }

  Future<void> _openDetail(RequestModel r) async {
    // Detail pops with the listing the user wants to help with,
    // which may be a "similar listing" rather than [r] itself.
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RequestDetailScreen(request: r)),
    );
  }

  String? _openingConnection;

  Future<void> _openConnection(String id, {ApplicationModel? chat}) async {
    if (_openingConnection != null) return;
    final uid = _uid;
    final tab = _tab;
    bool current() =>
        mounted &&
        _tab == tab &&
        uid == _uid &&
        ModalRoute.of(context)?.isCurrent == true;
    final t = AppLocalizations.of(context)!;
    final blocked = DemoStore.instance.isBlocked;
    setState(() => _openingConnection = chat?.id ?? id);
    var reason = chat == null ? t.linkListingMissing : t.linkChatMissing;
    try {
      // Recheck the selected records only. A paginated row can be missing
      // or retained from before membership or archive visibility changed.
      final (listing, app) = await (
        ref.read(requestRepositoryProvider).getRequest(id),
        chat == null
            ? Future<ApplicationModel?>.value()
            : ref
                .read(applicationRepositoryProvider)
                .getApplication(chat.id, uid)
      ).wait.timeout(const Duration(seconds: 8));
      if (!current()) return;
      if (listing == null || listing.id != id || DeletedListings.contains(id)) {
        reason = t.linkListingMissing;
      } else if (blocked(listing.ownerId)) {
        reason = t.listingLinkBlocked;
      } else if (chat == null) {
        unawaited(_openDetail(listing));
        return;
      } else if (app != null &&
          app.id == chat.id &&
          app.applicantId == chat.applicantId &&
          app.ownerId == chat.ownerId) {
        final target = connectionTarget(listing, app, uid, blocked);
        if (target == InboxTarget.group) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => GroupChatScreen(request: listing)));
          return;
        }
        if (target == InboxTarget.chat) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ChatScreen(request: listing, application: app)));
          return;
        }
      }
    } on TimeoutException {
      reason = t.actionFailedRetry;
    } catch (_) {
      // Keep the connection list and its scroll position intact.
    } finally {
      if (mounted) setState(() => _openingConnection = null);
    }
    if (!current()) return;
    final result = await showLinkFailure(context, reason);
    if (result == LinkAction.retry && current()) {
      await _openConnection(id, chat: chat);
    }
  }

  Future<void> _logout() async {
    _sessionEnded = true; // intentional sign-out, not a revoked session
    final store = DemoStore.instance;
    final authRepo = store.demoMode ? null : ref.read(authRepositoryProvider);
    if (store.demoMode) {
      store.setDemoMode(false);
      ref.read(demoModeProvider.notifier).state = false;
    }
    if (!mounted) return;
    // Leave Home first so its Firestore listeners are disposed before
    // auth is revoked; otherwise sign-out surfaces permission-denied
    // stream errors from queries that were valid a moment earlier.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
    try {
      await authRepo?.logout();
    } catch (_) {}
  }

  bool get _desktop =>
      kIsWeb &&
      MediaQuery.sizeOf(context).width >= 1100 &&
      MediaQuery.textScalerOf(context).scale(1) <= 1.25;

  Widget _topBar() => ElverTopBar(
        onDemo: DemoStore.instance.demoMode
            ? () {
                setState(() {
                  _tab = 3;
                  _visitedTabs.add(3);
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final target = _demoCardKey.currentContext;
                  if (mounted && target != null) {
                    Scrollable.ensureVisible(target, alignment: .35);
                  }
                });
              }
            : null,
        city: _profile.city.isEmpty ? _profile.locationLabel : _profile.city,
        unread: _unread,
        notifications: _openNotifications,
        location: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ProfileEditScreen()))
            .then((_) => _loadProfile()),
      );

  void _selectTab(int index) {
    if (_tab != index) {
      _searchFocus.unfocus();
      _mapSearchFocus.unfocus();
    }
    if (_tab == 0 && index == 0 && _feedScroll.hasClients) {
      _feedScroll.animateTo(0,
          duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
    }
    setState(() {
      _tab = index;
      _visitedTabs.add(index);
    });
  }

  void _openEvents() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EventsScreen(uid: _uid, city: _profile.city)));

  Future<void> _openWeek(
      {bool eindhoven = false, bool personal = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => WeeklyScreen(
            city: eindhoven ? 'Eindhoven' : _profile.city,
            country: eindhoven ? 'NL' : _profile.countryCode,
            initialTopics: _interests,
            personal: personal,
            onTopics: (topics) {
              if (mounted) _selectOrder(_sort, topics: topics, scroll: false);
            },
            uid: _uid)));
    if (mounted) setState(() {});
  }

  Widget? _arrivalEntry() {
    if (_profile.city.trim().isEmpty) return null;
    final t = AppLocalizations.of(context)!;
    final digest = _interests.isEmpty || _weeklyPrefs == null
        ? null
        : WeeklyDigest(
            posts: _allRequests,
            uid: _uid,
            city: _profile.city,
            country: _profile.countryCode,
            now: DateTime.now(),
            interests: _interests,
            seen: {
              ...?_weeklyPrefs?.getStringList(
                  weeklySeenKey(_uid, _profile.countryCode, _profile.city))
            },
            blocked: DemoStore.instance.isBlocked);
    final fresh = digest?.fresh ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ArrivalEntry(city: _profile.city, country: _profile.countryCode),
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
              color: const Color(0xffffefda),
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                  onTap: () => _openWeek(personal: fresh > 0),
                  subtitle: fresh == 0
                      ? null
                      : Text(t.weekMatches(fresh),
                          style: const TextStyle(
                              color: Color(0xff105b49),
                              fontWeight: FontWeight.w700)),
                  leading: Icon(
                      fresh > 0
                          ? Icons.auto_awesome_rounded
                          : Icons.calendar_today_outlined,
                      color: feedInk),
                  title: Text(t.weekTitle,
                      style: const TextStyle(
                          color: feedInk,
                          fontWeight: FontWeight.w800,
                          fontSize: 16)),
                  trailing:
                      const Icon(Icons.arrow_forward_rounded, color: feedInk))))
    ]);
  }

  Widget _homeLayout() {
    final feed = _buildHome();
    if (!_desktop) return feed;
    void change(VoidCallback action) {
      setState(action);
      if (_feedScroll.hasClients) _feedScroll.jumpTo(0);
    }

    return Center(
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: desktopFeedWidth),
                child: Row(children: [
                  Expanded(child: feed),
                  const SizedBox(width: 28),
                  SizedBox(
                      width: 320,
                      child: NeighbourhoodPanel(
                        counts: _topicCounts,
                        category: _category,
                        onCategory: (v) => change(() => _category = v),
                        favorites: _kindFilter == 'favorites',
                        onFavorites: () => change(() => _kindFilter =
                            _kindFilter == 'favorites' ? 'all' : 'favorites'),
                        onSaved: _openSavedSearches,
                        onCommunities: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    CommunitiesScreen(city: _profile.city))),
                        spotlight: _arrivalEntry(),
                      )),
                ]))));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = AppColors.isDark(context);
    return TabBackScope(
      tab: _tab,
      onSelectTab: _selectTab,
      child: Scaffold(
        backgroundColor: kIsWeb
            ? feedSurface(context)
            : isDark
                ? AppColors.darkBackground
                : AppColors.background,
        appBar: _desktop
            ? PreferredSize(
                preferredSize: const Size.fromHeight(74),
                child: SafeArea(
                    bottom: false,
                    child: DesktopMenu(
                        topBar: _topBar(),
                        tab: _tab,
                        unread: _totalUnread,
                        select: _selectTab,
                        create: _chooseWebListing)))
            : null,
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _tab,
            children: [
              if (_visitedTabs.contains(0))
                _homeLayout()
              else
                const SizedBox.shrink(),
              if (_visitedTabs.contains(1))
                _buildMap()
              else
                const SizedBox.shrink(),
              if (_visitedTabs.contains(2))
                _buildConnections()
              else
                const SizedBox.shrink(),
              if (_visitedTabs.contains(3))
                _buildProfile()
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
        bottomNavigationBar: _desktop
            ? null
            : kIsWeb
                ? FeedNavigation(
                    tab: _tab,
                    unread: _totalUnread,
                    select: _selectTab,
                    create: _chooseWebListing)
                : NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() {
                      _tab = i;
                      _visitedTabs.add(i);
                    }),
                    backgroundColor: AppColors.surfaceOf(context),
                    indicatorColor: AppColors.primary.withOpacity(0.16),
                    destinations: [
                      NavigationDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon:
                            Icon(Icons.home_rounded, color: AppColors.primary),
                        label: l10n.navHome,
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.map_outlined),
                        selectedIcon:
                            Icon(Icons.map_rounded, color: AppColors.primary),
                        label: l10n.navMap,
                      ),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: _totalUnread > 0,
                          label: Text('$_totalUnread'),
                          child: const Icon(Icons.handshake_outlined),
                        ),
                        selectedIcon: Badge(
                          isLabelVisible: _totalUnread > 0,
                          label: Text('$_totalUnread'),
                          child: const Icon(Icons.handshake_rounded,
                              color: AppColors.primary),
                        ),
                        label: l10n.navConnections,
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.person_outline_rounded),
                        selectedIcon: Icon(Icons.person_rounded,
                            color: AppColors.primary),
                        label: l10n.navProfile,
                      ),
                    ],
                  ),
        floatingActionButton: _tab == 0 && !kIsWeb
            ? FloatingActionButton.extended(
                elevation: 2,
                highlightElevation: 2,
                onPressed: _showAddDialog,
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: Text(l10n.addRequest),
              )
            : null,
      ),
    );
  }

  Widget _buildHome() {
    final filtered = _filteredRequests();
    _filteredCount = filtered.length;
    // Any filter/sort change restarts the incremental reveal from
    // the first page (field reset only; no setState in build).
    final signature =
        '$_kindFilter|$_category|$_query|$_radiusKm|$_sort|$_myCommunitiesOnly';
    if (signature != _feedSignature) {
      _feedSignature = signature;
      _visibleCount = _feedPageSize;
      _autoLoadsUsed = 0;
    }
    // Active filter/search/sort with too few loaded results:
    // fetch older cursor pages (bounded) so an older match is
    // found instead of the feed looking empty. Manual show-more
    // continues past the bound.
    if (shouldAutoLoadMore(
      filtersActive: _filtersActive,
      resultCount: filtered.length,
      revealWindow: _feedPageSize,
      hasMore: ref.read(requestRepositoryProvider).hasMoreRequests,
      loadingMore: _loadingMoreFeed || _pageFailed,
      autoLoadsUsed: _autoLoadsUsed,
    )) {
      _autoLoadsUsed++;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMoreFeed());
    }
    final confirmed = ref.read(requestRepositoryProvider).feedConfirmed;
    final visibleCount =
        _visibleCount < filtered.length ? _visibleCount : filtered.length;
    final width = MediaQuery.sizeOf(context).width;
    final wide = kIsWeb && width >= 940;
    final spotlight = kIsWeb &&
            !_desktop &&
            !_filtersActive &&
            !_webFiltersOpen &&
            !_loading &&
            !_feedError
        ? _arrivalEntry()
        : null;
    final inset = _desktop
        ? 0.0
        : kIsWeb
            ? ((width - 940) / 2).clamp(13.0, double.infinity)
            : 20.0;
    final l10n = AppLocalizations.of(context)!;
    return RefreshIndicator(
      onRefresh: () async {
        // Real refresh: re-subscribe the feed + applications
        // streams (fresh server read) and reload the profile,
        // instead of only repainting local state.
        _retryFeed();
        _retryApplications();
        if (DemoStore.instance.demoMode) {
          setState(() => _profile = DemoStore.instance.demoUser());
        } else {
          await _loadProfile();
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
      },
      color: AppColors.primary,
      child: CustomScrollView(
        controller: _feedScroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (kIsWeb) ...[
            if (!_desktop)
              SliverPersistentHeader(
                pinned: true,
                delegate: _StickySearchDelegate(
                  extent: 56,
                  background: feedSurface(context),
                  child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: _topBar()),
                ),
              ),
            SliverToBoxAdapter(
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 940),
                        child: const FeedHero()))),
          ] else
            // Collapsing hero: full banner at the top, shrinks to a
            // compact logo + bell + avatar bar while browsing.
            SliverAppBar(
              pinned: true,
              expandedHeight: _headerHeight(context),
              toolbarHeight: 64,
              automaticallyImplyLeading: false,
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              flexibleSpace: _buildHeader(),
            ),
          // Search + kind filter stay pinned under the compact bar.
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickySearchDelegate(
              extent: (wide
                      ? 74.0
                      : kIsWeb
                          ? 114.0
                          : 132.0) +
                  ((MediaQuery.textScalerOf(context).scale(1) - 1) * 44)
                      .clamp(0.0, 26.0)
                      .ceilToDouble(),
              background: kIsWeb
                  ? feedSurface(context)
                  : AppColors.isDark(context)
                      ? AppColors.darkBackground
                      : AppColors.background,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    inset, kIsWeb ? 5 : 10, inset, kIsWeb ? 2 : 8),
                child: wide
                    ? Row(children: [
                        Expanded(child: _buildSearchField()),
                        const SizedBox(width: 20),
                        Expanded(child: _buildKindFilter()),
                      ])
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildSearchField(),
                          SizedBox(height: kIsWeb ? 3 : 8),
                          _buildKindFilter(),
                        ],
                      ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 6, inset, kIsWeb ? 24 : 100),
            sliver: SliverList.list(
              children: [
                _buildVerifyBanner(),
                if (!_loading &&
                    !_feedError &&
                    (!confirmed ||
                        _alertsFailed ||
                        _waitingSearch != null ||
                        _moreAlertIds.isNotEmpty))
                  _feedNotice(l10n, confirmed),
                if (!kIsWeb) _buildDemoBanner(),
                _buildInstallHint(),
                _buildRecentSearches(),
                if (kIsWeb && _webFiltersOpen) _webTools(l10n, wide),
                if (!kIsWeb || _webFiltersOpen) ...[
                  const SizedBox(height: 12),
                  _buildCategoryChips(),
                  const SizedBox(height: 10),
                  _buildNearbyToggle(),
                  const SizedBox(height: 8),
                  _buildCommunitiesRow(),
                ],
                if (_filtersActive &&
                    (!kIsWeb ||
                        _webFiltersOpen ||
                        _category != "all" ||
                        _radiusKm != null ||
                        _myCommunitiesOnly ||
                        _kindFilter == "favorites")) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (kIsWeb && !_webFiltersOpen)
                        ..._activeFilterChips(l10n),
                      TextButton.icon(
                        onPressed: _clearAllFilters,
                        icon:
                            const Icon(Icons.filter_alt_off_rounded, size: 17),
                        label:
                            Text(AppLocalizations.of(context)!.clearAllFilters),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          textStyle: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
                if (!kIsWeb) const SizedBox(height: 10),
                _buildSectionTitle(filtered.length),
                const SizedBox(height: 6),
                if (visibleCount < 2 && spotlight != null) spotlight,
                if (_loading)
                  ...List.generate(3, (_) => const ShimmerCard())
                else if (_feedError && _allRequests.isEmpty)
                  ErrorState(onRetry: _retryFeed)
                else if (filtered.isEmpty &&
                    confirmed &&
                    !_loadingMoreFeed &&
                    !_pageFailed &&
                    _waitingSearch == null &&
                    !ref.read(requestRepositoryProvider).hasMoreRequests)
                  _buildEmptyState()
                else ...[
                  for (int i = 0; i < visibleCount; i++) ...[
                    _animatedCard(i, filtered[i]),
                    if (i == 1 && spotlight != null) spotlight,
                  ],
                ],
                if (_pageFailed && confirmed && _waitingSearch == null)
                  Semantics(
                      liveRegion: true,
                      child: Text(l10n.feedOlderFailed,
                          textAlign: TextAlign.center)),
                if (!_loading &&
                    !_feedError &&
                    (visibleCount < filtered.length ||
                        ref.read(requestRepositoryProvider).hasMoreRequests ||
                        _loadingMoreFeed ||
                        (_pageFailed && confirmed)))
                  Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: OutlinedButton.icon(
                          onPressed: _loadingMoreFeed
                              ? null
                              : () {
                                  if (visibleCount < filtered.length &&
                                      !_pageFailed) {
                                    setState(
                                        () => _visibleCount += _feedPageSize);
                                  } else {
                                    _loadMoreFeed();
                                  }
                                },
                          icon: _loadingMoreFeed
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : Icon(_pageFailed
                                  ? Icons.refresh_rounded
                                  : Icons.expand_more_rounded),
                          label: Text(
                              _loadingMoreFeed
                                  ? l10n.feedLoadingOlder
                                  : _pageFailed
                                      ? l10n.commonRetry
                                      : visibleCount < filtered.length
                                          ? l10n.feedShowMore(
                                              (filtered.length - visibleCount)
                                                  .clamp(1, _feedPageSize)
                                                  .toInt())
                                          : l10n.arrivalMore,
                              textAlign: TextAlign.center))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bellButton(double size) {
    return Semantics(
      button: true,
      label: _unread > 0
          ? '${AppLocalizations.of(context)!.notifications} ($_unread)'
          : AppLocalizations.of(context)!.notifications,
      child: GestureDetector(
        onTap: _openNotifications,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withOpacity(0.3)),
              ),
              child:
                  const Icon(Icons.notifications_rounded, color: Colors.white),
            ),
            if (_unread > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const BoxDecoration(
                    color: AppColors.badgeRed,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$_unread',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _avatarButton(double size) {
    return Semantics(
      button: true,
      label: AppLocalizations.of(context)!.navProfile,
      child: GestureDetector(
        onTap: () => setState(() {
          _tab = 3;
          _visitedTabs.add(3);
        }),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [
              AppColors.amber,
              Color(0xFFE76F2E),
            ]),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            _profile.name.isNotEmpty ? _profile.name.substring(0, 1) : 'E',
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  /// Collapsing hero (SliverAppBar flexibleSpace): full banner at
  /// the top of the feed; as the user scrolls it shrinks smoothly
  /// to a compact bar with logo + bell + avatar. Greeting and the
  /// stats chips exist only in the expanded state.
  double _headerHeight(BuildContext context) =>
      (MediaQuery.sizeOf(context).width < 480 ? 240.0 : 204.0) +
      ((MediaQuery.textScalerOf(context).scale(1) - 1) * 90).clamp(0.0, 40.0);

  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final expanded = _headerHeight(context);
        const collapsed = 64.0;
        final t = ((expanded - constraints.maxHeight) / (expanded - collapsed))
            .clamp(0.0, 1.0);
        final heroOpacity = (1 - t * 1.6).clamp(0.0, 1.0);
        return ClipRRect(
          borderRadius:
              BorderRadius.vertical(bottom: Radius.circular(28 - 12 * t)),
          child: Container(
            width: double.infinity,
            decoration: const BoxDecoration(gradient: AppColors.heroGradient),
            child: Stack(
              children: [
                const Positioned.fill(child: DecorativePattern(opacity: 0.10)),
                // Fixed expanded height, clipped while collapsing
                // (no overflow as the bar shrinks).
                OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: expanded,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: const Color(0xFF07231F),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                    color: Colors.white.withOpacity(0.25)),
                              ),
                              child: const Center(child: BrandMark(size: 27)),
                            ),
                            const SizedBox(width: 9),
                            const Text(
                              'Elver',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: AppColors.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const Spacer(),
                            // Compact-bar actions fade in as the hero
                            // collapses (expanded ones sit in the
                            // greeting row below).
                            IgnorePointer(
                              ignoring: t < 0.5,
                              child: Opacity(
                                opacity: t,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _bellButton(38),
                                    const SizedBox(width: 8),
                                    _avatarButton(38),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        // Greeting + stats: expanded only, fade and
                        // slide away while collapsing.
                        IgnorePointer(
                          ignoring: t > 0.5,
                          child: Opacity(
                            opacity: heroOpacity,
                            child: Transform.translate(
                              offset: Offset(0, -14 * t),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                                AppLocalizations.of(context)!
                                                    .greeting,
                                                style: const TextStyle(
                                                    color: Colors.white70,
                                                    fontSize: 14)),
                                            const SizedBox(height: 4),
                                            Text(
                                              AppLocalizations.of(context)!
                                                  .greetingQuestion,
                                              style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                          ],
                                        ),
                                      ),
                                      _bellButton(44),
                                      const SizedBox(width: 10),
                                      _avatarButton(44),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      _statPill(
                                        Icons.volunteer_activism_rounded,
                                        _radiusKm == null
                                            ? AppLocalizations.of(context)!
                                                .openRequestsCount(
                                                    _filteredRequests().length)
                                            : AppLocalizations.of(context)!
                                                .listingsWithinKm(
                                                    _filteredRequests().length,
                                                    _radiusKm!),
                                      ),
                                      const SizedBox(width: 10),
                                      Semantics(
                                        button: true,
                                        label:
                                            '${_myApplications.length} ${AppLocalizations.of(context)!.statInterests}',
                                        child: GestureDetector(
                                          onTap: () => setState(() {
                                            _tab = 2;
                                            _visitedTabs.add(2);
                                          }),
                                          child: _statPill(
                                              Icons.favorite_rounded,
                                              '${_myApplications.length} ${AppLocalizations.of(context)!.statInterests}'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _chooseWebListing() async {
    final t = AppLocalizations.of(context)!;
    final offer = await showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (ctx) => SafeArea(
            child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final option in [
                    (false, t.webAsk, Icons.front_hand_rounded),
                    (true, t.webOffer, Icons.volunteer_activism_rounded)
                  ])
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: ListTile(
                            tileColor: AppColors.softOf(ctx),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                            leading: Icon(option.$3,
                                color: AppColors.primaryOf(ctx)),
                            title: Text(option.$2,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => Navigator.pop(ctx, option.$1))),
                ]))));
    if (offer != null && mounted) await _showAddDialog(offer: offer);
  }

  void _webFilterToggle() {
    final opening = !_webFiltersOpen;
    setState(() => _webFiltersOpen = opening);
    if (opening && _feedScroll.hasClients && _feedScroll.offset > 0) {
      _feedScroll.jumpTo(0);
    }
  }

  Widget _webTools(AppLocalizations t, bool wide) {
    final canSave = _query.isNotEmpty ||
        _category != 'all' ||
        (_kindFilter != 'all' && _kindFilter != 'favorites') ||
        _radiusKm != null;
    return Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilterChip(
              label: Text(t.favorites),
              avatar: const Icon(Icons.favorite_border_rounded, size: 17),
              selected: _kindFilter == 'favorites',
              onSelected: (v) =>
                  setState(() => _kindFilter = v ? 'favorites' : 'all')),
          TextButton.icon(
              onPressed: _openSavedSearches,
              icon: const Icon(Icons.bookmarks_outlined, size: 18),
              label: Text(t.savedSearches)),
          TextButton.icon(
              onPressed: canSave ? _saveCurrentSearch : null,
              icon: const Icon(Icons.bookmark_add_outlined, size: 18),
              label: Text(t.saveSearch)),
        ]);
  }

  Widget _plainHeader(String title, String subtitle) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: Stack(
          children: [
            const Positioned.fill(child: DecorativePattern(opacity: 0.10)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(subtitle,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statPill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.16),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(int count) {
    final text = AppColors.textOf(context);
    final l10n = AppLocalizations.of(context)!;
    final sortOptions = <(String, String, IconData)>[
      if (kIsWeb && DemoStore.instance.demoMode)
        ('featured', l10n.feedFeatured, Icons.star_outline_rounded),
      if (kIsWeb) ('personal', l10n.feedPersonal, Icons.auto_awesome_rounded),
      ('new', l10n.sortNewest, Icons.new_releases_outlined),
      ('soon', l10n.sortEndingSoon, Icons.hourglass_bottom_rounded),
      ('distance', l10n.sortDistance, Icons.near_me_outlined),
    ];
    final currentSort = sortOptions.firstWhere((o) => o.$1 == _sort,
        orElse: () => sortOptions.first);
    return Row(
      children: [
        if (kIsWeb)
          Expanded(
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _chooseInterests,
                    style: TextButton.styleFrom(
                        foregroundColor: feedForeground(context),
                        padding: const EdgeInsets.symmetric(horizontal: 6)),
                    icon: const Icon(Icons.auto_awesome_rounded,
                        color: feedOrange, size: 17),
                    label: Text(
                        _interests.isEmpty
                            ? l10n.feedInterests
                            : '${l10n.feedInterests} (${_interests.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                  )))
        else
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    l10n.activeRequests,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700, color: text),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryOf(context)),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: l10n.sortTooltip,
          initialValue: _sort,
          onSelected: (v) => _selectOrder(v),
          itemBuilder: (_) => [
            for (final o in sortOptions)
              PopupMenuItem(
                value: o.$1,
                child: Row(
                  children: [
                    Icon(o.$3,
                        size: 18,
                        color: o.$1 == _sort
                            ? AppColors.primary
                            : AppColors.mutedOf(context)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(o.$2)),
                    if (o.$1 == _sort)
                      const Icon(Icons.check_rounded,
                          size: 18, color: AppColors.primary),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.softOf(context),
              borderRadius: BorderRadius.circular(AppRadius.pill),
              border: Border.all(color: AppColors.borderOf(context)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort_rounded,
                    size: 15, color: AppColors.mutedOf(context)),
                const SizedBox(width: 5),
                Text(
                  currentSort.$2,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textOf(context)),
                ),
                const SizedBox(width: 2),
                Icon(Icons.arrow_drop_down_rounded,
                    size: 17, color: AppColors.mutedOf(context)),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (!kIsWeb && DemoStore.instance.demoMode)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF3E0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              AppLocalizations.of(context)!.demoMode,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.amberText),
            ),
          ),
      ],
    );
  }

  Widget _buildRecentSearches() {
    if (!_searchFocus.hasFocus ||
        _query.isNotEmpty ||
        _recentSearches.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 16, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.recentSearches,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: muted),
                ),
              ),
              TextButton(
                onPressed: _clearRecentSearches,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  textStyle: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                child: Text(l10n.clearRecentSearches),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in _recentSearches)
                InputChip(
                  avatar: Icon(Icons.history_rounded, size: 15, color: muted),
                  label: Text(query),
                  onPressed: () => _applyRecentSearch(query),
                  onDeleted: () => _removeRecentSearch(query),
                  deleteIconColor: muted,
                  backgroundColor: AppColors.softOf(context),
                  side: BorderSide(color: AppColors.borderOf(context)),
                  labelStyle: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textOf(context)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField({bool onMap = false}) {
    final muted = AppColors.mutedOf(context);
    final l10n = AppLocalizations.of(context)!;
    final canSave = _query.isNotEmpty ||
        _category != 'all' ||
        (_kindFilter != 'all' && _kindFilter != 'favorites') ||
        _radiusKm != null;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchController,
            focusNode: onMap ? _mapSearchFocus : _searchFocus,
            textInputAction: TextInputAction.search,
            onSubmitted: _commitRecentSearch,
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 250), () {
                if (!mounted) return;
                setState(() => _query = v.trim().toLowerCase());
              });
            },
            decoration: InputDecoration(
              hintText: onMap
                  ? l10n.mapSearch
                  : kIsWeb
                      ? l10n.feedSearch
                      : l10n.searchRequestsHint,
              filled: kIsWeb ? true : null,
              fillColor: kIsWeb
                  ? (AppColors.isDark(context)
                      ? AppColors.darkSurface
                      : const Color(0xfff0ebe4))
                  : null,
              enabledBorder: kIsWeb
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: BorderSide.none)
                  : null,
              hintStyle: TextStyle(color: muted),
              prefixIcon: Icon(Icons.search_rounded, color: muted),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: l10n.clearSearch,
                      icon: Icon(Icons.close_rounded, color: muted),
                      onPressed: () {
                        _debounce?.cancel();
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
            ),
          ),
        ),
        if (onMap) ...[
          const SizedBox(width: 8),
          IconButton(
              tooltip: l10n.webFilters,
              onPressed: _mapFilters,
              style: IconButton.styleFrom(
                  backgroundColor:
                      _filtersActive ? feedInk : AppColors.softOf(context),
                  minimumSize: const Size.square(46),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13))),
              icon: CustomPaint(
                  size: const Size.square(24),
                  painter: FeedFilterIcon(_filtersActive
                      ? Colors.white
                      : feedForeground(context)))),
        ] else if (kIsWeb) ...[
          const SizedBox(width: 8),
          IconButton(
              tooltip: l10n.eventsTitle,
              onPressed: _openEvents,
              style: IconButton.styleFrom(
                  backgroundColor: const Color(0xffffe7cd),
                  foregroundColor: feedInk,
                  minimumSize: const Size.square(46),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13))),
              icon: const Icon(Icons.calendar_month_rounded)),
          const SizedBox(width: 6),
          Tooltip(
            message: l10n.webFilters,
            child: Semantics(
              button: true,
              expanded: _webFiltersOpen,
              child: Material(
                color: _webFiltersOpen
                    ? AppColors.primary
                    : AppColors.isDark(context)
                        ? AppColors.darkSurface
                        : const Color(0xfff0ebe4),
                borderRadius: BorderRadius.circular(13),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _webFilterToggle,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: CustomPaint(
                      size: const Size.square(24),
                      painter: FeedFilterIcon(_webFiltersOpen
                          ? Colors.white
                          : feedForeground(context)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ] else ...[
          IconButton(
            tooltip: l10n.saveSearch,
            icon: Icon(Icons.bookmark_add_outlined,
                color: canSave ? AppColors.primary : muted),
            onPressed: canSave ? _saveCurrentSearch : null,
          ),
          IconButton(
            tooltip: l10n.savedSearches,
            icon: Icon(Icons.bookmarks_outlined, color: muted),
            onPressed: _openSavedSearches,
          ),
        ],
      ],
    );
  }

  /// iOS Safari has no install prompt API: a dismissible hint
  /// opens the Add-to-Home-Screen instruction sheet.
  Widget _buildInstallHint() {
    if (!kIsWeb ||
        !isIosSafari ||
        isStandalonePwa ||
        DemoStore.instance.installHintDismissed) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.softOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderOf(context)),
      ),
      child: Row(
        children: [
          const Icon(Icons.install_mobile_rounded,
              color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              l10n.installHintBody,
              style:
                  TextStyle(fontSize: 12.5, color: AppColors.textOf(context)),
            ),
          ),
          TextButton(
            onPressed: () => showInstallSheet(context),
            child: Text(l10n.installNow),
          ),
          IconButton(
            tooltip: l10n.installDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () =>
                setState(() => DemoStore.instance.setInstallHintDismissed()),
          ),
        ],
      ),
    );
  }

  Widget _buildKindFilter() {
    if (kIsWeb) {
      return FeedTabs(
          selected: _kindFilter,
          onSelect: (v) {
            setState(() => _kindFilter = v);
            if (_feedScroll.hasClients && _feedScroll.offset > 265) {
              _feedScroll.jumpTo(0);
            }
          });
    }
    final l10n = AppLocalizations.of(context)!;
    final options = <(String, String, IconData)>[
      ('all', l10n.categoryAll, Icons.grid_view_rounded),
      ('request', l10n.filterRequests, Icons.front_hand_rounded),
      ('offer', l10n.filterOffers, Icons.volunteer_activism_rounded),
      ('favorites', l10n.favorites, Icons.favorite_rounded),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.softOf(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: options.map((o) {
          final selected = _kindFilter == o.$1;
          return Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              label: o.$2,
              child: GestureDetector(
                onTap: () => setState(() => _kindFilter = o.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.surfaceOf(context)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.08),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (!kIsWeb ||
                          MediaQuery.sizeOf(context).width >= 380) ...[
                        Icon(o.$3,
                            size: 16,
                            color: selected
                                ? AppColors.primary
                                : AppColors.mutedOf(context)),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                          child: Text(
                        o.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? AppColors.primaryOf(context)
                              : AppColors.mutedOf(context),
                        ),
                      )),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCategoryChips() {
    final cats = ['all', ...kCategories];
    final surface = AppColors.surfaceOf(context);
    final text = AppColors.textOf(context);
    final border = AppColors.borderOf(context);
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final c = cats[i];
          final selected = _category == c;
          return Semantics(
            button: true,
            selected: selected,
            label: localizedCategory(context, c),
            child: GestureDetector(
              onTap: () => setState(() => _category = c),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                constraints: const BoxConstraints(minHeight: 44),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primary : surface,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  border:
                      Border.all(color: selected ? AppColors.primary : border),
                ),
                child: Row(
                  children: [
                    if (c != 'all') ...[
                      Icon(categoryStyle(c).icon,
                          size: 16,
                          color:
                              selected ? Colors.white : categoryStyle(c).color),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      localizedCategory(context, c),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : text,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildNearbyToggle() {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    final loc =
        _profile.city.isNotEmpty ? _profile.city : _profile.locationLabel;
    Widget chip(String label, int? value) {
      final selected = _radiusKm == value;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) {
            if (value != null && !_hasProfileLocation) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content:
                      Text(AppLocalizations.of(context)!.radiusNeedsLocation)));
            }
            setState(() => _radiusKm = value);
          },
          selectedColor: AppColors.primary.withOpacity(0.16),
          checkmarkColor: AppColors.primaryOf(context),
          labelStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected ? AppColors.primaryOf(context) : muted,
          ),
          backgroundColor: AppColors.softOf(context),
          side: BorderSide(color: AppColors.borderOf(context)),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Icon(Icons.near_me_outlined, size: 15, color: muted),
          const SizedBox(width: 5),
          Text(
            loc.isEmpty ? l10n.radiusAll : l10n.nearMe(loc),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: muted),
          ),
          const SizedBox(width: 10),
          chip(l10n.radiusAll, null),
          chip(l10n.radiusKm(5), 5),
          chip(l10n.radiusKm(25), 25),
          chip(l10n.radiusKm(50), 50),
          chip(l10n.radiusKm(100), 100),
          if (!_hasProfileLocation)
            TextButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(
                      builder: (_) => const ProfileEditScreen()))
                  .then((_) => _loadProfile()),
              icon: const Icon(Icons.my_location_rounded, size: 15),
              label: Text(l10n.setMyCity),
              style: TextButton.styleFrom(
                textStyle:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  /// "My communities" feed filter + discovery entry. The chip only
  /// filters listings posted into communities the user joined.
  Widget _buildCommunitiesRow() {
    final l10n = AppLocalizations.of(context)!;
    final muted = AppColors.mutedOf(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Icon(Icons.groups_outlined, size: 16, color: muted),
          const SizedBox(width: 5),
          FilterChip(
            label: Text(l10n.myCommunitiesFilter),
            selected: _myCommunitiesOnly,
            onSelected: (v) => setState(() => _myCommunitiesOnly = v),
            selectedColor: AppColors.primary.withOpacity(0.16),
            checkmarkColor: AppColors.primaryOf(context),
            labelStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: _myCommunitiesOnly ? AppColors.primaryOf(context) : muted,
            ),
            backgroundColor: AppColors.softOf(context),
            side: BorderSide(color: AppColors.borderOf(context)),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => CommunitiesScreen(city: _profile.city)),
            ),
            icon: const Icon(Icons.explore_outlined, size: 16),
            label: Text(l10n.communitiesTitle),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryOf(context),
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  /// Demo mode: clear sign-up call to action (demo data is sample
  /// data; connecting for real needs an account).
  final _demoCardKey = GlobalKey();
  Widget _buildDemoBanner() {
    if (!DemoStore.instance.demoMode) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: _demoCardKey,
      margin: kIsWeb
          ? const EdgeInsets.only(top: 16)
          : const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary
            .withOpacity(AppColors.isDark(context) ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withOpacity(0.35)),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final body = Text(l10n.demoBannerBody,
            style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.textOf(context)));
        final cta = FilledButton(
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const SignupScreen())),
          child: Text(l10n.demoSignUpCta),
        );
        if (kIsWeb) {
          final info =
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.explore_outlined,
                  size: 20, color: feedForeground(context)),
              const SizedBox(width: 7),
              Flexible(
                  child: Text(l10n.demoMode,
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: feedForeground(context)))),
            ]),
            const SizedBox(height: 7),
            Text(l10n.demoBannerBody,
                style: TextStyle(
                    fontSize: 14.5,
                    height: 1.4,
                    color: AppColors.textOf(context))),
          ]);
          if (constraints.maxWidth >= 620 &&
              MediaQuery.textScalerOf(context).scale(1) <= 1.15) {
            return Row(children: [
              Expanded(child: info),
              const SizedBox(width: 24),
              cta
            ]);
          }
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [info, const SizedBox(height: 12), cta]);
        }
        if (constraints.maxWidth < 620 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.15) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [body, const SizedBox(height: 10), cta],
          );
        }
        return Row(
          children: [
            Icon(Icons.explore_rounded,
                color: AppColors.primaryOf(context), size: 22),
            const SizedBox(width: 10),
            Expanded(child: body),
            const SizedBox(width: 10),
            cta,
          ],
        );
      }),
    );
  }

  Widget _buildVerifyBanner() {
    if (DemoStore.instance.demoMode || _verifyBannerDismissed) {
      return const SizedBox.shrink();
    }
    final user = currentFirebaseUser();
    if (user == null || user.emailVerified) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    // Banner background is always cream, so text stays dark in
    // both themes (theme text would be white-on-cream in dark).
    const text = Color(0xFF4E342E);
    const muted = Color(0xFF6D4C41);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFCC80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.mark_email_unread_outlined,
                  color: Color(0xFFBF360C), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(l10n.verifyEmailTitle,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: text)),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                icon: Icon(Icons.close_rounded, size: 18, color: muted),
                onPressed: () => setState(() => _verifyBannerDismissed = true),
              ),
            ],
          ),
          Text(l10n.verifyEmailBody,
              style: TextStyle(fontSize: 12.5, color: muted, height: 1.35)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                onPressed: _verifyBusy
                    ? null
                    : () async {
                        setState(() => _verifyBusy = true);
                        try {
                          await ref
                              .read(authRepositoryProvider)
                              .sendEmailVerification();
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.verifyEmailSent)));
                        } catch (_) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.verifyEmailPending)));
                        } finally {
                          if (mounted) setState(() => _verifyBusy = false);
                        }
                      },
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFBF360C),
                    foregroundColor: Colors.white),
                child: Text(l10n.verifyEmailResend),
              ),
              TextButton(
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF00594C)),
                onPressed: _verifyBusy
                    ? null
                    : () async {
                        setState(() => _verifyBusy = true);
                        var verified = false;
                        try {
                          verified = await ref
                              .read(authRepositoryProvider)
                              .reloadEmailVerified();
                        } catch (_) {}
                        if (!mounted) return;
                        setState(() => _verifyBusy = false);
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(verified
                                ? l10n.verifyEmailDone
                                : l10n.verifyEmailPending)));
                        if (verified) _loadProfile();
                      },
                child: Text(l10n.verifyEmailCheck),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _animatedCard(int index, RequestModel r) {
    return TweenAnimationBuilder<double>(
      key: ValueKey('${r.id}-$index'),
      tween: Tween(begin: 0, end: 1),
      // Cap the stagger so cards revealed by pagination do not
      // animate for seconds.
      duration: Duration(milliseconds: 320 + (index > 8 ? 8 : index) * 70),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 24 * (1 - value)),
            child: child,
          ),
        );
      },
      child: RequestCard(
        editorial: kIsWeb,
        request: r,
        matchLabel: _matchLabel(r),
        distanceLabel: _distanceKm(r) == null
            ? null
            : AppLocalizations.of(context)!.mapDistanceKm(_distanceKm(r)! < 1
                ? '<1'
                : _distanceKm(r)! < 10
                    ? _distanceKm(r)!.toStringAsFixed(1)
                    : _distanceKm(r)!.round().toString()),
        showInterestButton: r.ownerId != _uid,
        isOwn: r.ownerId == _uid,
        myStatus: _myStatusFor(r.id),
        onStatusTap: () {
          final app = _myApplicationFor(r.id);
          if (app == null) return;
          if (app.status == ApplicationStatus.chatting ||
              app.status == ApplicationStatus.active ||
              app.status == ApplicationStatus.completed) {
            _openConnection(app.requestId, chat: app);
          } else {
            _openDetail(r);
          }
        },
        isFavorite: _favorites.contains(r.id),
        onFavoriteToggle: r.ownerId == _uid
            ? null
            : () => ref
                .read(personalRepositoryProvider)
                .setFavorite(_uid, r.id, !_favorites.contains(r.id)),
        onInterest: () => _interest(r),
        onTap: () => _openDetail(r),
      ),
    );
  }

  Widget _feedNotice(AppLocalizations t, bool confirmed) {
    final retry = !confirmed || _alertsFailed || _pageFailed;
    final more = _waitingSearch == null && _moreAlertIds.isNotEmpty;
    return Semantics(
        liveRegion: true,
        child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            decoration: BoxDecoration(
                color: AppColors.surfaceOf(context),
                border: Border.all(color: AppColors.borderOf(context)),
                borderRadius: BorderRadius.circular(18)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(
                        !confirmed
                            ? Icons.cloud_off_outlined
                            : Icons.bookmark_outline_rounded,
                        color: AppColors.primaryOf(context)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(
                            !confirmed
                                ? t.feedUnconfirmed
                                : _alertsFailed
                                    ? t.feedAlertError
                                    : _pageFailed
                                        ? t.feedOlderFailed
                                        : more
                                            ? t.feedAlertMore
                                            : t.feedAlertGap,
                            style: TextStyle(
                                color: feedForeground(context), height: 1.4))),
                  ]),
                  TextButton.icon(
                      key: const ValueKey('saved-check'),
                      icon: Icon(
                          retry
                              ? Icons.refresh_rounded
                              : more
                                  ? Icons.notifications_outlined
                                  : Icons.expand_more_rounded,
                          size: 18),
                      onPressed: _loadingMoreFeed || _checkingAlerts
                          ? null
                          : () {
                              if (!confirmed) {
                                _retryFeed();
                              } else if (_alertsFailed) {
                                setState(() {
                                  _alertsFailed = false;
                                  _waitingSearch = null;
                                });
                                _checkSavedSearches();
                              } else if (more && !_pageFailed) {
                                _refreshPendingSearches();
                              } else {
                                _loadMoreFeed(search: _waitingSearch);
                              }
                            },
                      label: Text(
                          retry
                              ? t.commonRetry
                              : _loadingMoreFeed
                                  ? t.feedLoadingOlder
                                  : more
                                      ? t.feedNextMatches
                                      : t.feedContinueCheck,
                          textAlign: TextAlign.center))
                ])));
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context)!;
    final favorites = _kindFilter == 'favorites';
    return Center(
      child: EmptyState(
        icon: favorites
            ? Icons.favorite_border_rounded
            : Icons.volunteer_activism_rounded,
        title: favorites ? l10n.noFavoritesYet : l10n.noRequestsFound,
        hint: favorites ? l10n.noFavoritesHint : l10n.noRequestsHint,
        actionLabel: favorites
            ? l10n.browseListings
            : (_filtersActive ? l10n.clearAllFilters : l10n.addRequest),
        actionIcon: favorites
            ? Icons.explore_rounded
            : (_filtersActive
                ? Icons.filter_alt_off_rounded
                : Icons.add_rounded),
        onAction: favorites
            ? () => setState(() => _kindFilter = 'all')
            : (_filtersActive ? _clearAllFilters : _showAddDialog),
      ),
    );
  }

  Future<void> _mapFilters() async {
    final t = AppLocalizations.of(context)!;
    _mapSearchFocus.unfocus();
    String category = _category;
    int? radius = _radiusKm;
    bool favorites = _kindFilter == 'favorites',
        communities = _myCommunitiesOnly;
    final apply = await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        backgroundColor: feedSurface(context),
        constraints: const BoxConstraints(maxWidth: 620),
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => SafeArea(
                child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                        20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [
                            Expanded(
                                child: Text(t.webFilters,
                                    style: TextStyle(
                                        fontSize: 23,
                                        color: feedForeground(ctx),
                                        fontWeight: FontWeight.w900))),
                            CloseButton(onPressed: () => Navigator.pop(ctx))
                          ]),
                          Text(t.mapShared),
                          const SizedBox(height: 16),
                          Wrap(spacing: 6, children: [
                            for (final km in <int?>[null, 5, 25, 50, 100])
                              ChoiceChip(
                                  label: Text(km == null
                                      ? t.radiusAll
                                      : t.radiusKm(km)),
                                  selected: radius == km,
                                  onSelected: km != null && !_hasProfileLocation
                                      ? null
                                      : (_) => update(() => radius = km))
                          ]),
                          if (!_hasProfileLocation) Text(t.radiusNeedsLocation),
                          const Divider(height: 24),
                          Wrap(spacing: 6, runSpacing: 3, children: [
                            for (final cat in ['all', ...kCategories])
                              ChoiceChip(
                                  avatar: cat == 'all'
                                      ? null
                                      : Icon(categoryStyle(cat).icon, size: 16),
                                  label: Text(localizedCategory(ctx, cat)),
                                  selected: category == cat,
                                  onSelected: (_) =>
                                      update(() => category = cat))
                          ]),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(t.favorites),
                              secondary:
                                  const Icon(Icons.favorite_border_rounded),
                              value: favorites,
                              onChanged: (v) => update(() => favorites = v)),
                          SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(t.myCommunitiesFilter),
                              secondary: const Icon(Icons.groups_outlined),
                              value: communities,
                              onChanged: (v) => update(() => communities = v)),
                          FilledButton.icon(
                              icon: const Icon(Icons.map_outlined),
                              label: Text(t.mapApply),
                              onPressed: () => Navigator.pop(ctx, true))
                        ])))));
    if (!mounted || apply != true) return;
    setState(() {
      _radiusKm = radius;
      _category = category;
      _myCommunitiesOnly = communities;
      _kindFilter = favorites
          ? 'favorites'
          : _kindFilter == 'favorites'
              ? 'all'
              : _kindFilter;
    });
  }

  List<Widget> _activeFilterChips(AppLocalizations l10n) => [
        if (_category != 'all')
          InputChip(
              label: Text(localizedCategory(context, _category)),
              onDeleted: () => setState(() => _category = 'all')),
        if (_radiusKm != null)
          InputChip(
              label: Text('$_radiusKm km'),
              onDeleted: () => setState(() => _radiusKm = null)),
        if (_kindFilter == 'favorites')
          InputChip(
              label: Text(l10n.favorites),
              onDeleted: () => setState(() => _kindFilter = 'all')),
        if (_myCommunitiesOnly)
          InputChip(
              label: Text(l10n.myCommunitiesFilter),
              onDeleted: () => setState(() => _myCommunitiesOnly = false)),
      ];

  Widget _buildMap() {
    final chips = _activeFilterChips(AppLocalizations.of(context)!);
    final t = AppLocalizations.of(context)!;
    final inset = kIsWeb
        ? ((MediaQuery.sizeOf(context).width - 1220) / 2)
            .clamp(12.0, double.infinity)
        : 20.0;
    return Column(
      children: [
        if (kIsWeb)
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 10, inset, 4),
            child: Column(children: [
              Row(children: [
                if (_desktop)
                  Padding(
                      padding: const EdgeInsets.only(right: 20),
                      child: Text(t.mapExplore,
                          style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 23,
                              color: feedForeground(context)))),
                Expanded(child: _buildSearchField(onMap: true)),
                if (_filtersActive)
                  IconButton(
                      tooltip: t.clearAllFilters,
                      onPressed: _clearAllFilters,
                      icon: const Icon(Icons.filter_alt_off_rounded)),
              ]),
              if (chips.isNotEmpty)
                SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (final chip in chips)
                        Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: chip)
                    ])),
              FeedTabs(
                  selected: _kindFilter,
                  onSelect: (kind) => setState(() => _kindFilter = kind)),
            ]),
          )
        else
          _plainHeader(
            AppLocalizations.of(context)!.nearbyRequests,
            AppLocalizations.of(context)!.nearbyRequestsHint,
          ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                inset, kIsWeb ? 2 : 20, inset, kIsWeb ? 12 : 20),
            child: ListingMap(
              feedFiltered: kIsWeb,
              resetVersion: _mapResetVersion,
              filterKey: _filtersActive
                  ? (
                      _query,
                      _category,
                      _radiusKm,
                      _kindFilter,
                      _myCommunitiesOnly
                    )
                  : null,
              loadMore: ref.read(requestRepositoryProvider).hasMoreRequests
                  ? _loadMoreFeed
                  : null,
              loadingMore: _loadingMoreFeed,
              clearFeed: _filtersActive ? _clearAllFilters : null,
              // Same filtered set as the feed (kind/category/search/
              // radius/favorites), so the map never shows listings
              // the user just filtered out.
              requests: _filteredRequests(),
              onTapRequest: _openDetail,
              centerLat: _profile.latitude ?? 0,
              centerLng: _profile.longitude ?? 0,
              centerLabel: _profile.countryCode.isNotEmpty
                  ? '${_profile.city}, ${_profile.countryCode}'
                  : _profile.locationLabel,
            ),
          ),
        ),
      ],
    );
  }

  bool _visibleConnection(ApplicationModel a) =>
      visibleApplication(a, _uid, DemoStore.instance.isBlocked);

  Widget _buildConnections() {
    final l10n = AppLocalizations.of(context)!;
    final pending = _appsError ? 0 : _pendingReplies(_myOpenIds);
    // Own applications plus owner-side connections, sorted by last
    // message activity, newest first.
    final apps = _applications.where(_visibleConnection).toList()
      ..sort((a, b) {
        if ((a.id == _focusedConnection) != (b.id == _focusedConnection)) {
          return a.id == _focusedConnection ? -1 : 1;
        }
        final ka = _threadKeyFor(a);
        final kb = _threadKeyFor(b);
        final actA = connectionActivity(
            ka == null ? const [] : (_threadMessages[ka] ?? const []),
            a.createdAt);
        final actB = connectionActivity(
            kb == null ? const [] : (_threadMessages[kb] ?? const []),
            b.createdAt);
        return actB.compareTo(actA);
      });
    final counts = statusCounts(apps, _connectionBucket);
    // A just-sent interest lives in Waiting; don't open on an empty
    // Active bucket when everything is waiting.
    final effectiveFilter = (!_connFilterTouched &&
            (counts[ApplicationStatus.active] ?? 0) == 0 &&
            (counts['waiting'] ?? 0) > 0)
        ? 'waiting'
        : _connFilter;
    final query = foldForSearch(_connectionQuery.text.trim());
    final searching = query.isNotEmpty || _onlyUnreadThreads || _interestOnly;
    final filtered = apps.where((a) {
      if (_interestOnly &&
          (a.applicantId != _uid || !countsAsInterest(a.status))) {
        return false;
      }
      if (_completedOnly && a.status != ApplicationStatus.completed) {
        return false;
      }
      if (!searching) {
        return _connectionBucket(a) == effectiveFilter;
      }
      if (_onlyUnreadThreads && _threadUnread(_threadKeyFor(a)) == 0) {
        return false;
      }
      if (query.isEmpty) return true;
      final req = _requestById(a.requestId);
      _resolveApplicantName(a);
      return [
        req?.displayTitle(context),
        req?.ownerName,
        _nameCache[a.applicantId],
        _previewLine(a)
      ].any((s) => s != null && foldForSearch(s).contains(query));
    }).toList();
    final groups = groupByListing(filtered, (a) => a.requestId);
    final groupIds = groups.keys.toList();
    _connFilteredCount = groupIds.length;
    if (_connAutoLoadBucket != effectiveFilter) {
      _connAutoLoadBucket = effectiveFilter;
      _connAutoLoadsUsed = 0;
    }
    // A bucket with too few loaded groups may have older
    // connections in unfetched pages; auto-load (bounded) so the
    // bucket and its chip count are not silently truncated.
    if (shouldAutoLoadMore(
      filtersActive: _focusedConnection == null || searching,
      resultCount: groupIds.length,
      revealWindow: PageSizes.connectionsReveal,
      hasMore: ref.read(applicationRepositoryProvider).hasMoreApplications,
      loadingMore: _loadingMoreApps,
      autoLoadsUsed: _connAutoLoadsUsed,
    )) {
      _connAutoLoadsUsed++;
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadMoreApps());
    }
    final connVisible = _connVisibleCount < groupIds.length
        ? _connVisibleCount
        : groupIds.length;
    final connHasMore = connVisible < groupIds.length ||
        ref.read(applicationRepositoryProvider).hasMoreApplications;
    final inset = kIsWeb
        ? ((MediaQuery.sizeOf(context).width - 840) / 2)
            .clamp(14.0, double.infinity)
        : 20.0;

    final showReplies = _focusedConnection == null &&
        pending > 0 &&
        !searching &&
        effectiveFilter != 'finished';
    Widget repliesTile() => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PendingRepliesTile(
            partial:
                !ref.read(applicationRepositoryProvider).activityComplete ||
                    !ref.read(requestRepositoryProvider).ownComplete,
            replies: pending,
            onReplies: () => _openMyListings(pending: true)));
    Widget chip(String bucket, String label) {
      final selected = !searching && effectiveFilter == bucket;
      void choose() => setState(() {
            if (_focusedConnection != null) {
              _focusedConnection = null;
              _subscribeApplications();
            }
            _clearConnectionSearch();
            _connFilter = bucket;
            _connFilterTouched = true;
            _connVisibleCount = PageSizes.connectionsReveal;
            _connAutoLoadsUsed = 0;
          });
      if (kIsWeb) {
        return Expanded(
            child: Semantics(
                selected: selected,
                button: true,
                child: Material(
                  color: selected
                      ? const Color(0xff105b49)
                      : AppColors.isDark(context)
                          ? AppColors.darkSurface
                          : const Color(0xffebe9dc),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    onTap: choose,
                    borderRadius: BorderRadius.circular(15),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            vertical: 9, horizontal: 3),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                              loadedCount(
                                  counts[bucket] ?? 0,
                                  !_appsError &&
                                      ref
                                          .read(applicationRepositoryProvider)
                                          .activityComplete),
                              style: TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.primaryOf(context))),
                          Text(label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.textOf(context))),
                        ])),
                  ),
                )));
      }
      return ChoiceChip(
        label: Text('$label (${counts[bucket] ?? 0})'),
        selected: selected,
        onSelected: (_) => choose(),
      );
    }

    return Column(
      children: [
        if (kIsWeb &&
            MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom <
                480)
          const SizedBox.shrink()
        else if (kIsWeb)
          const ConnectionsCover()
        else
          _plainHeader(l10n.navConnections, l10n.connectionsSubtitle),
        if (kIsWeb)
          Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(children: [
                Expanded(
                    child: TextField(
                        controller: _connectionQuery,
                        onChanged: (_) => setState(() {
                              _connVisibleCount = PageSizes.connectionsReveal;
                            }),
                        decoration: InputDecoration(
                            isDense: true,
                            hintText: l10n.connectionLookup,
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _connectionQuery.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: l10n.clearSearch,
                                    icon: const Icon(Icons.close),
                                    onPressed: () =>
                                        setState(_connectionQuery.clear))))),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                    tooltip: l10n.unreadCount(_totalUnread),
                    isSelected: _onlyUnreadThreads,
                    style: _onlyUnreadThreads
                        ? IconButton.styleFrom(
                            backgroundColor: feedInk,
                            foregroundColor: Colors.white)
                        : null,
                    onPressed: () => setState(() {
                          _onlyUnreadThreads = !_onlyUnreadThreads;
                          _connVisibleCount = PageSizes.connectionsReveal;
                        }),
                    icon: Badge(
                        isLabelVisible: _totalUnread > 0,
                        label: Text('$_totalUnread'),
                        child: const Icon(Icons.mark_chat_unread_outlined)))
              ])),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, kIsWeb ? 14 : 4, inset, 4),
          // Wrap, not Row: at large text scales the three chips
          // overflow a fixed row (seen at font_scale 1.3).
          child: kIsWeb
              ? Row(children: [
                  chip(ApplicationStatus.active, l10n.connFilterActive),
                  const SizedBox(width: 8),
                  chip('waiting', l10n.connFilterWaiting),
                  const SizedBox(width: 8),
                  chip('finished', l10n.connFilterFinished),
                ])
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    chip(ApplicationStatus.active, l10n.connFilterActive),
                    chip('waiting', l10n.connFilterWaiting),
                    chip('finished', l10n.connFilterFinished),
                  ],
                ),
        ),
        if (_interestOnly)
          Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: inset),
                  child: InputChip(
                      label: Text(l10n.myInterests),
                      onDeleted: () => setState(_clearConnectionSearch)))),
        if (!_interestOnly && effectiveFilter == 'finished')
          Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilterChip(
                      label: Text(l10n.completedHelpsLabel),
                      selected: _completedOnly,
                      onSelected: (value) => setState(() {
                            _completedOnly = value;
                            _connVisibleCount = PageSizes.connectionsReveal;
                            _connAutoLoadsUsed = 0;
                          })))),
        Expanded(
          child: _appsError && apps.isEmpty
              ? ErrorState(onRetry: _retryApplications)
              : filtered.isEmpty
                  ? ListView(
                      padding:
                          EdgeInsets.symmetric(horizontal: inset, vertical: 10),
                      children: [
                          if (showReplies) repliesTile(),
                          if (connHasMore)
                            _loadingMoreApps
                                ? const LinearProgressIndicator()
                                : OutlinedButton(
                                    onPressed: _loadMoreApps,
                                    child: Text(l10n.moreActivity))
                          else if (searching || _completedOnly)
                            EmptyState(
                                icon: Icons.manage_search_rounded,
                                title: l10n.inboxEmpty,
                                hint: l10n.inboxEmptyHint,
                                actionLabel: l10n.clearSearch,
                                onAction: () =>
                                    setState(_clearConnectionSearch))
                          else
                            EmptyState(
                              icon: Icons.handshake_outlined,
                              title: apps.isEmpty
                                  ? l10n.noConnectionsYet
                                  : l10n.inboxEmpty,
                              hint: apps.isEmpty
                                  ? l10n.noConnectionsHint
                                  : l10n.inboxEmptyHint,
                              actionLabel: l10n.browseListings,
                              actionIcon: Icons.explore_rounded,
                              onAction: () => setState(() => _tab = 0),
                            ),
                        ])
                  : ListView.builder(
                      controller: _connScroll,
                      padding: EdgeInsets.fromLTRB(
                          inset, kIsWeb ? 10 : 20, inset, 20),
                      itemCount: connVisible +
                          (connHasMore ? 1 : 0) +
                          (showReplies ? 1 : 0),
                      itemBuilder: (ctx, index) {
                        if (showReplies && index == 0) return repliesTile();
                        final i = showReplies ? index - 1 : index;
                        if (i >= connVisible) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: OutlinedButton(
                              onPressed: _loadingMoreApps
                                  ? null
                                  : () {
                                      if (connVisible < groupIds.length) {
                                        setState(() => _connVisibleCount +=
                                            PageSizes.connectionsReveal);
                                      } else {
                                        _loadMoreApps();
                                      }
                                    },
                              child: _loadingMoreApps
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : Text(l10n.feedShowMore(
                                      PageSizes.connectionsReveal)),
                            ),
                          );
                        }
                        final rows = groups[groupIds[i]]!;
                        // Single person: plain card, no header.
                        if (rows.length == 1) {
                          return _connectionCard(rows.first);
                        }
                        return _connectionGroup(groupIds[i], rows);
                      },
                    ),
        ),
      ],
    );
  }

  String _connectionBucket(ApplicationModel app) =>
      connectionBucket(app.status, listing: _requestById(app.requestId));

  String _statusLabel(String status) {
    final l10n = AppLocalizations.of(context)!;
    return switch (status) {
      ApplicationStatus.pending => l10n.statusPending,
      ApplicationStatus.waitlisted => l10n.waitlisted,
      ApplicationStatus.chatting => l10n.statusChatting,
      ApplicationStatus.active => l10n.statusActive,
      'completed' => l10n.completed,
      ApplicationStatus.rejected => l10n.statusRejected,
      ApplicationStatus.notSelected => l10n.statusNotSelected,
      ApplicationStatus.withdrawn => l10n.statusWithdrawn,
      _ => status,
    };
  }

  /// Full status label for a connection row, including the
  /// reopen-requested archive state. Group headers use the same
  /// labels so summaries never show raw status strings.
  String _connStatusLabel(ApplicationModel app) {
    final l10n = AppLocalizations.of(context)!;
    if (app.status == 'completed' &&
        app.chatReopenState == ChatReopenState.requested) {
      return l10n.chatMessageAgain;
    }
    if (app.status == ApplicationStatus.removed) {
      return l10n.connStatusRemoved;
    }
    final req = _requestById(app.requestId);
    if (req != null &&
        req.isEndedGroup &&
        app.status == ApplicationStatus.active) {
      return req.isCancelled ? l10n.cancelledLabel : l10n.expired;
    }
    return _statusLabel(app.status);
  }

  /// One-line explanation of what the status means for this
  /// viewer (owner vs applicant), plus the listing's own
  /// expired/closed state when it differs.
  String _connStatusHint(ApplicationModel app, RequestModel? req) {
    final l10n = AppLocalizations.of(context)!;
    final mine = app.applicantId == _uid;
    if (req?.isCancelled == true && app.status != ApplicationStatus.completed) {
      return app.status == ApplicationStatus.active
          ? l10n.cancelledArchive
          : l10n.notifEventCancelledTitle;
    }
    if (req?.isGroup == true &&
        req?.status == 'expired' &&
        app.status == ApplicationStatus.active) {
      return l10n.expiredArchive;
    }
    final base = switch (app.status) {
      ApplicationStatus.pending =>
        mine ? l10n.connHintPendingApplicant : l10n.connHintPendingOwner,
      ApplicationStatus.chatting => l10n.connHintChatting,
      ApplicationStatus.active => l10n.connHintActive,
      ApplicationStatus.waitlisted =>
        mine ? l10n.connHintWaitlisted : l10n.connHintWaitlistedOwner,
      ApplicationStatus.rejected =>
        mine ? l10n.connHintRejected : l10n.connHintRejectedOwner,
      ApplicationStatus.notSelected => l10n.connHintNotSelected,
      ApplicationStatus.withdrawn => l10n.connHintWithdrawn,
      ApplicationStatus.removed => l10n.connHintRemoved,
      'completed' => app.chatReopenState == ChatReopenState.requested
          ? l10n.connHintReopenRequested
          : l10n.connHintCompleted,
      _ => '',
    };
    final listingNote = switch (req?.status) {
      'expired' => l10n.connHintListingExpired,
      'closed' => l10n.connHintListingClosed,
      _ => '',
    };
    if (listingNote.isEmpty || app.status == 'completed') return base;
    return base.isEmpty ? listingNote : '$base $listingNote';
  }

  /// One listing with several people: collapsible header with
  /// title, per-status counts and summed unread badge; expanded
  /// shows the person rows with their existing actions.
  Widget _connectionCover(RequestModel? req) {
    final art = CategoryArt(req?.offerCategory ?? 'other', size: 54);
    if (req == null || !req.hasPhoto) return art;
    return ListingPhoto(
        request: req, width: 54, height: 54, borderRadius: 12, fallback: art);
  }

  Widget _connectionGroup(String requestId, List<ApplicationModel> rows) {
    final req = _requestById(requestId);
    final style = categoryStyle(req?.offerCategory ?? 'other');
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    final expanded = _expandedConnGroups.contains(requestId);
    final unread =
        rows.fold<int>(0, (sum, a) => sum + _threadUnread(_threadKeyFor(a)));
    final summary = statusCounts(rows, _connStatusLabel)
        .entries
        .map((e) => '${e.value} ${e.key}')
        .join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.borderOf(context)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            onTap: () => setState(() {
              if (expanded) {
                _expandedConnGroups.remove(requestId);
              } else {
                _expandedConnGroups.add(requestId);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  if (kIsWeb)
                    _connectionCover(req)
                  else
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: style.gradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(style.icon, color: Colors.white, size: 22),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          button: true,
                          label: req?.displayTitle(context) ??
                              AppLocalizations.of(context)!.linkOpenListing,
                          child: GestureDetector(
                            onTap: () => _openConnection(requestId),
                            child: _openingConnection == requestId
                                ? const LinearProgressIndicator()
                                : Text(
                                    req?.displayTitle(context) ??
                                        AppLocalizations.of(context)!
                                            .linkOpenListing,
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: text,
                                        decoration: TextDecoration.underline,
                                        decorationColor:
                                            AppColors.borderOf(context)),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(summary,
                            style: TextStyle(fontSize: 12.5, color: muted)),
                      ],
                    ),
                  ),
                  if (unread > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.badgeRed,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('$unread',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 2),
              child: Column(
                children: [
                  for (final a in rows) _connectionCard(a, grouped: true)
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _withdraw(ApplicationModel app) async {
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
              child: Text(app.status == ApplicationStatus.active
                  ? l10n.giveUpSpot
                  : l10n.withdrawInterest)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final req = _requestById(app.requestId);
    final wasActive = app.status == ApplicationStatus.active;
    await ref
        .read(applicationRepositoryProvider)
        .setStatus(app.id, ApplicationStatus.withdrawn);
    // Retract the owner's "New interest" notice so withdraw +
    // re-interest leaves exactly one fresh notification.
    await ref
        .read(notificationRepositoryProvider)
        .removeNotification(app.ownerId, 'interest_${app.requestId}_$_uid');
    await ref.read(notificationRepositoryProvider).notify(
          recipientId: app.ownerId,
          type: NotificationType.applicantWithdrawn,
          actorId: _uid,
          actorName: _profile.name,
          listingId: app.requestId,
          listingTitle: req?.title ?? '',
          applicationId: app.id,
        );
    if (wasActive) {
      for (final w in _applications.where((a) =>
          a.requestId == app.requestId &&
          a.status == ApplicationStatus.waitlisted)) {
        await ref.read(notificationRepositoryProvider).notify(
              recipientId: w.applicantId,
              type: NotificationType.spotOpened,
              actorId: _uid,
              actorName: _profile.name,
              listingId: app.requestId,
              listingTitle: req?.title ?? '',
              applicationId: w.id,
            );
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.withdrawnSnack)));
  }

  String? _previewLine(ApplicationModel app) {
    final key = _threadKeyFor(app);
    if (key == null) return null;
    final last = lastMessageOf(_threadMessages[key] ?? const []);
    if (last == null) return null;
    final l10n = AppLocalizations.of(context)!;
    final who = last.senderId == _uid
        ? l10n.previewYou
        : (last.senderName.isNotEmpty ? last.senderName : null);
    final body = last.isPhoto
        ? l10n.photoPreview
        : last.isFile
            ? '${l10n.filePreview} ${last.fileName}'
            : last.text;
    return who == null ? body : '$who: $body';
  }

  String _relativeTime(ApplicationModel app) {
    final key = _threadKeyFor(app);
    final last =
        key == null ? null : lastMessageOf(_threadMessages[key] ?? const []);
    if (last == null) return '';
    final l10n = AppLocalizations.of(context)!;
    final (bucket, value) = relativeBucket(last.createdAt, DateTime.now());
    return switch (bucket) {
      'minutes' => l10n.timeMinutesAgo(value),
      'hours' => l10n.timeHoursAgo(value),
      'days' => l10n.timeDaysAgo(value),
      _ => l10n.timeNow,
    };
  }

  void _resolveApplicantName(ApplicationModel app) {
    if (app.applicantId == _uid || _nameCache.containsKey(app.applicantId)) {
      return;
    }
    _nameCache[app.applicantId] = '';
    if (DemoStore.instance.demoMode) {
      _nameCache[app.applicantId] = switch (app.applicantId) {
        'seed-demo-5' => 'Jonas B.',
        'seed-demo-7' => 'Ayşe K.',
        'seed-demo-8' => 'Marta V.',
        _ => '',
      };
      return;
    }
    ref.read(userRepositoryProvider).getUser(app.applicantId).then((u) {
      if (u != null && mounted) {
        setState(() => _nameCache[app.applicantId] = u.name);
      }
    }).catchError((_) {});
  }

  Widget _connectionCard(ApplicationModel app, {bool grouped = false}) {
    _resolveApplicantName(app);
    final req = _requestById(app.requestId);
    final style = categoryStyle(req?.offerCategory ?? 'other');
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final surface = AppColors.surfaceOf(context);
    late String statusLabel;
    late Color statusColor;
    switch (app.status) {
      case ApplicationStatus.pending:
        statusLabel = AppLocalizations.of(context)!.statusPending;
        statusColor = AppColors.adaptive(
            context, const Color(0xFF9C5700), const Color(0xFFFFB74D));
        break;
      case ApplicationStatus.active:
        statusLabel = AppLocalizations.of(context)!.statusActive;
        statusColor = AppColors.primaryOf(context);
        break;
      case 'completed':
        statusLabel = _connStatusLabel(app);
        statusColor = AppColors.adaptive(
            context, const Color(0xFF2E7D32), const Color(0xFFA5D6A7));
        break;
      case ApplicationStatus.rejected:
        statusLabel = AppLocalizations.of(context)!.statusRejected;
        statusColor = AppColors.adaptive(
            context, const Color(0xFFC62828), const Color(0xFFEF9A9A));
        break;
      case ApplicationStatus.waitlisted:
        statusLabel = AppLocalizations.of(context)!.waitlisted;
        statusColor = AppColors.adaptive(
            context, const Color(0xFF6A1B9A), const Color(0xFFCE93D8));
        break;
      case ApplicationStatus.chatting:
        statusLabel = AppLocalizations.of(context)!.statusChatting;
        statusColor = AppColors.adaptive(
            context, const Color(0xFF006064), const Color(0xFF4DD0E1));
        break;
      case ApplicationStatus.notSelected:
        statusLabel = AppLocalizations.of(context)!.statusNotSelected;
        statusColor = muted;
        break;
      case ApplicationStatus.removed:
        statusLabel = AppLocalizations.of(context)!.connStatusRemoved;
        statusColor = AppColors.adaptive(
            context, const Color(0xFFC62828), const Color(0xFFEF9A9A));
        break;
      case ApplicationStatus.withdrawn:
        statusLabel = AppLocalizations.of(context)!.statusWithdrawn;
        statusColor = muted;
        break;
      default:
        statusLabel = app.status;
        statusColor = muted;
    }
    if (app.status == ApplicationStatus.active &&
        req != null &&
        req.isEndedGroup) {
      statusLabel = req.isCancelled
          ? AppLocalizations.of(context)!.cancelledLabel
          : AppLocalizations.of(context)!.expired;
      statusColor = muted;
    }
    final below = kIsWeb &&
        (MediaQuery.sizeOf(context).width < 700 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.15);
    final actions = <Widget>[
      if (app.status == ApplicationStatus.chatting ||
          app.status == ApplicationStatus.active ||
          app.status == 'completed' ||
          (app.status == ApplicationStatus.waitlisted &&
              (_threadMessages[_threadKeyFor(app)]?.isNotEmpty ?? false)))
        FilledButton.tonal(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.pill)),
          ),
          onPressed: _openingConnection != null
              ? null
              : () => _openConnection(app.requestId, chat: app),
          child: _openingConnection == app.id
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text((app.status == 'completed' ||
                          (app.status == ApplicationStatus.active &&
                              req?.isEndedGroup == true)) &&
                      app.chatReopenState != ChatReopenState.open
                  ? AppLocalizations.of(context)!.chatArchiveOpen
                  : (req?.isGroup == true &&
                          app.status != ApplicationStatus.chatting &&
                          app.status != ApplicationStatus.waitlisted)
                      ? AppLocalizations.of(context)!.groupChat
                      : AppLocalizations.of(context)!.chat),
        )
      else if ((app.status == ApplicationStatus.pending ||
              app.status == ApplicationStatus.waitlisted) &&
          app.ownerId == _uid)
        FilledButton.tonal(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.pill)),
          ),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MyRequestsScreen(
                  focusListingId: app.requestId, focusApplicationId: app.id))),
          child: Text(AppLocalizations.of(context)!.reviewInterest),
        )
      else if (app.status == ApplicationStatus.pending ||
          app.status == ApplicationStatus.waitlisted)
        Chip(
          avatar: const Icon(Icons.hourglass_top_rounded, size: 15),
          label: Text(
            AppLocalizations.of(context)!.waitingForAcceptance,
            style: const TextStyle(fontSize: 12),
          ),
        ),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: app.id == _focusedConnection
            ? Border.all(color: AppColors.primaryOf(context), width: 2)
            : Border.all(color: AppColors.borderOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              if (kIsWeb)
                _connectionCover(req)
              else
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: style.gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(style.icon, color: Colors.white, size: 22),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (grouped)
                      LiveNameText(
                        uid: app.applicantId == _uid
                            ? (req?.ownerId ?? '')
                            : app.applicantId,
                        fallback: app.applicantId == _uid
                            ? (req?.ownerName ?? '')
                            : (_nameCache[app.applicantId] ?? ''),
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Semantics(
                        button: true,
                        label: req?.displayTitle(context) ??
                            AppLocalizations.of(context)!.linkOpenListing,
                        child: GestureDetector(
                          onTap: () => _openConnection(app.requestId),
                          child: _openingConnection == app.requestId
                              ? const LinearProgressIndicator()
                              : (req != null &&
                                      req.ownerId != _uid &&
                                      req.sampleCopy(context) == null &&
                                      DemoStore.instance.translateMessages)
                                  ? TranslatableText(
                                      original: req.title,
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: text,
                                          decoration: TextDecoration.underline,
                                          decorationColor:
                                              AppColors.borderOf(context)),
                                      mutedColor: muted,
                                      maxLines: 2,
                                      showLoading: false,
                                    )
                                  : Text(
                                      req?.displayTitle(context) ??
                                          AppLocalizations.of(context)!
                                              .linkOpenListing,
                                      style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: text,
                                          decoration: TextDecoration.underline,
                                          decorationColor:
                                              AppColors.borderOf(context)),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    if (kIsWeb)
                      Wrap(
                        spacing: 8,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                                color: statusColor.withOpacity(.11),
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(statusLabel,
                                style: TextStyle(
                                    color: statusColor,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12)),
                          ),
                          if (!grouped)
                            LiveNameText(
                                uid: app.applicantId == _uid
                                    ? (req?.ownerId ?? '')
                                    : app.applicantId,
                                fallback: app.applicantId == _uid
                                    ? (req?.ownerName ?? '')
                                    : (_nameCache[app.applicantId] ?? ''),
                                style: TextStyle(fontSize: 13, color: muted),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                        ],
                      )
                    else
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: statusColor.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: LiveNameText(
                              uid: app.applicantId == _uid
                                  ? (req?.ownerId ?? '')
                                  : app.applicantId,
                              fallback: app.applicantId == _uid
                                  ? (req?.ownerName ?? '')
                                  : (_nameCache[app.applicantId] ?? ''),
                              style: TextStyle(fontSize: 12, color: muted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _connStatusHint(app, req),
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    if (_previewLine(app) != null) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _previewLine(app)!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _threadUnread(_threadKeyFor(app)) > 0
                                    ? text
                                    : muted,
                                fontWeight:
                                    _threadUnread(_threadKeyFor(app)) > 0
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _relativeTime(app),
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                          if (_threadUnread(_threadKeyFor(app)) > 0) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.badgeRed,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${_threadUnread(_threadKeyFor(app))}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!below) ...actions,
            ],
          ),
          if (below || (app.applicantId == _uid && canWithdraw(app.status)))
            Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (app.applicantId == _uid &&
                      app.intro.isNotEmpty &&
                      (app.status == ApplicationStatus.pending ||
                          app.status == ApplicationStatus.waitlisted))
                    SentNoteButton(application: app),
                  if (app.applicantId == _uid && canWithdraw(app.status))
                    TextButton.icon(
                      onPressed: () => _withdraw(app),
                      icon: const Icon(Icons.undo_rounded, size: 16),
                      label: Text(app.status == ApplicationStatus.active
                          ? AppLocalizations.of(context)!.giveUpSpot
                          : AppLocalizations.of(context)!.withdrawInterest),
                    ),
                  if (below) ...actions,
                ]),
        ],
      ),
    );
  }

  /// One source of truth for identity surfaces: the signed-in
  /// account's email/name win over possibly stale profile fields;
  /// demo shows the demo profile's own values (never a fake
  /// placeholder address).
  String get _displayEmail {
    if (DemoStore.instance.demoMode) {
      // Never show the fake seed address as if it were real.
      return _profile.email == 'demo@elver.app' ? '' : _profile.email;
    }
    final authEmail = currentFirebaseUser()?.email ?? '';
    return authEmail.isNotEmpty ? authEmail : _profile.email;
  }

  String get _displayName {
    if (_profile.name.isNotEmpty) return _profile.name;
    return currentFirebaseUser()?.displayName ?? '';
  }

  void _editMyProfile() => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ProfileEditScreen()))
          .then((_) {
        if (mounted) _loadProfile();
      });
  void _openMyListings({bool pending = false}) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => MyRequestsScreen(reviewPending: pending)));
  void _openMyReviews() => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => const MyReviewsScreen()));
  void _openMyHistory() => setState(() {
        _clearConnectionSearch();
        _tab = 2;
        _visitedTabs.add(2);
        _connFilter = 'finished';
        _completedOnly = true;
        _connFilterTouched = true;
      });

  Set<String> get _myOpenIds =>
      _openRequests.where((r) => r.ownerId == _uid).map((r) => r.id).toSet();

  int _pendingReplies(Set<String> activeIds) {
    return _applications
        .where((a) =>
            a.ownerId == _uid &&
            a.status == ApplicationStatus.pending &&
            activeIds.contains(a.requestId) &&
            !DemoStore.instance.isBlocked(a.applicantId))
        .length;
  }

  Widget _buildProfile() {
    final activeIds = _myOpenIds;
    final pending = _pendingReplies(activeIds);
    final stats = profileStats(
      _applications.where(_visibleConnection).toList(),
      uid: _uid,
      applicantIdOf: (a) => a.applicantId,
      ownerIdOf: (a) => a.ownerId,
      statusOf: (a) => a.status,
      storedHelpGiven: _applications.isEmpty ? _profile.helpGiven : 0,
    );
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    final t = AppLocalizations.of(context)!;
    final inset = kIsWeb
        ? ((MediaQuery.sizeOf(context).width - 840) / 2)
            .clamp(14.0, double.infinity)
        : 20.0;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(inset, kIsWeb ? 14 : 20, inset, 40),
      child: Column(
        children: [
          if (kIsWeb) ...[
            Row(children: [
              Expanded(
                  child: Text(t.navProfile,
                      style: TextStyle(
                          fontSize: 28,
                          letterSpacing: -.8,
                          fontWeight: FontWeight.w800,
                          color: feedForeground(context)))),
              if (!_desktop)
                IconButton(
                    tooltip: t.notifications,
                    onPressed: _openNotifications,
                    icon: Badge(
                        isLabelVisible: _unread > 0,
                        backgroundColor: feedOrange,
                        label: Text('$_unread'),
                        child: const Icon(Icons.notifications_none_rounded,
                            size: 26))),
              TextButton.icon(
                  style: TextButton.styleFrom(
                      foregroundColor: feedForeground(context),
                      backgroundColor: AppColors.surfaceOf(context)),
                  label: Text(t.settingsTitle),
                  onPressed: _openSettings,
                  icon: const Icon(Icons.settings_rounded, size: 20)),
            ]),
            const SizedBox(height: 8),
          ],
          if (kIsWeb)
            ProfileCover(
              name: _displayName.isEmpty ? t.userFallback : _displayName,
              email: _displayEmail,
              location: _profile.locationLabel,
              verified: !DemoStore.instance.demoMode &&
                  (_profile.emailVerified ||
                      (currentFirebaseUser()?.emailVerified ?? false)),
              onEdit: _editMyProfile,
            )
          else ...[
            Container(
              width: 88,
              height: 88,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                gradient: AppColors.heroGradient,
                shape: BoxShape.circle,
              ),
              child: Text(
                _profile.name.isNotEmpty ? _profile.name.substring(0, 1) : 'E',
                style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Colors.white),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _displayName.isEmpty
                  ? AppLocalizations.of(context)!.userFallback
                  : _displayName,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: text),
            ),
            const SizedBox(height: 4),
            if (_displayEmail.isNotEmpty)
              Text(
                _displayEmail,
                style: TextStyle(fontSize: 13, color: muted),
              ),
            if (_profile.locationLabel.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on_outlined, size: 14, color: muted),
                  const SizedBox(width: 4),
                  Text(_profile.locationLabel,
                      style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ],
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(
                      builder: (_) => const ProfileEditScreen()))
                  .then((_) => _loadProfile()),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: Text(AppLocalizations.of(context)!.editProfile),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryOf(context),
                side: BorderSide(color: AppColors.primaryOf(context)),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (!DemoStore.instance.demoMode &&
                (_profile.emailVerified ||
                    (currentFirebaseUser()?.emailVerified ?? false))) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_rounded,
                      size: 15, color: AppColors.primaryOf(context)),
                  const SizedBox(width: 5),
                  Text(AppLocalizations.of(context)!.verifiedBadge,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryOf(context))),
                ],
              ),
            ],
          ],
          const SizedBox(height: 14),
          Consumer(builder: (ctx, ref, _) {
            final page =
                ref.watch(reviewPagesProvider((_uid, false))).asData?.value;
            final received = receivedReviews(_uid, page?.rows ?? const []);
            final listingsDone =
                ref.read(requestRepositoryProvider).ownComplete;
            final appsDone =
                ref.read(applicationRepositoryProvider).activityComplete;
            return ProfileActivity(
                listings: _loading || _feedError
                    ? '—'
                    : loadedCount(activeIds.length, listingsDone),
                helps: _appsError ? '—' : loadedCount(stats.helps, appsDone),
                rating: page?.complete == true
                    ? reviewAverage(context, received)
                    : '—',
                ratingCount: received.length,
                partialRating: page?.complete == false,
                replies: _appsError ? 0 : pending,
                partialReplies: !listingsDone || !appsDone,
                onListings: _openMyListings,
                onHelp: _openMyHistory,
                onRating: _openMyReviews,
                onReplies: () => _openMyListings(pending: true));
          }),
          if (kIsWeb && DemoStore.instance.demoMode) _buildDemoBanner(),
          if (!DemoStore.instance.demoMode)
            ProfileProgress(missing: [
              if (_profile.city.trim().isEmpty) t.location,
              if (_profile.bio.trim().isEmpty) t.bioLabel,
              if (_profile.languages.isEmpty) t.languagesLabel,
              if (_profile.skills.isEmpty) t.skillsLabel,
            ], onEdit: _editMyProfile),
          const SizedBox(height: 14),
          _profileTile(Icons.badge_outlined, t.profilePreview, () {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PublicProfileScreen(
                    uid: _uid, fallbackName: _profile.name)));
          }),
          if (_profile.bio.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(_profile.bio,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, height: 1.45, color: muted)),
          ],
          if (kIsWeb) ...[
            if (_profile.skills.isNotEmpty)
              _profileTags(t.skillsLabel, [
                for (final skill in _profile.skills)
                  Chip(
                      avatar: Icon(
                          categoryStyle(kSkillCategory[skill] ?? skill).icon,
                          size: 16,
                          color: AppColors.primaryOf(context)),
                      label: Text(localizedSkill(context, skill))),
              ]),
            if (_profile.languages.isNotEmpty)
              _profileTags(t.languagesLabel, [
                for (final lang in _profile.languages)
                  Chip(
                      avatar: const Icon(Icons.language_rounded, size: 16),
                      label: Text(languageNativeNames[lang.toLowerCase()] ??
                          lang.toUpperCase())),
              ]),
          ] else if (_profile.skills.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final skill in _profile.skills)
                  Chip(
                    avatar: Icon(
                      categoryStyle(kSkillCategory[skill] ?? skill).icon,
                      size: 15,
                      color:
                          categoryStyle(kSkillCategory[skill] ?? skill).color,
                    ),
                    label: Text(localizedSkill(context, skill)),
                  ),
                for (final lang in _profile.languages)
                  Chip(
                    avatar: const Icon(Icons.language_rounded, size: 15),
                    label: Text(lang.toUpperCase()),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          _profileTile(
              Icons.bookmarks_outlined, t.savedSearches, _openSavedSearches),
          _profileTile(Icons.favorite_border_rounded,
              '${t.myInterests} · ${stats.interests}', () {
            setState(() {
              _clearConnectionSearch();
              _interestOnly = true;
              _connFilterTouched = false;
              _connFilter = ApplicationStatus.active;
              _tab = 2;
              _visitedTabs.add(2);
            });
          }),
          if (kIsWeb)
            _profileTile(
                Icons.view_week_outlined, t.weekTitle, () => _openWeek()),
          if (kIsWeb)
            _profileTile(
                Icons.calendar_month_rounded, t.eventsTitle, _openEvents),
          if (kIsWeb)
            _profileTile(Icons.qr_code_2_rounded, t.inviteFriends, () {
              Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const InviteScreen()));
            }),
          _profileTile(Icons.groups_rounded,
              AppLocalizations.of(context)!.communitiesTitle, () {
            Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => CommunitiesScreen(city: _profile.city)),
            );
          }),
          if (!kIsWeb)
            _profileTile(
                Icons.notifications_rounded,
                AppLocalizations.of(context)!.notifications,
                _openNotifications),
          if (!kIsWeb)
            _profileTile(Icons.settings_rounded,
                AppLocalizations.of(context)!.settingsTitle, _openSettings),
          _profileTile(Icons.logout_rounded,
              AppLocalizations.of(context)!.logOut, _logout),
        ],
      ),
    );
  }

  Widget _profileTags(String title, List<Widget> tags) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textOf(context))),
                const SizedBox(height: 6),
                ChipTheme(
                    data: ChipTheme.of(context).copyWith(
                      backgroundColor: AppColors.isDark(context)
                          ? AppColors.darkSurface
                          : const Color(0xffebe9dc),
                      shape: const StadiumBorder(),
                      side: BorderSide.none,
                      labelStyle: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: feedForeground(context)),
                    ),
                    child: Wrap(spacing: 8, runSpacing: 4, children: tags)),
              ],
            )),
      );

  Widget _profileTile(IconData icon, String label, VoidCallback onTap) {
    final text = AppColors.textOf(context);
    final muted = AppColors.mutedOf(context);
    if (kIsWeb && icon == Icons.logout_rounded) {
      return Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              onPressed: onTap,
              icon: Icon(icon, size: 20),
              label: Text(label),
              style: TextButton.styleFrom(foregroundColor: muted)));
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.borderOf(context)),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg)),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.primary
                .withOpacity(AppColors.isDark(context) ? 0.22 : 0.10),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: AppColors.primaryOf(context), size: 20),
        ),
        title: Text(
          label,
          style:
              TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: text),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: muted),
        onTap: onTap,
      ),
    );
  }
}

/// Pinned search + kind-filter bar under the collapsing hero.
class _StickySearchDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final Color background;
  final double extent;
  const _StickySearchDelegate(
      {required this.child, required this.background, this.extent = 132});

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(color: background, height: extent, child: child);
  }

  @override
  bool shouldRebuild(covariant _StickySearchDelegate old) => true;
}
