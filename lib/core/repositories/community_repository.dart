import '../live_pages.dart';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../community_succession.dart';
import '../deleted_listings.dart';
import '../demo/demo_store.dart';
import '../firestore_paging.dart';
import '../pagination.dart';
import '../models/community_model.dart';
import '../models/request_model.dart';
import 'notification_repository.dart';

/// Communities: discovery list, join/leave (open or approval
/// mode, invite-code bypass), owner management, owner/moderator
/// announcements. Firestore rules enforce the same contract
/// server-side. The invite code lives in
/// communities/{id}/private/invite (owner/moderator read) because
/// the community document itself is readable by every signed-in
/// user and would leak it.
abstract class CommunityRepository {
  Stream<LoadedRows<CommunityModel>> watchCommunities();
  Stream<List<CommunityModel>> watchJoined(String uid);
  Stream<CommunityModel?> watchCommunity(String id,
      {bool confirmedOnly = false});

  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
    String joinMode = 'approval',
  });

  /// Owner edit: name / area label / description / moderators /
  /// join mode. Never touches memberIds or the invite code.
  Future<void> updateCommunity(CommunityModel community);

  /// Owner delete. Announcements are removed first (best effort);
  /// listings keep their communityId label but no longer resolve.
  Future<void> deleteCommunity(String id);

  /// Direct join: open communities, or approval communities where
  /// an approved join request exists (invite-code path). Rules
  /// deny anything else; use [requestJoin] for the full flow.
  Future<void> join(String communityId, String uid);

  /// Leaving also detaches the leaver's listings from this
  /// community (see detachListingFromCommunity).
  Future<void> leave(String communityId, String uid);

  /// Owner removes a member (and any moderator role / join
  /// request they held, so removal cannot be undone by rejoining
  /// on a stale approval).
  /// Removal also detaches the member's listings from this
  /// community (public: tag removed, stays in general feed;
  /// community-only: closed) and notifies the listing owner.
  Future<void> removeMember(String communityId, String uid,
      {String actorId = '', String actorName = ''});

  /// Full join flow. Returns true when the user is a member
  /// afterwards (open community, or valid [inviteCode] bypassing
  /// approval), false when a pending request now awaits the
  /// owner/moderators (they are notified). A wrong invite code
  /// throws instead of silently becoming a pending request.
  Future<bool> requestJoin({
    required String communityId,
    required String uid,
    required String name,
    String inviteCode = '',
  });

  /// Owner/moderator queue (pending + rejected, newest first).
  Stream<List<CommunityJoinRequest>> watchJoinRequests(String communityId);

  /// The caller's own request state, if any.
  Stream<CommunityJoinRequest?> watchMyJoinRequest(
      String communityId, String uid);

  /// Owner/moderator decision. Approve adds the member and
  /// notifies them; reject keeps a rejected request the user can
  /// withdraw and retry, and notifies them.
  Future<void> approveJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  });
  Future<void> rejectJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  });

  /// Requester withdraws their own pending/rejected request.
  Future<void> cancelJoinRequest(String communityId, String uid);

  /// Owner/moderator only: current invite code ('' when disabled
  /// or not readable by the caller).
  Future<String> getInviteCode(String communityId);

  /// Owner/moderator: mint a fresh code, invalidating the old.
  Future<String> regenerateInviteCode(String communityId);

  /// Owner/moderator: disable invite-code joining.
  Future<void> disableInviteCode(String communityId);

  Stream<List<CommunityAnnouncement>> watchAnnouncements(String communityId);

  /// Listings tagged with this community, newest first, queried
  /// directly by communityId. The community page must not reuse
  /// the capped/merged home feed: a community listing beyond the
  /// feed cap (or in a slower sub-query) vanished from its own
  /// community page, including the owner's own listings.
  Stream<List<RequestModel>> watchCommunityListings(String communityId);

  /// Cursor pagination for [watchCommunityListings].
  bool hasMoreCommunityListings(String communityId);
  Future<void> loadMoreCommunityListings(String communityId);

  /// The owner is deleting their account: transfer ownership to
  /// the longest-standing moderator/member (notifying them and
  /// the other members), or delete the community when the owner
  /// was its only member (listings detached first). Returns the
  /// successor uid, or '' when the community was deleted / the
  /// caller was not the owner. See community_succession.dart.
  Future<String> handleOwnerAccountDeletion({
    required String communityId,
    required String ownerId,
    required String ownerName,
  });

  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  });

  Future<void> deleteAnnouncement(String communityId, String announcementId);

  factory CommunityRepository.create() => DemoStore.instance.demoMode
      ? DemoCommunityRepository()
      : CommunityRepositoryImpl();
}

