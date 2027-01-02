import '../focused_pages.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../application_flow.dart';
import '../status.dart';
import '../models/application_model.dart';
import '../models/request_model.dart';
import '../pagination.dart';
import 'application_repository.dart';

class _AppQuery {
  _AppQuery(this.base);

  final Query<Map<String, dynamic>> base;
  List<ApplicationModel> live = const [];
  final Map<String, ApplicationModel> retained = {};
  DocumentSnapshot<Map<String, dynamic>>? cursor;
  bool exhausted = false;
  bool confirmed = false;
  bool answered = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? sub;

  Query<Map<String, dynamic>> get _ordered =>
      base.orderBy('createdAt', descending: true);

  Iterable<ApplicationModel> get docs => [...retained.values, ...live];
}

class ApplicationRepositoryImpl implements ApplicationRepository {
  final _db = FirebaseFirestore.instance;

  @override
  Future<ApplicationModel?> getApplication(String id, String uid) async {
    if (uid.isEmpty || id.isEmpty || id.contains('/')) return null;
    final doc = await _db
        .collection('applications')
        .doc(id)
        .get(const GetOptions(source: Source.server));
    final data = doc.data();
    if (data == null) return null;
    final app = ApplicationModel.fromJson(data, id: doc.id);
    return app.ownerId == uid || app.applicantId == uid ? app : null;
  }

  @override
  Stream<List<ApplicationModel>> watchForListing(
      String ownerId, String listingId) {
    if (ownerId.isEmpty || listingId.isEmpty) {
      return Stream.error(ArgumentError('missing-owner-or-listing'));
    }
    return _db
        .collection('applications')
        .where('ownerId', isEqualTo: ownerId)
        .where('requestId', isEqualTo: listingId)
        .snapshots(includeMetadataChanges: true)
        .where((snap) =>
            !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites)
        .map((snap) => snap.docs
            .map((d) => ApplicationModel.fromJson(d.data(), id: d.id))
            .toList());
  }

