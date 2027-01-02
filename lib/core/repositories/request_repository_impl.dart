import '../focused_pages.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../deleted_listings.dart';
import '../expiry_sweep.dart';
import '../geo.dart';
import '../models/notification_model.dart';
import '../connections_logic.dart';
import '../models/request_model.dart';
import '../pagination.dart';
import 'listing_cascade.dart';
import 'notification_repository.dart';
import 'request_repository.dart';

/// One feed sub-query with its live first page plus older cursor
/// pages fetched on demand. [retained] holds documents fetched by
/// load-more and documents pushed out of the live page by newer
/// arrivals, so scrolling never loses a card mid-session.
class _FeedQuery {
  _FeedQuery(this.base, this.pageSize);

  final Query<Map<String, dynamic>> base;
  final int pageSize;
  List<RequestModel> live = const [], confirmedLive = const [];
  final Map<String, RequestModel> retained = {};
  DocumentSnapshot<Map<String, dynamic>>? cursor;
  final window = FeedWindow();
  bool failed = false;
  bool lostConnection = false;
  bool answered = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;

  Query<Map<String, dynamic>> get _ordered =>
      base.orderBy('createdAt', descending: true);

  Iterable<RequestModel> get docs => [...retained.values, ...live];
}

class RequestRepositoryImpl implements RequestRepository {
  final _db = FirebaseFirestore.instance;

  // Own legacy listings already queued for the backfill this
  // session (see _migrateOwnLegacy).
  static final _migratedIds = <String>{};

  // Shared feed state: every watchRequests() caller (home, My
  // Listings, moderation, detail similar-listings) listens to the
  // same broadcast stream, so load-more pages fetched for the home
  // feed are visible everywhere and sub-queries run once.
  StreamController<List<RequestModel>>? _controller;
  final Map<String, _FeedQuery> _queries = {};
  final Map<String, StreamSubscription<dynamic>> _auxSubs = {};
  Set<String> _memberCommunityIds = {};
  bool _membershipsConfirmed = false;
  bool _isAdmin = false;
  String _feedUid = '';
  // First emission waits for every initial sub-query (public,
  // legacy, own) to answer or fail: emitting the empty/partial
  // merge first flashed an empty feed, dropped deep links whose
  // listing lived in a slower sub-query, and made `.first`
  // consumers (notification routing) see an empty list.
  int _initialPending = 0;
  bool _initialDone = false;
  Future<void>? _pageLoad;
  int _generation = 0;
  List<RequestModel> _lastEmitted = const [];

  @override
  bool get ownComplete {
    final q = _queries['own'];
    return q != null && !q.failed && q.window.confirmed && q.window.exhausted;
  }

  @override
  bool get hasMoreRequests =>
      _queries.values.any((q) => q.window.canPage && !q.failed);

  Iterable<_FeedQuery> get _publicQueries => [
        if (_queries['public'] case final query?) query,
        if (_queries['legacy'] case final query?) query,
      ];
  Iterable<_FeedQuery> _searchSources(bool publicOnly) sync* {
    yield* _publicQueries;
    if (!publicOnly) {
      for (final id in _memberCommunityIds) {
        final query = _queries['community:$id'];
        if (query != null) yield query;
      }
    }
  }

  @override
  Set<String> get publicPreviewIds => {
        if (feedConfirmed)
          for (final q in _publicQueries)
            for (final row in q.confirmedLive)
              if (!row.isCommunityOnly) row.id
      };

  @override
  bool get feedConfirmed =>
      _initialDone &&
      (_feedUid.isEmpty || _membershipsConfirmed) &&
      _searchSources(false).length == 2 + _memberCommunityIds.length &&
      _searchSources(false).every((q) => q.window.confirmed && !q.failed);

  @override
  bool coversSearchFeed(DateTime since,
          {required bool includeBoundary, required bool publicOnly}) =>
      feedConfirmed &&
      _searchSources(publicOnly).every(
          (q) => q.window.covers(since, includeBoundary: includeBoundary));

  @override
  Future<void> loadSearchPage(DateTime since,
      {required bool includeBoundary, required bool publicOnly}) {
    if (!feedConfirmed) return Future.value();
    final pending = _searchSources(publicOnly).where(
        (q) => !q.window.covers(since, includeBoundary: includeBoundary));
    return _load(pending);
  }