class CommunityRepositoryImpl implements CommunityRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _communities =>
      _db.collection('communities');

  DocumentReference<Map<String, dynamic>> _inviteDoc(String communityId) =>
      _communities.doc(communityId).collection('private').doc('invite');

  CollectionReference<Map<String, dynamic>> _joinRequests(String communityId) =>
      _communities.doc(communityId).collection('joinRequests');

  Future<void> _notify({
    required String recipientId,
    required String type,
    required String actorId,
    required String actorName,
    required CommunityModel community,
    String? dedupeKey,
  }) {
    return NotificationRepository.create().notify(
      recipientId: recipientId,
      type: type,
      actorId: actorId,
      actorName: actorName,
      listingId: community.id,
      listingTitle: community.name,
      dedupeKey: dedupeKey,
    );
  }

  @override
  Stream<LoadedRows<CommunityModel>> watchCommunities() =>
      firestorePages<CommunityModel>(_communities,
          (data, id) => CommunityModel.fromJson(data, id: id), (c) => c.id);

  @override
  Stream<List<CommunityModel>> watchJoined(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    return _communities
        .where(Filter.or(Filter('ownerId', isEqualTo: uid),
            Filter('memberIds', arrayContains: uid)))
        .snapshots()
        .map((snap) => [
              for (final doc in snap.docs)
                CommunityModel.fromJson(doc.data(), id: doc.id)
            ]);
  }

  @override
  Stream<CommunityModel?> watchCommunity(String id,
      {bool confirmedOnly = false}) {
    // doc('') throws ArgumentError synchronously; an empty id
    // (public listing, no community) simply has no community.
    if (id.isEmpty) return Stream<CommunityModel?>.value(null);
    return _communities
        .doc(id)
        .snapshots(includeMetadataChanges: confirmedOnly)
        .map((doc) {
      if (confirmedOnly &&
          (doc.metadata.isFromCache || doc.metadata.hasPendingWrites)) {
        return null;
      }
      return doc.exists
          ? CommunityModel.fromJson(doc.data() ?? {}, id: doc.id)
          : null;
    });
  }

  @override
  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
    String joinMode = 'approval',
  }) async {
    final doc = _communities.doc();
    var community = CommunityModel(
      id: doc.id,
      name: name.trim(),
      areaLabel: areaLabel.trim(),
      description: description.trim(),
      ownerId: ownerId,
      ownerName: ownerName,
      memberIds: [ownerId],
      createdAt: DateTime.now(),
      joinMode: joinMode,
    );
    await doc.set(community.toJson()
      ..remove('id')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    // Invite code second: rules verify ownership against the
    // community doc, which must exist first. Best effort — the
    // owner can regenerate from the community screen.
    try {
      final code = generateInviteCode();
      await _inviteDoc(doc.id).set({
        'code': code,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      community = community.copyWith(inviteCode: code);
    } catch (_) {}
    return community;
  }

  @override
  Future<void> updateCommunity(CommunityModel community) async {
    // memberIds is managed by join/leave; an owner edit form must
    // never overwrite the live member list with a stale copy.
    await _communities.doc(community.id).update({
      'name': community.name.trim(),
      'areaLabel': community.areaLabel.trim(),
      'description': community.description.trim(),
      'moderatorIds': community.moderatorIds,
      'joinMode': community.joinMode,
    });
  }

  @override
  Future<void> deleteCommunity(String id) async {
    // Detach tagged listings first, while membership still
    // holds: public ones untag, community-only ones close --
    // otherwise they would point at a deleted community and
    // become unreadable to everyone but their owner. Paged so a
    // community with more listings than one batch still detaches
    // completely instead of silently orphaning the rest.
    try {
      final docs = await pagedDocs(
          _db.collection('requests').where('communityId', isEqualTo: id));
      final listings =
          docs.map((d) => RequestModel.fromJson(d.data(), id: d.id)).toList();
      for (var i = 0; i < listings.length; i += 400) {
        final batch = _db.batch();
        _detachListings(
            batch, listings.sublist(i, (i + 400).clamp(0, listings.length)));
        await batch.commit();
      }
    } catch (_) {}
    // Chat photo/file bytes live outside the community doc
    // (chatPhotos/chatFiles, keyed by message id, never
    // listable), so collect the media message ids before the
    // messages themselves are deleted. Admin delete rights cover
    // other people's media; owner/mod rights cover the rest.
    try {
      final messages =
          await pagedDocs(_communities.doc(id).collection('messages'));
      final media = messages.where((d) {
        final kind = (d.data()['kind'] ?? 'text').toString();
        return kind == 'photo' || kind == 'file';
      }).toList();
      for (var i = 0; i < media.length; i += 200) {
        final batch = _db.batch();
        for (final d in media.sublist(i, (i + 200).clamp(0, media.length))) {
          final kind = (d.data()['kind'] ?? '').toString();
          batch.delete(_db
              .collection(kind == 'photo' ? 'chatPhotos' : 'chatFiles')
              .doc(d.id));
        }
        await batch.commit();
      }
    } catch (_) {}
    // Best-effort subcollection cleanup first (owner/mod/admin
    // delete rights cover it while the community still exists);
    // the community delete itself must not be blocked by
    // leftovers.
    for (final sub in ['announcements', 'messages', 'joinRequests']) {
      try {
        final docs = await pagedDocs(_communities.doc(id).collection(sub));
        for (var i = 0; i < docs.length; i += 400) {
          final batch = _db.batch();
          for (final d in docs.sublist(i, (i + 400).clamp(0, docs.length))) {
            batch.delete(d.reference);
          }
          await batch.commit();
        }
      } catch (_) {}
    }
    try {
      await _inviteDoc(id).delete();
    } catch (_) {}
    await _communities.doc(id).delete();
  }

  @override
  Future<String> handleOwnerAccountDeletion({
    required String communityId,
    required String ownerId,
    required String ownerName,
  }) async {
    final snap = await _communities.doc(communityId).get();
    if (!snap.exists) return '';
    final community = CommunityModel.fromJson(snap.data() ?? {}, id: snap.id);
    if (community.ownerId != ownerId) return '';
    final successor = communitySuccessor(community);
    if (successor == null) {
      // Owner was the only member: delete the community (tagged
      // listings detached, subcollections removed) instead of
      // leaving it owned by an erased account.
      await deleteCommunity(communityId);
      return '';
    }
    var successorName = '';
    try {
      final user = await _db.collection('users').doc(successor).get();
      successorName = (user.data()?['name'] ?? '').toString();
    } catch (_) {}
    // Notify before the transfer write: rules verify the actor is
    // still the current owner and recipients are members, with
    // the deterministic id pinned so each person is told once.
    // A member who blocked the departing owner simply does not
    // get the notice (blocked actors cannot notify).
    await _notify(
      recipientId: successor,
      type: NotificationType.communityOwnershipTransferred,
      actorId: ownerId,
      actorName: ownerName,
      community: community,
      dedupeKey:
          '${NotificationType.communityOwnershipTransferred}_${community.id}_$ownerId',
    );
    for (final member
        in ownershipNoticeRecipients(community, successorId: successor)) {
      await _notify(
        recipientId: member,
        type: NotificationType.communityOwnerChanged,
        actorId: ownerId,
        actorName: ownerName,
        community: community,
        dedupeKey:
            '${NotificationType.communityOwnerChanged}_${community.id}_$ownerId',
      );
    }
    final transferred = transferCommunityOwnership(community,
        successorId: successor, successorName: successorName);
    await _communities.doc(communityId).update({
      'ownerId': transferred.ownerId,
      'ownerName': transferred.ownerName,
      'memberIds': transferred.memberIds,
      'moderatorIds': transferred.moderatorIds,
    });
    return successor;
  }

  @override
  Future<void> join(String communityId, String uid) async {
    await _communities.doc(communityId).update({
      'memberIds': FieldValue.arrayUnion([uid]),
    });
  }

  /// The member's listings tagged with this community, queried
  /// while membership still holds (rules list access) and
  /// filtered to the owner client-side. Bounded like the feed.
  Future<List<RequestModel>> _memberListings(
      String communityId, String uid) async {
    try {
      final snap = await _db
          .collection('requests')
          .where('communityId', isEqualTo: communityId)
          .orderBy('createdAt', descending: true)
          .limit(300)
          .get();
      return snap.docs
          .map((d) => RequestModel.fromJson(d.data(), id: d.id))
          .where((r) => r.ownerId == uid)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void _detachListings(WriteBatch batch, List<RequestModel> listings) {
    for (final listing in listings) {
      final detached = detachListingFromCommunity(listing);
      batch.update(_db.collection('requests').doc(listing.id), {
        'communityId': '',
        'communityName': '',
        'visibility': detached.visibility,
        'status': detached.status,
      });
    }
  }

  @override
  Future<void> leave(String communityId, String uid) async {
    final listings = await _memberListings(communityId, uid);
    final batch = _db.batch();
    batch.update(_communities.doc(communityId), {
      'memberIds': FieldValue.arrayRemove([uid]),
      'moderatorIds': FieldValue.arrayRemove([uid]),
    });
    // No stale approval left behind to rejoin on.
    batch.delete(_joinRequests(communityId).doc(uid));
    _detachListings(batch, listings);
    await batch.commit();
  }

  @override
  Future<void> removeMember(String communityId, String uid,
      {String actorId = '', String actorName = ''}) async {
    final listings = await _memberListings(communityId, uid);
    final batch = _db.batch();
    batch.update(_communities.doc(communityId), {
      'memberIds': FieldValue.arrayRemove([uid]),
      'moderatorIds': FieldValue.arrayRemove([uid]),
    });
    batch.delete(_joinRequests(communityId).doc(uid));
    _detachListings(batch, listings);
    await batch.commit();
    if (listings.isNotEmpty) {
      // Tell the owner what happened to their listings.
      try {
        final snap = await _communities.doc(communityId).get();
        final community =
            CommunityModel.fromJson(snap.data() ?? {}, id: communityId);
        await _notify(
          recipientId: uid,
          type: NotificationType.communityListingRemoved,
          actorId: actorId,
          actorName: actorName,
          community: community,
          dedupeKey: 'community_listing_removed_${communityId}_$uid',
        );
      } catch (_) {}
    }
  }

  @override
  Future<bool> requestJoin({
    required String communityId,
    required String uid,
    required String name,
    String inviteCode = '',
  }) async {
    final snap = await _communities.doc(communityId).get();
    if (!snap.exists) throw StateError('community-not-found');
    final community = CommunityModel.fromJson(snap.data() ?? {}, id: snap.id);
    if (community.isMember(uid)) return true;
    final code = normalizeInviteCode(inviteCode);
    if (!community.isApproval) {
      // Open community: join directly even when a stale invite
      // link carried a code (the code may since have been
      // rotated/disabled; verifying it would fail the join).
      await join(communityId, uid);
      return true;
    }
    // Clear a previous rejected request so the create below is a
    // fresh document (rules key the request by uid).
    final requestRef = _joinRequests(communityId).doc(uid);
    final existing = await requestRef.get();
    if (existing.exists) {
      final status = (existing.data()?['status'] ?? '').toString();
      if (status == 'pending' && code.isEmpty) return false;
      await requestRef.delete();
    }
    await requestRef.set({
      'uid': uid,
      'name': name,
      // A valid code is verified by the rules against the private
      // invite doc; only then may the request be born approved.
      // A wrong code makes the whole create fail.
      'status': code.isEmpty ? 'pending' : 'approved',
      'inviteCode': code,
      'createdAt': DateTime.now().toIso8601String(),
      'createdAtTs': FieldValue.serverTimestamp(),
    });
    if (code.isNotEmpty) {
      // Join and consume the approval atomically.
      final batch = _db.batch();
      batch.update(_communities.doc(communityId), {
        'memberIds': FieldValue.arrayUnion([uid]),
      });
      batch.delete(requestRef);
      await batch.commit();
      return true;
    }
    for (final leader in {community.ownerId, ...community.moderatorIds}) {
      await _notify(
        recipientId: leader,
        type: NotificationType.communityJoinRequest,
        actorId: uid,
        actorName: name,
        community: community,
      );
    }
    return false;
  }

  @override
  Stream<List<CommunityJoinRequest>> watchJoinRequests(String communityId) {
    return _joinRequests(communityId)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CommunityJoinRequest.fromJson(d.data(), id: d.id))
            .toList());
  }

  @override
  Stream<CommunityJoinRequest?> watchMyJoinRequest(
      String communityId, String uid) {
    if (uid.isEmpty) return Stream.value(null);
    return _joinRequests(communityId).doc(uid).snapshots().map((doc) =>
        doc.exists
            ? CommunityJoinRequest.fromJson(doc.data() ?? {}, id: doc.id)
            : null);
  }

  Future<CommunityModel> _communityOrThrow(String communityId) async {
    final snap = await _communities.doc(communityId).get();
    if (!snap.exists) throw StateError('community-not-found');
    return CommunityModel.fromJson(snap.data() ?? {}, id: snap.id);
  }

  @override
  Future<void> approveJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  }) async {
    final community = await _communityOrThrow(communityId);
    final batch = _db.batch();
    batch.update(_communities.doc(communityId), {
      'memberIds': FieldValue.arrayUnion([requesterId]),
    });
    batch.delete(_joinRequests(communityId).doc(requesterId));
    await batch.commit();
    await _notify(
      recipientId: requesterId,
      type: NotificationType.communityJoinApproved,
      actorId: actorId,
      actorName: actorName,
      community: community,
    );
  }

  @override
  Future<void> rejectJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  }) async {
    final community = await _communityOrThrow(communityId);
    await _joinRequests(communityId)
        .doc(requesterId)
        .update({'status': 'rejected'});
    await _notify(
      recipientId: requesterId,
      type: NotificationType.communityJoinRejected,
      actorId: actorId,
      actorName: actorName,
      community: community,
    );
  }

  @override
  Future<void> cancelJoinRequest(String communityId, String uid) async {
    await _joinRequests(communityId).doc(uid).delete();
  }

  @override
  Future<String> getInviteCode(String communityId) async {
    try {
      final doc = await _inviteDoc(communityId).get();
      return (doc.data()?['code'] ?? '').toString();
    } catch (_) {
      return '';
    }
  }

  @override
  Future<String> regenerateInviteCode(String communityId) async {
    final code = generateInviteCode();
    await _inviteDoc(communityId).set({
      'code': code,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return code;
  }

  @override
  Future<void> disableInviteCode(String communityId) async {
    await _inviteDoc(communityId).delete();
  }

  // Shared paging state per community, same pattern as the feed:
  // live first page + cursor pages fetched on demand, merged
  // into one broadcast stream.
  final Map<String, _CommunityListings> _listingsState = {};

  @override
  Stream<List<RequestModel>> watchCommunityListings(String communityId) {
    final state = _listingsState.putIfAbsent(
        communityId, () => _CommunityListings(_db, communityId));
    return state.watch();
  }

  @override
  bool hasMoreCommunityListings(String communityId) =>
      _listingsState[communityId]?.hasMore ?? false;

  @override
  Future<void> loadMoreCommunityListings(String communityId) async {
    await _listingsState[communityId]?.loadMore();
  }

  @override
  Stream<List<CommunityAnnouncement>> watchAnnouncements(String communityId) {
    return _communities
        .doc(communityId)
        .collection('announcements')
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CommunityAnnouncement.fromJson(d.data(),
                id: d.id, communityId: communityId))
            .toList());
  }

  @override
  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  }) async {
    final doc = _communities.doc(communityId).collection('announcements').doc();
    final announcement = CommunityAnnouncement(
      id: doc.id,
      communityId: communityId,
      authorId: authorId,
      authorName: authorName,
      title: title.trim(),
      body: body.trim(),
      createdAt: DateTime.now(),
    );
    await doc.set(announcement.toJson()
      ..remove('id')
      ..remove('communityId')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
  }

  @override
  Future<void> deleteAnnouncement(
      String communityId, String announcementId) async {
    await _communities
        .doc(communityId)
        .collection('announcements')
        .doc(announcementId)
        .delete();
  }
}