  @override
  Future<List<ApplicationModel>> updateInterests(RequestModel listing,
      List<ApplicationModel> rows, InterestUpdate update) {
    final apps = _db.collection('applications');
    return _db.runTransaction((txn) async {
      final doc = await txn.get(_db.collection('requests').doc(listing.id));
      final data = doc.data();
      if (data == null) throw StateError('missing-listing');
      final current = RequestModel.fromJson(data, id: doc.id);
      if (current.ownerId != listing.ownerId ||
          !current.createdAt.isAtSameMomentAs(listing.createdAt) ||
          !update.allowed(
              listingStatus: current.status, full: current.isFull)) {
        throw StateError('listing-changed');
      }
      final changed = <ApplicationModel>[];
      final snapshots =
          await Future.wait(rows.map((row) => txn.get(apps.doc(row.id))));
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        final snap = snapshots[i];
        final raw = snap.data();
        if (raw == null) continue;
        final live = ApplicationModel.fromJson(raw, id: snap.id);
        if (live.requestId == listing.id &&
            live.ownerId == listing.ownerId &&
            live.applicantId == row.applicantId &&
            update.appliesTo(live.status)) {
          changed.add(live);
        }
      }
      for (final app in changed) {
        txn.update(apps.doc(app.id), {'status': update.status});
      }
      return changed;
    }).then((changed) {
      _reflectStatus(changed.map((a) => a.id), update.status);
      return changed;
    });
  }

  // The live first page updates itself. Reflect acknowledged owner writes
  // in older cursor pages as well, so leaving review does not undo the UI.
  void _reflectStatus(Iterable<String> ids, String status) {
    bool changed = false;
    for (final q in _queries.values) {
      for (final id in ids) {
        final row = q.retained[id];
        if (row != null) {
          q.retained[id] = row.copyWith(status: status);
          changed = true;
        }
      }
    }
    if (changed) _emit();
  }

  // Shared paging state, same pattern as the feed: every
  // watchApplications() caller listens to one broadcast stream so
  // load-more pages are visible to connections, chat and routing
  // alike and the two party queries run once.
  StreamController<List<ApplicationModel>>? _controller;
  final Map<String, _AppQuery> _queries = {};
  String _uid = '';
  int _pending = 0;
  bool _loadingMore = false;
  List<ApplicationModel> _lastEmitted = const [];

  @override
  bool get activityComplete =>
      _queries.length == 2 &&
      _queries.values.every((q) => q.confirmed && q.exhausted);

  @override
  bool get hasMoreApplications =>
      _queries.values.any((q) => q.confirmed && !q.exhausted);

  void _emit() {
    final controller = _controller;
    if (controller == null || controller.isClosed || _pending > 0) return;
    _lastEmitted = mergePaged(
      _queries.values.map((q) => q.docs),
      idOf: (a) => a.id,
      createdAtOf: (a) => a.createdAt,
    );
    controller.add(_lastEmitted);
  }

  @override
  Stream<List<ApplicationModel>> watchApplications(String uid,
      {String? focusId, bool requireConfirmation = false}) {
    if (uid.isEmpty) return Stream.value(const []);
    if (focusId != null && focusId.isNotEmpty && !focusId.contains('/')) {
      final document = _db
          .collection('applications')
          .doc(focusId)
          .snapshots(includeMetadataChanges: true)
          .where((d) => !d.metadata.isFromCache && !d.metadata.hasPendingWrites)
          .map((d) {
        final data = d.data();
        if (data == null) return null;
        final app = ApplicationModel.fromJson(data, id: d.id);
        return app.ownerId == uid || app.applicantId == uid ? app : null;
      });
      return focusedPages<ApplicationModel>(
          requireConfirmation: requireConfirmation,
          pages: watchApplications(uid),
          document: document,
          id: focusId,
          idOf: (a) => a.id);
    }
    final existing = _controller;
    if (existing != null && !existing.isClosed && _uid == uid) {
      return Stream.multi((listener) {
        if (_pending == 0 && _queries.isNotEmpty) {
          listener.add(_lastEmitted);
        }
        final sub = existing.stream.listen(listener.add,
            onError: listener.addError, onDone: listener.close);
        listener.onCancel = sub.cancel;
      });
    }
    _teardown();
    _uid = uid;
    late StreamController<List<ApplicationModel>> controller;
    controller = StreamController<List<ApplicationModel>>.broadcast(
      onListen: () {
        if (_queries.isEmpty) _start();
      },
      onCancel: _teardown,
    );
    _controller = controller;
    return controller.stream;
  }

  void _start() {
    // Two party-scoped queries merged client-side; rules deny
    // unscoped reads, and Firestore has no OR across fields in
    // one query here. Wait for both before the first emission: a
    // partial first list flickered connections and made `.first`
    // consumers (notification routing) miss the other side.
    _pending = 2;
    for (final field in ['applicantId', 'ownerId']) {
      final query = _AppQuery(
          _db.collection('applications').where(field, isEqualTo: _uid));
      _queries[field] = query;
      query.sub = query._ordered
          .limit(PageSizes.applications)
          .snapshots(includeMetadataChanges: true)
          .listen(
        (snap) {
          if (_queries[field] != query) return;
          final confirmed =
              !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites;
          final next = snap.docs
              .map((d) => ApplicationModel.fromJson(d.data(), id: d.id))
              .toList();
          if (confirmed && query.confirmed) {
            for (final pushed in pushedOutOfLivePage(query.live, next,
                pageSize: PageSizes.applications, idOf: (a) => a.id)) {
              query.retained[pushed.id] = pushed;
            }
          }
          if (confirmed && !query.confirmed) {
            query.cursor = null;
            query.exhausted = false;
          }
          query.confirmed = confirmed;
          query.live = next;
          if (confirmed && snap.docs.isNotEmpty && query.cursor == null) {
            query.cursor = snap.docs.last;
          }
          if (confirmed && snap.docs.length < PageSizes.applications) {
            query.exhausted = true;
          }
          if (!query.answered) {
            query.answered = true;
            _pending--;
          }
          _emit();
        },
        onError: (Object e) {
          query.confirmed = false;
          query.exhausted = true;
          if (!query.answered) {
            query.answered = true;
            _pending--;
          }
          _controller?.addError(e);
          _emit();
        },
      );
    }
  }

  void _teardown() {
    for (final q in _queries.values) {
      q.sub?.cancel();
    }
    _queries.clear();
    _pending = 0;
    _loadingMore = false;
  }

  @override
  void refreshApplications() {
    final controller = _controller;
    if (controller == null || controller.isClosed) return;
    _teardown();
    if (controller.hasListener) _start();
  }

  @override
  Future<void> loadMoreApplications(String uid) async {
    if (_loadingMore || uid != _uid || _controller == null) return;
    final pending = _queries.values
        .where((q) => q.confirmed && !q.exhausted && q.cursor != null)
        .toList();
    if (pending.isEmpty) return;
    _loadingMore = true;
    try {
      await Future.wait(pending.map((q) async {
        try {
          final cursor = q.cursor!;
          final snap = await q._ordered
              .startAfterDocument(cursor)
              .limit(PageSizes.applications)
              .get(const GetOptions(source: Source.server));
          if (!q.confirmed || !identical(cursor, q.cursor)) return;
          for (final d in snap.docs) {
            final model = ApplicationModel.fromJson(d.data(), id: d.id);
            q.retained[model.id] = model;
          }
          if (snap.docs.isNotEmpty) q.cursor = snap.docs.last;
          if (pageExhausted(
              fetched: snap.docs.length, pageSize: PageSizes.applications)) {
            q.exhausted = true;
          }
        } catch (_) {
          // Keep the query unexhausted for a later retry.
        }
      }));
      _emit();
    } finally {
      _loadingMore = false;
    }
  }

  @override
  Future<bool> apply({
    required String requestId,
    required String ownerId,
    required String applicantId,
    bool waitlist = false,
    String intro = '',
  }) async {
    // Deterministic id (also enforced by Firestore rules) prevents
    // duplicate applications for the same listing + applicant.
    final doc = _db.collection('applications').doc('${requestId}_$applicantId');
    // Probe for a previous (withdrawn/rejected/not-selected/removed)
    // application. If the
    // probe itself is denied (older rules denied reading a missing
    // doc), fall through to create — create rules still enforce
    // ownership, listing state and blocks.
    DocumentSnapshot<Map<String, dynamic>>? existing;
    try {
      existing = await doc.get();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }
    if (existing != null && existing.exists) {
      // Re-apply after withdraw/reject/not-selected reopens the
      // same deterministic application instead of duplicating it.
      final status = (existing.data()?['status'] ?? '').toString();
      if (status == ApplicationStatus.withdrawn ||
          status == ApplicationStatus.rejected ||
          status == ApplicationStatus.notSelected ||
          status == ApplicationStatus.removed) {
        await doc.update({
          'status': waitlist
              ? ApplicationStatus.waitlisted
              : ApplicationStatus.pending,
          'intro': intro.trim(),
          'rsvp': FieldValue.delete(),
          'chatReopenState': FieldValue.delete(),
          'chatReopenRequestedBy': FieldValue.delete(),
          'chatReopenRequestedAtTs': FieldValue.delete(),
          'archiveHiddenFor': FieldValue.delete(),
        });
        return true;
      }
      // Already pending/chatting/active: duplicate tap, no new
      // interest and no second owner notification.
      return false;
    }
    final application = ApplicationModel(
      id: doc.id,
      requestId: requestId,
      ownerId: ownerId,
      applicantId: applicantId,
      status:
          waitlist ? ApplicationStatus.waitlisted : ApplicationStatus.pending,
      intro: intro.trim(),
    );
    await doc.set(application.toJson()
      ..remove('id')
      // Archive fields only ever appear on completed connections;
      // create rules reject them.
      ..remove('chatReopenState')
      ..remove('chatReopenRequestedBy')
      ..remove('chatReopenRequestedAt')
      ..remove('archiveHiddenFor')
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on create, immutable after).
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    return true;
  }

  /// Status transitions that touch the listing's participant list
  /// (select / remove / withdraw / complete) run as one Firestore
  /// transaction over the application + listing documents: the
  /// capacity check reads the live participants list inside the
  /// transaction, so two concurrent selections for the last spot
  /// cannot both commit (the loser retries, sees the listing full
  /// and throws [CapacityFullException]). Rules independently cap
  /// participants at capacity + 1 and require added participants
  /// to hold a real application.
  @override
  Future<void> setStatus(String applicationId, String status) async {
    final ref = _db.collection('applications').doc(applicationId);
    const transactional = {
      ApplicationStatus.active,
      ApplicationStatus.removed,
      ApplicationStatus.withdrawn,
      'completed'
    };
    if (!transactional.contains(status)) {
      await ref.update({'status': status, 'rsvp': FieldValue.delete()});
      _reflectStatus([applicationId], status);
      return;
    }
    // FlutterFire web wraps exceptions thrown inside the JS callback.
    // Return a read-only outcome from the final transaction attempt.
    final full = await _db.runTransaction<bool>((txn) async {
      final appSnap = await txn.get(ref);
      final app = appSnap.data();
      if (app == null) throw StateError('application-missing');
      final requestId = app['requestId'] as String;
      final applicantId = app['applicantId'] as String;
      final listingRef = _db.collection('requests').doc(requestId);
      final listingSnap = await txn.get(listingRef);
      final listing = listingSnap.data();
      final participants =
          ((listing?['participants'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList();
      final ownerId = (listing?['ownerId'] ?? app['ownerId']).toString();
      final capacity = (listing?['capacity'] as num?)?.toInt() ?? 1;

      if (status == ApplicationStatus.active) {
        if (listing == null ||
            listing['status'] != 'open' ||
            app['ownerId'] != ownerId ||
            !kOpenInterestStatuses.contains(app['status']) ||
            RequestModel.fromJson(listing, id: requestId).isExpired) {
          throw StateError('selection-changed');
        }
        if (!canSelectInto(
          participants: participants,
          ownerId: ownerId,
          capacity: capacity,
          applicantId: applicantId,
        )) {
          return true;
        }
        txn.update(ref, {'status': status, 'rsvp': FieldValue.delete()});
        if (!participants.contains(applicantId)) {
          txn.update(listingRef, {
            'participants': [...participants, applicantId],
          });
        }
        return false;
      }
      txn.update(ref, {'status': status, 'rsvp': FieldValue.delete()});
      if (listing == null) return false;
      if ((status == ApplicationStatus.removed ||
              status == ApplicationStatus.withdrawn) &&
          participants.contains(applicantId)) {
        // Only touch the listing when the applicant actually holds
        // a spot: a no-op participants write by a non-participant
        // withdrawer would be denied by rules and fail the txn.
        txn.update(listingRef, {
          'participants': participants.where((p) => p != applicantId).toList(),
        });
      }
      if (status == 'completed' && capacity == 1) {
        // One-to-one completion closes the listing atomically with
        // the connection (group events close separately once every
        // participant is resolved).
        txn.update(listingRef, {'status': 'completed'});
      }
      return false;
    });
    if (full) throw const CapacityFullException();
    _reflectStatus([applicationId], status);
  }

  @override
  Future<void> requestChatReopen(String applicationId, String uid) async {
    await _db.collection('applications').doc(applicationId).update({
      'chatReopenState': ChatReopenState.requested,
      'chatReopenRequestedBy': uid,
      'chatReopenRequestedAtTs': FieldValue.serverTimestamp(),
      // Asking again brings the archive back into my own view.
      'archiveHiddenFor': FieldValue.arrayRemove([uid]),
    });
  }

  @override
  Future<void> respondChatReopen(String applicationId, String uid,
      {required bool accept}) async {
    final ref = _db.collection('applications').doc(applicationId);
    if (!accept) {
      await ref.update({'chatReopenState': ChatReopenState.declined});
      return;
    }
    // Accepting unhides the archive for both parties.
    final snap = await ref.get();
    final data = snap.data() ?? const {};
    await ref.update({
      'chatReopenState': ChatReopenState.open,
      'archiveHiddenFor': FieldValue.arrayRemove([
        uid,
        (data['chatReopenRequestedBy'] ?? '').toString(),
      ]),
    });
  }

  @override
  Future<void> hideChatArchive(String applicationId, String uid) async {
    await _db.collection('applications').doc(applicationId).update({
      'archiveHiddenFor': FieldValue.arrayUnion([uid]),
    });
  }
}