  void _emit() {
    final controller = _controller;
    if (controller == null || controller.isClosed || !_initialDone) {
      return;
    }
    final merged = mergePaged(
      _queries.entries.map((entry) {
        final q = entry.value;
        final restricted =
            entry.key.startsWith('community:') || entry.key == 'adminAll';
        if (restricted && (q.failed || !q.window.confirmed)) {
          return const <RequestModel>[];
        }
        return q.docs;
      }),
      idOf: (r) => r.id,
      createdAtOf: (r) => r.createdAt,
    ).where((r) =>
        !DeletedListings.contains(r.id) &&
        listingVisibleTo(r,
            uid: _feedUid,
            memberCommunityIds: _memberCommunityIds,
            isAdmin: _isAdmin));
    _lastEmitted = merged.toList();
    controller.add(_lastEmitted);
  }

  void _listenQuery(String key, _FeedQuery query, {bool initial = false}) {
    _queries[key] = query;
    query.sub = query._ordered
        .limit(query.pageSize)
        .snapshots(includeMetadataChanges: true)
        .listen(
      (snap) {
        if (_queries[key] != query) return;
        final cached =
            snap.metadata.isFromCache || snap.metadata.hasPendingWrites;
        final next = snap.docs
            .map((d) => RequestModel.fromJson(d.data(), id: d.id))
            .toList();
        // Never retain an unconfirmed cached row as an older server result.
        if (snap.metadata.isFromCache) query.lostConnection = true;
        if (!cached) {
          // A whole page may have arrived while offline. An old cursor
          // beyond the new head would permanently skip the intervening gap.
          final previousIds = query.confirmedLive.map((r) => r.id).toSet();
          if ((query.lostConnection && query.cursor != null) ||
              (previousIds.isNotEmpty &&
                  !next.any((r) => previousIds.contains(r.id)))) {
            query.cursor = null;
            query.window.reset();
            query.retained.clear();
            query.confirmedLive = const [];
          }
          for (final pushed in pushedOutOfLivePage(query.confirmedLive, next,
              pageSize: query.pageSize, idOf: (r) => r.id)) {
            query.retained[pushed.id] = pushed;
          }
          query.lostConnection = false;
          query.confirmedLive = next;
          query.failed = false;
        }
        query.live = next;
        query.window.live(
            fromCache: cached,
            count: next.length,
            limit: query.pageSize,
            tail: next.lastOrNull?.createdAt);
        if (!cached && snap.docs.isNotEmpty) query.cursor ??= snap.docs.last;
        if (key == 'own') _migrateOwnLegacy(snap.docs);
        if (initial && !query.answered) {
          query.answered = true;
          if (--_initialPending <= 0) _initialDone = true;
        }
        _emit();
      },
      // Keep last good results; other sub-queries still flow. An
      // initial failure still counts as answered so the feed can
      // emit what it has instead of loading forever.
      onError: (_) {
        if (_queries[key] != query) return;
        query.failed = true;
        if (initial && !query.answered) {
          query.answered = true;
          if (--_initialPending <= 0) _initialDone = true;
        }
        _emit();
      },
    );
  }