class _CommunityListings {
  _CommunityListings(this._db, this.communityId);

  final FirebaseFirestore _db;
  final String communityId;
  StreamController<List<RequestModel>>? _controller;
  List<RequestModel> _live = const [];
  final Map<String, RequestModel> _retained = {};
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _exhausted = false;
  bool _loadingMore = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  List<RequestModel> _lastEmitted = const [];
  bool _answered = false;

  bool get hasMore => !_exhausted;

  Query<Map<String, dynamic>> get _ordered => _db
      .collection('requests')
      .where('communityId', isEqualTo: communityId)
      .orderBy('createdAt', descending: true);

  void _emit() {
    final controller = _controller;
    if (controller == null || controller.isClosed || !_answered) return;
    _retained.removeWhere((id, _) => DeletedListings.contains(id));
    _lastEmitted = mergePaged(
      [_retained.values, _live],
      idOf: (r) => r.id,
      createdAtOf: (r) => r.createdAt,
    ).where((r) => !DeletedListings.contains(r.id)).toList();
    controller.add(_lastEmitted);
  }

  Stream<List<RequestModel>> watch() {
    final existing = _controller;
    if (existing != null && !existing.isClosed) {
      return Stream.multi((listener) {
        if (_answered) listener.add(_lastEmitted);
        final sub = existing.stream.listen(listener.add,
            onError: listener.addError, onDone: listener.close);
        listener.onCancel = sub.cancel;
      });
    }
    late StreamController<List<RequestModel>> controller;
    controller = StreamController<List<RequestModel>>.broadcast(
      onListen: () {
        if (_sub != null) return;
        _sub = _ordered.limit(PageSizes.communityListings).snapshots().listen(
            (snap) {
          final next = snap.docs
              .map((d) => RequestModel.fromJson(d.data(), id: d.id))
              .toList();
          for (final pushed in pushedOutOfLivePage(_live, next,
              pageSize: PageSizes.communityListings, idOf: (r) => r.id)) {
            _retained[pushed.id] = pushed;
          }
          _live = next;
          if (snap.docs.isNotEmpty && _cursor == null) {
            _cursor = snap.docs.last;
          }
          if (snap.docs.length < PageSizes.communityListings) {
            _exhausted = true;
          }
          _answered = true;
          _emit();
        }, onError: (_) {
          _exhausted = true;
          _answered = true;
          _emit();
        });
      },
      onCancel: () {
        _sub?.cancel();
        _sub = null;
        _live = const [];
        _retained.clear();
        _cursor = null;
        _exhausted = false;
        _answered = false;
      },
    );
    _controller = controller;
    return controller.stream;
  }

  Future<void> loadMore() async {
    if (_loadingMore || _exhausted || _cursor == null) return;
    _loadingMore = true;
    try {
      final snap = await _ordered
          .startAfterDocument(_cursor!)
          .limit(PageSizes.communityListings)
          .get();
      for (final d in snap.docs) {
        final model = RequestModel.fromJson(d.data(), id: d.id);
        _retained[model.id] = model;
      }
      if (snap.docs.isNotEmpty) _cursor = snap.docs.last;
      if (pageExhausted(
          fetched: snap.docs.length, pageSize: PageSizes.communityListings)) {
        _exhausted = true;
      }
      _emit();
    } catch (_) {
      // Stay unexhausted; the next show-more retries.
    } finally {
      _loadingMore = false;
    }
  }
}

/// Demo mirror: same contract against [DemoStore] local data.
class DemoCommunityRepository implements CommunityRepository {
  final _store = DemoStore.instance;

  @override
  Stream<LoadedRows<CommunityModel>> watchCommunities() =>
      localPages<CommunityModel>(_store.changes, () => _store.communities,
          (c) => c.id, (c) => c.createdAt);

  @override
  Stream<List<CommunityModel>> watchJoined(String uid) async* {
    List<CommunityModel> current() =>
        _store.communities.where((c) => c.isMember(uid)).toList();
    yield current();
    await for (final _ in _store.changes) {
      yield current();
    }
  }