  /// Feed = union of rules-compatible queries. Firestore rules are
  /// not filters: a list query must be provably readable for every
  /// document it could return, so one unfiltered query would be
  /// denied wholesale once community-only listings exist. Instead:
  ///   * public listings (visibility == 'public'),
  ///   * legacy listings with no community (communityId == '';
  ///     pre-visibility documents are public by definition),
  ///   * my own listings (ownerId == me, any visibility),
  ///   * one query per community I belong to (communityId == id,
  ///     any visibility; membership is checked by the rules).
  /// Moderators additionally get the unfiltered query (admin list
  /// rule). Each sub-query streams a live first page; older pages
  /// load by cursor via [loadMoreRequests]. Results are merged,
  /// de-duplicated, newest first, and filtered client-side as a
  /// second line of defence.
  @override
  Stream<List<RequestModel>> watchRequests({String? focusId}) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (focusId != null && focusId.isNotEmpty && !focusId.contains('/')) {
      final document = _db
          .collection('requests')
          .doc(focusId)
          .snapshots(includeMetadataChanges: true)
          .where((d) => !d.metadata.isFromCache && !d.metadata.hasPendingWrites)
          .map((d) {
        final data = d.data();
        if (data == null || DeletedListings.contains(d.id)) return null;
        return RequestModel.fromJson(data, id: d.id);
      });
      return focusedPages<RequestModel>(
          pages: watchRequests(),
          document: document,
          id: focusId,
          idOf: (r) => r.id);
    }
    final existing = _controller;
    if (existing != null && !existing.isClosed && _feedUid == uid) {
      // Late listeners get the current merge immediately instead
      // of waiting for the next sub-query emission.
      return Stream.multi((listener) {
        if (_initialDone) listener.add(_lastEmitted);
        final sub = existing.stream.listen(listener.add,
            onError: listener.addError, onDone: listener.close);
        listener.onCancel = sub.cancel;
      });
    }
    _teardownFeed();
    _feedUid = uid;
    late StreamController<List<RequestModel>> controller;
    controller = StreamController<List<RequestModel>>.broadcast(
      onListen: () {
        if (_queries.isEmpty) _startFeed();
      },
      onCancel: _teardownFeed,
    );
    _controller = controller;
    return controller.stream;
  }

  void _startFeed() {
    final generation = _generation;
    final uid = _feedUid;
    final requests = _db.collection('requests');
    _initialPending = uid.isEmpty ? 2 : 3;
    _initialDone = false;
    _listenQuery(
        'public',
        _FeedQuery(
            requests.where('visibility', isEqualTo: 'public'), PageSizes.feed),
        initial: true);
    _listenQuery(
        'legacy',
        _FeedQuery(
            requests.where('communityId', isEqualTo: ''), PageSizes.feed),
        initial: true);
    if (uid.isEmpty) return;
    _listenQuery(
        'own',
        _FeedQuery(
            requests.where('ownerId', isEqualTo: uid), PageSizes.feedOwn),
        initial: true);
    // Use one membership snapshot so a partial owner/member union cannot
    // advance a saved search. A cache-only response cannot grant access.
    void syncMemberships(Set<String> ids, bool confirmed) {
      if (generation != _generation) return;
      _membershipsConfirmed = confirmed;
      final added = ids.difference(_memberCommunityIds);
      final removed = _memberCommunityIds.difference(ids);
      _memberCommunityIds = ids;
      for (final id in removed) {
        _queries.remove('community:$id')?.sub?.cancel();
      }
      for (final id in added) {
        _listenQuery(
            'community:$id',
            _FeedQuery(
                requests.where('communityId', isEqualTo: id), PageSizes.feed));
      }
      _emit();
    }

    _auxSubs['memberships'] = _db
        .collection('communities')
        .where(Filter.or(Filter('ownerId', isEqualTo: uid),
            Filter('memberIds', arrayContains: uid)))
        .snapshots(includeMetadataChanges: true)
        .listen((snap) {
      final confirmed =
          !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites;
      syncMemberships(
          confirmed ? snap.docs.map((d) => d.id).toSet() : <String>{},
          confirmed);
    }, onError: (_) => syncMemberships({}, false));
    // Moderators see everything (admin list rule); checked once,
    // best effort.
    _db.collection('admins').doc(uid).get().then((doc) {
      if (generation == _generation &&
          doc.exists &&
          _controller != null &&
          !_controller!.isClosed) {
        _isAdmin = true;
        _listenQuery('adminAll', _FeedQuery(requests, PageSizes.feedAdmin));
        _emit();
      }
    }).catchError((_) {});
  }

  void _teardownFeed() {
    for (final q in _queries.values) {
      q.sub?.cancel();
    }
    _queries.clear();
    for (final sub in _auxSubs.values) {
      sub.cancel();
    }
    _auxSubs.clear();
    _memberCommunityIds = {};
    _membershipsConfirmed = false;
    _isAdmin = false;
    _initialDone = false;
    _generation++;
    _pageLoad = null;
  }

  @override
  void refreshRequests() {
    final controller = _controller;
    if (controller == null || controller.isClosed) return;
    _teardownFeed();
    if (controller.hasListener) _startFeed();
  }

  @override
  Future<void> loadMoreRequests() => _load(_queries.values);

  Future<void> _load(Iterable<_FeedQuery> sources) {
    final generation = _generation;
    return _pageLoad ??= _fetchOlder(generation, sources).whenComplete(() {
      if (generation == _generation) _pageLoad = null;
    });
  }

  Future<void> _fetchOlder(int generation, Iterable<_FeedQuery> sources) async {
    final pending = sources
        .where((q) => !q.failed && q.window.canPage && q.cursor != null)
        .toList();
    if (pending.isEmpty) return;
    Object? failure;
    await Future.wait(pending.map((q) async {
      try {
        final cursor = q.cursor!;
        final snap = await q._ordered
            .startAfterDocument(cursor)
            .limit(q.pageSize)
            .get(const GetOptions(source: Source.server));
        if (generation != _generation ||
            !_queries.containsValue(q) ||
            !q.window.confirmed ||
            q.failed ||
            !identical(cursor, q.cursor)) {
          return;
        }
        final models = snap.docs
            .map((d) => RequestModel.fromJson(d.data(), id: d.id))
            .toList();
        for (final model in models) {
          q.retained[model.id] = model;
        }
        if (snap.docs.isNotEmpty) q.cursor = snap.docs.last;
        q.window.append(
            count: models.length,
            limit: q.pageSize,
            tail: models.lastOrNull?.createdAt);
      } catch (error) {
        if (_queries.containsValue(q)) failure ??= error;
      }
    }));
    if (generation != _generation) return;
    _emit();
    // Successful queries keep their progress. Failed cursors remain retryable.
    if (failure != null) throw failure!;
  }

  @override
  Future<bool> sweepExpiredListing(
    RequestModel listing, {
    required String actorId,
    required String actorName,
  }) async {
    try {
      // Status only: rules allow exactly this transition for any
      // signed-in user once expiresAtTs has passed. Touching any
      // other field (even deleting legacy eventAt) would deny.
      final doc = _db.collection('requests').doc(listing.id);
      if (actorId == listing.ownerId) {
        // Owner rules also allow ordinary edits. Do not expire a newer edit.
        final changed = await _db.runTransaction<bool>((tx) async {
          final data = (await tx.get(doc)).data();
          if (data == null) return false;
          final current = RequestModel.fromJson(data, id: doc.id);
          if (current.ownerId != actorId ||
              !current.expiresAt.isAtSameMomentAs(listing.expiresAt) ||
              !isSweepableExpired(current, DateTime.now())) {
            return false;
          }
          tx.update(doc, {'status': 'expired'});
          return true;
        });
        if (!changed) return false;
      } else {
        await doc.update({'status': 'expired'});
      }
    } catch (_) {
      return false;
    }
    try {
      await NotificationRepository.create().notify(
        recipientId: listing.ownerId,
        type: NotificationType.listingExpired,
        actorId: actorId,
        actorName: actorName,
        listingId: listing.id,
        listingTitle: listing.title,
        dedupeKey: expiryNoticeKey(listing),
      );
    } catch (_) {
      // The owner still needs to finish outstanding applications.
    }
    return true;
  }

  @override
  Future<RequestModel?> getRequest(String id) async {
    try {
      return await resolveLink(id);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<RequestModel?> resolveLink(String id) async {
    if (id.isEmpty || id.contains('/') || DeletedListings.contains(id)) {
      return null;
    }
    try {
      final doc = await _db
          .collection('requests')
          .doc(id)
          .get(const GetOptions(source: Source.server));
      if (!doc.exists) return null;
      return RequestModel.fromJson(doc.data() ?? {}, id: doc.id);
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied' || error.code == 'not-found') {
        return null;
      }
      rethrow;
    }
  }

  /// Backfills fields on my own pre-feature listings:
  /// visibility/community (fail-closed: a legacy listing tagged
  /// with a community backfills as community-only, only untagged
  /// listings backfill as public) and expiresAtTs (the real
  /// expiry instant the sweep rules compare against; without it
  /// only the owner can sweep the listing). Best effort, once per
  /// listing per session.
  void _migrateOwnLegacy(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final batch = _db.batch();
    var writes = 0;
    for (final doc in docs) {
      final data = doc.data();
      final needsVisibility = !data.containsKey('visibility');
      final needsExpiry = !data.containsKey('expiresAtTs');
      if (!needsVisibility && !needsExpiry) continue;
      if (!_migratedIds.add(doc.id)) continue;
      final tagged = (data['communityId'] ?? '').toString().isNotEmpty;
      final expiresAt = DateTime.tryParse((data['expiresAt'] ?? '').toString());
      batch.update(doc.reference, {
        if (needsVisibility) 'visibility': tagged ? 'community' : 'public',
        if (!data.containsKey('communityId')) 'communityId': '',
        if (!data.containsKey('communityName')) 'communityName': '',
        if (needsExpiry && expiresAt != null)
          'expiresAtTs': Timestamp.fromDate(expiresAt),
      });
      writes++;
    }
    if (writes > 0) {
      batch.commit().catchError((_) {});
    }
  }

  @override
  Future<RequestModel> createRequest({
    required String ownerId,
    required String ownerName,
    required String title,
    required String description,
    required String offerCategory,
    String subcategory = '',
    String kind = 'request',
    required int validDays,
    String locationLabel = '',
    String countryCode = '',
    String city = '',
    double? latitude,
    double? longitude,
    String rewardNote = '',
    bool ownerVerified = false,
    int capacity = 1,
    bool groupActivity = false,
    bool repeatWeekly = false,
    String communityId = '',
    String communityName = '',
    String? visibility,
  }) async {
    final doc = _db.collection('requests').doc();
    final now = DateTime.now();
    final request = RequestModel(
      id: doc.id,
      ownerId: ownerId,
      ownerName: ownerName,
      ownerVerified: ownerVerified,
      title: title,
      description: description,
      offerCategory: offerCategory,
      subcategory: subcategory,
      kind: kind,
      locationLabel: locationLabel,
      countryCode: countryCode,
      city: city,
      latitude: approximateCoordinateOrNull(latitude),
      longitude: approximateCoordinateOrNull(longitude),
      rewardNote: rewardNote,
      createdAt: now,
      expiresAt: now.add(Duration(days: validDays)),
      capacity: capacity,
      groupActivity: groupActivity,
      repeatWeekly: repeatWeekly,
      repeatDays: validDays,
      communityId: communityId,
      communityName: communityName,
      // Posting into a community defaults to community-only.
      visibility: resolveListingVisibility(
          visibility: visibility, communityId: communityId),
    );
    await doc.set(request.toJson()
      ..remove('id')
      ..['participants'] = [ownerId]
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on create, immutable after).
      ..['createdAtTs'] = FieldValue.serverTimestamp()
      // Real expiry instant for the sweep rules (expiresAt string
      // is timezone-naive display/order only).
      ..['expiresAtTs'] = Timestamp.fromDate(request.expiresAt));
    return request;
  }

  @override
  Future<bool> renewIfExpired(RequestModel source, DateTime now) async {
    final doc = _db.collection('requests').doc(source.id);
    return _db.runTransaction<bool>((tx) async {
      final data = (await tx.get(doc)).data();
      if (data == null) return false;
      final current = RequestModel.fromJson(data, id: doc.id);
      if (!canRenewCycle(source, current, now)) return false;
      final expiry = republishedExpiry(current, now);
      tx.update(doc, {
        'expiresAt': expiry.toIso8601String(),
        'expiresAtTs': Timestamp.fromDate(expiry),
        'eventAt': FieldValue.delete(),
      });
      return true;
    });
  }

  @override
  Future<void> updateRequest(RequestModel request) async {
    // participants is managed by accept/remove flows; never let a
    // stale edit-form copy overwrite the live list.
    final data = request.toJson()
      ..remove('id')
      ..remove('participants');
    // Drop the removed event-date field from pre-removal docs so
    // strict rules (hasOnly) accept the edit.
    data['eventAt'] = FieldValue.delete();
    data['expiresAtTs'] = Timestamp.fromDate(request.expiresAt);
    data['latitude'] = approximateCoordinateOrNull(request.latitude);
    data['longitude'] = approximateCoordinateOrNull(request.longitude);
    await _db
        .collection('requests')
        .doc(request.id)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteRequest(String id) async {
    // Tombstone first + re-emit: the card leaves every feed
    // surface immediately, even if a full live page would
    // otherwise retain the deleted doc as "pushed out".
    DeletedListings.mark(id);
    for (final q in _queries.values) {
      q.retained.remove(id);
    }
    _emit();
    // Cascade applications/chats/photo best-effort so deleting a
    // listing does not orphan them (see listing_cascade.dart).
    await deleteListingCascade(
      _db,
      id,
      deleterUid: FirebaseAuth.instance.currentUser?.uid ?? '',
      isModerator: false,
    );
  }

  @override
  Future<RequestModel> cancelEvent(RequestModel source) async {
    final doc = _db.collection('requests').doc(source.id);
    return _db.runTransaction<RequestModel>((tx) async {
      final data = (await tx.get(doc)).data();
      if (data == null) throw StateError('missing-event');
      final current = RequestModel.fromJson(data, id: doc.id);
      if (!current.canCancelFrom(source)) throw StateError('event-changed');
      tx.update(doc, {'status': 'cancelled', 'eventAt': FieldValue.delete()});
      return current.copyWith(status: 'cancelled');
    });
  }

  @override
  Future<void> setStatus(String id, String status) async {
    await _db
        .collection('requests')
        .doc(id)
        .update({'status': status, 'eventAt': FieldValue.delete()});
  }

  @override
  Future<void> setParticipants(String id, List<String> participants) async {
    await _db
        .collection('requests')
        .doc(id)
        .update({'participants': participants, 'eventAt': FieldValue.delete()});
  }
}