  @override
  Stream<CommunityModel?> watchCommunity(String id,
      {bool confirmedOnly = false}) async* {
    CommunityModel? find() {
      for (final c in _store.communities) {
        if (c.id == id) return c;
      }
      return null;
    }

    yield find();
    await for (final _ in _store.changes) {
      yield find();
    }
  }

  @override
  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
    String joinMode = 'approval',
  }) async {
    return _store.addCommunity(
      ownerId: ownerId,
      ownerName: ownerName,
      name: name,
      areaLabel: areaLabel,
      description: description,
      joinMode: joinMode,
    );
  }

  @override
  Future<void> updateCommunity(CommunityModel community) async =>
      _store.updateCommunity(community);

  @override
  Future<void> deleteCommunity(String id) async => _store.deleteCommunity(id);

  @override
  Future<String> handleOwnerAccountDeletion({
    required String communityId,
    required String ownerId,
    required String ownerName,
  }) async =>
      _store.handleOwnerAccountDeletion(communityId, ownerId,
          ownerName: ownerName);

  @override
  bool hasMoreCommunityListings(String communityId) => false;

  @override
  Future<void> loadMoreCommunityListings(String communityId) async {}

  @override
  Future<void> join(String communityId, String uid) async =>
      _store.joinCommunity(communityId, uid);

  @override
  Future<void> leave(String communityId, String uid) async =>
      _store.leaveCommunity(communityId, uid);

  @override
  Future<void> removeMember(String communityId, String uid,
          {String actorId = '', String actorName = ''}) async =>
      _store.removeCommunityMember(communityId, uid,
          actorId: actorId, actorName: actorName);

  @override
  Future<bool> requestJoin({
    required String communityId,
    required String uid,
    required String name,
    String inviteCode = '',
  }) async =>
      _store.requestJoinCommunity(
        communityId: communityId,
        uid: uid,
        name: name,
        inviteCode: inviteCode,
      );

  @override
  Stream<List<CommunityJoinRequest>> watchJoinRequests(
      String communityId) async* {
    yield _store.joinRequestsOf(communityId);
    await for (final _ in _store.changes) {
      yield _store.joinRequestsOf(communityId);
    }
  }

  @override
  Stream<CommunityJoinRequest?> watchMyJoinRequest(
      String communityId, String uid) async* {
    CommunityJoinRequest? mine() {
      for (final r in _store.joinRequestsOf(communityId)) {
        if (r.uid == uid) return r;
      }
      return null;
    }

    yield mine();
    await for (final _ in _store.changes) {
      yield mine();
    }
  }

  @override
  Future<void> approveJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  }) async =>
      _store.approveJoinRequest(communityId, requesterId,
          actorId: actorId, actorName: actorName);

  @override
  Future<void> rejectJoinRequest({
    required String communityId,
    required String requesterId,
    required String actorId,
    String actorName = '',
  }) async =>
      _store.rejectJoinRequest(communityId, requesterId,
          actorId: actorId, actorName: actorName);

  @override
  Future<void> cancelJoinRequest(String communityId, String uid) async =>
      _store.cancelJoinRequest(communityId, uid);

  @override
  Future<String> getInviteCode(String communityId) async =>
      _store.inviteCodeOf(communityId);

  @override
  Future<String> regenerateInviteCode(String communityId) async =>
      _store.regenerateInviteCode(communityId);

  @override
  Future<void> disableInviteCode(String communityId) async =>
      _store.setInviteCode(communityId, '');

  @override
  Stream<List<RequestModel>> watchCommunityListings(String communityId) async* {
    List<RequestModel> current() {
      final community = _store.communityById(communityId);
      final mine = community != null && community.isMember(DemoStore.demoUid);
      return _store.requests
          .where((r) =>
              r.communityId == communityId &&
              (!r.isCommunityOnly || mine || r.ownerId == DemoStore.demoUid))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    yield current();
    await for (final _ in _store.changes) {
      yield current();
    }
  }

  @override
  Stream<List<CommunityAnnouncement>> watchAnnouncements(
      String communityId) async* {
    yield _store.announcementsOf(communityId);
    await for (final _ in _store.changes) {
      yield _store.announcementsOf(communityId);
    }
  }

  @override
  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  }) async {
    _store.addAnnouncement(
      communityId: communityId,
      authorId: authorId,
      authorName: authorName,
      title: title,
      body: body,
    );
  }

  @override
  Future<void> deleteAnnouncement(
          String communityId, String announcementId) async =>
      _store.deleteAnnouncement(communityId, announcementId);
}
