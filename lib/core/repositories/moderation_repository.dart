import 'package:cloud_firestore/cloud_firestore.dart';

import '../deleted_listings.dart';
import '../demo/demo_store.dart';
import '../metrics.dart';
import '../models/community_model.dart';
import '../models/request_model.dart';
import '../models/user_model.dart';
import '../models/warning_model.dart';
import 'listing_cascade.dart';

/// One filed report (moderation view).
class ReportEntry {
  final String id;
  final String listingId;
  final String ownerId;
  final String reporterId;
  final String reason;
  final String status; // open | reviewed | dismissed
  final DateTime? createdAt;
  // Exact moderation target: listing | photo | message | rating |
  // user, plus scope/scopeId locating a reported message's thread.
  final String targetType;
  final String targetId;
  final String scope;
  final String scopeId;

  const ReportEntry({
    required this.id,
    required this.listingId,
    required this.ownerId,
    required this.reporterId,
    required this.reason,
    required this.status,
    this.createdAt,
    this.targetType = 'listing',
    this.targetId = '',
    this.scope = '',
    this.scopeId = '',
  });
}

/// Moderation: report queue, listing removal, bans.
///
/// Real mode is gated by Firestore rules: only uids with an
/// `admins/{uid}` doc (created in the Firebase console) can read
/// reports, delete other people's listings or write `banned/{uid}`.
/// Demo mode mirrors the data locally, but the moderation entry is
/// not exposed in demo Settings: only a real signed-in admin sees it.
class ModerationRepository {
  final bool _demo;
  ModerationRepository({bool? demo})
      : _demo = demo ?? DemoStore.instance.demoMode;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Future<bool> isAdmin(String uid) async {
    // Demo never counts as admin: no moderation entry in demo mode.
    if (_demo || uid.isEmpty) return false;
    try {
      final doc = await _db.collection('admins').doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Stream<List<ReportEntry>> watchReports() {
    if (_demo) {
      final store = DemoStore.instance;
      List<ReportEntry> current() => store.reports
          .map((r) => ReportEntry(
                id: (r['id'] ?? '').toString(),
                listingId: (r['listingId'] ?? '').toString(),
                ownerId: (r['ownerId'] ?? '').toString(),
                reporterId: (r['reporterId'] ?? '').toString(),
                reason: (r['reason'] ?? 'other').toString(),
                status: (r['status'] ?? 'open').toString(),
                createdAt: DateTime.tryParse((r['createdAt'] ?? '').toString()),
                targetType: (r['targetType'] ?? 'listing').toString(),
                targetId: (r['targetId'] ?? r['listingId'] ?? '').toString(),
                scope: (r['scope'] ?? '').toString(),
                scopeId: (r['scopeId'] ?? '').toString(),
              ))
          .toList()
        ..sort((a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      return Stream.multi((controller) {
        controller.add(current());
        final sub = store.changes.listen((_) => controller.add(current()));
        controller.onCancel = sub.cancel;
      });
    }
    return _db
        .collection('reports')
        .orderBy('createdAt', descending: true)
        .limit(200)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = d.data();
              final ts = data['createdAt'];
              return ReportEntry(
                id: d.id,
                listingId: (data['listingId'] ?? '').toString(),
                ownerId: (data['ownerId'] ?? '').toString(),
                reporterId: (data['reporterId'] ?? '').toString(),
                reason: (data['reason'] ?? 'other').toString(),
                status: (data['status'] ?? 'open').toString(),
                createdAt: ts is Timestamp ? ts.toDate() : null,
                targetType: (data['targetType'] ?? 'listing').toString(),
                targetId:
                    (data['targetId'] ?? data['listingId'] ?? '').toString(),
                scope: (data['scope'] ?? '').toString(),
                scopeId: (data['scopeId'] ?? '').toString(),
              );
            }).toList());
  }

  Future<void> setReportStatus(String id, String status) async {
    if (_demo) {
      DemoStore.instance.updateReportStatus(id, status);
      return;
    }
    await _db.collection('reports').doc(id).update({
      'status': status,
      'reviewedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Bulk resolve: one batched write per 400 reports (Firestore
  /// batch limit is 500). Returns how many were updated.
  Future<int> setReportStatuses(Iterable<String> ids, String status) async {
    final unique = ids.toSet().toList();
    if (unique.isEmpty) return 0;
    if (_demo) {
      DemoStore.instance.updateReportStatuses(unique, status);
      return unique.length;
    }
    for (var i = 0; i < unique.length; i += 400) {
      final batch = _db.batch();
      for (final id in unique.skip(i).take(400)) {
        batch.update(_db.collection('reports').doc(id), {
          'status': status,
          'reviewedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
    return unique.length;
  }

  ReportEntry _entryFrom(String id, Map<String, dynamic> data) {
    final ts = data['createdAt'];
    return ReportEntry(
      id: id,
      listingId: (data['listingId'] ?? '').toString(),
      ownerId: (data['ownerId'] ?? '').toString(),
      reporterId: (data['reporterId'] ?? '').toString(),
      reason: (data['reason'] ?? 'other').toString(),
      status: (data['status'] ?? 'open').toString(),
      createdAt: ts is Timestamp
          ? ts.toDate()
          : DateTime.tryParse((ts ?? '').toString()),
      targetType: (data['targetType'] ?? 'listing').toString(),
      targetId: (data['targetId'] ?? data['listingId'] ?? '').toString(),
      scope: (data['scope'] ?? '').toString(),
      scopeId: (data['scopeId'] ?? '').toString(),
    );
  }

  /// Report history for one field (ownerId / reporterId /
  /// listingId), newest first. Equality query only + client sort,
  /// so no composite index is needed; capped at 100.
  Future<List<ReportEntry>> reportHistory(String field, String value) async {
    if (value.isEmpty) return const [];
    if (_demo) {
      final list = DemoStore.instance.reports
          .where((r) => (r[field] ?? '').toString() == value)
          .map((r) => _entryFrom((r['id'] ?? '').toString(), r))
          .toList()
        ..sort((a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      return list.take(100).toList();
    }
    final snap = await _db
        .collection('reports')
        .where(field, isEqualTo: value)
        .limit(100)
        .get();
    return snap.docs.map((d) => _entryFrom(d.id, d.data())).toList()
      ..sort((a, b) =>
          (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  }

  /// Warnings for a user, newest first. Admin read (rules also
  /// let the user read their own); count is moderation-only UI.
  Future<List<WarningEntry>> warningsFor(String uid) async {
    if (uid.isEmpty) return const [];
    if (_demo) return DemoStore.instance.warningsFor(uid);
    final snap = await _db
        .collection('users')
        .doc(uid)
        .collection('warnings')
        .limit(100)
        .get();
    return snap.docs.map((d) {
      final data = Map<String, dynamic>.of(d.data());
      final ts = data['createdAt'];
      if (ts is Timestamp) data['createdAt'] = ts.toDate();
      return WarningEntry.fromJson(data, id: d.id, userId: uid);
    }).toList()
      ..sort((a, b) =>
          (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  }

  /// Sends an admin warning: the warning record and the user's
  /// admin_warning notification land in one batch, so a warning
  /// is never stored without being delivered (or vice versa).
  Future<void> warnUser({
    required String uid,
    required String adminId,
    required String reason,
    String note = '',
    String reportId = '',
    String listingId = '',
  }) async {
    final trimmedNote = String.fromCharCodes(note.trim().runes.take(500));
    if (_demo) {
      DemoStore.instance.addWarning(
        userId: uid,
        adminId: adminId.isEmpty ? 'demo-admin' : adminId,
        reason: reason,
        note: trimmedNote,
        reportId: reportId,
        listingId: listingId,
      );
      return;
    }
    final userDoc = _db.collection('users').doc(uid);
    final warningRef = userDoc.collection('warnings').doc();
    final batch = _db.batch();
    batch.set(warningRef, {
      'adminId': adminId,
      'reason': reason,
      'note': trimmedNote,
      'reportId': reportId,
      'listingId': listingId,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch
        .set(userDoc.collection('notifications').doc('warn_${warningRef.id}'), {
      'type': NotificationType.adminWarning,
      'actorId': adminId,
      'actorName': 'Elver',
      'listingId': listingId,
      'listingTitle': '',
      'applicationId': '',
      'stars': 0,
      'warningReason': reason,
      'warningNote': trimmedNote,
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  /// Report-based admin access: writes the adminAccess grant
  /// (audit log entry) that unlocks reading this specific
  /// reported listing/community context. Rules verify the report
  /// references the target. Refreshes lastAccessAt on repeat.
  Future<void> grantAdminAccess({
    required String adminUid,
    required String reportId,
    required String targetType, // listing | community
    required String targetId,
    String communityId = '',
    String action = 'view',
  }) async {
    if (_demo || adminUid.isEmpty || targetId.isEmpty) return;
    final ref = _db
        .collection('adminAccess')
        .doc('${adminUid}_${targetType}_$targetId');
    try {
      await ref.set({
        'adminUid': adminUid,
        'reportId': reportId,
        'targetType': targetType,
        'targetId': targetId,
        'communityId': communityId,
        'action': action,
        'createdAt': FieldValue.serverTimestamp(),
        'lastAccessAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Existing grant by this admin: refresh the audit stamp.
      await ref.update({
        'lastAccessAt': FieldValue.serverTimestamp(),
        'reportId': reportId,
        'action': action,
      });
    }
  }

  /// Audit log of admin accesses (moderation screen).
  Stream<List<Map<String, dynamic>>> watchAdminAudit() {
    if (_demo) return Stream.value(const []);
    return _db
        .collection('adminAccess')
        .orderBy('lastAccessAt', descending: true)
        .limit(100)
        .snapshots()
        .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
  }

  /// Fetches one listing by id (after grantAdminAccess).
  Future<RequestModel?> fetchListing(String listingId) async {
    if (_demo) {
      for (final r in DemoStore.instance.requests) {
        if (r.id == listingId) return r;
      }
      return null;
    }
    final doc = await _db.collection('requests').doc(listingId).get();
    if (!doc.exists) return null;
    return RequestModel.fromJson(doc.data() ?? {}, id: doc.id);
  }

  /// Removes a listing with its applications, chats and photo
  /// (moderation cascade; admin rules allow deleting all of it).
  Future<void> deleteListing(String listingId) async {
    DeletedListings.mark(listingId);
    if (_demo) {
      DemoStore.instance.deleteRequest(listingId);
      return;
    }
    await deleteListingCascade(_db, listingId,
        deleterUid: '', isModerator: true);
  }

  /// Removes a reported listing photo and clears the listing's
  /// hasPhoto flag (admin rules allow exactly that flag flip).
  Future<void> deleteListingPhoto(String listingId) async {
    if (_demo) {
      DemoStore.instance.deleteListingPhotoById(listingId);
      return;
    }
    await _db.collection('listingPhotos').doc(listingId).delete();
    try {
      await _db
          .collection('requests')
          .doc(listingId)
          .update({'hasPhoto': false, 'photoCount': 0});
    } catch (_) {}
  }

  /// Removes a reported message and its chat-photo/file bytes, if any.
  Future<void> deleteMessage({
    required String scope,
    required String scopeId,
    required String messageId,
  }) async {
    if (_demo) {
      DemoStore.instance.deleteMessageById(scope, scopeId, messageId);
      return;
    }
    try {
      await _db.collection('chatPhotos').doc(messageId).delete();
    } catch (_) {}
    try {
      await _db.collection('chatFiles').doc(messageId).delete();
    } catch (_) {}
    final messages = switch (scope) {
      'group' =>
        _db.collection('requests').doc(scopeId).collection('groupMessages'),
      'community' =>
        _db.collection('communities').doc(scopeId).collection('messages'),
      _ => _db.collection('applications').doc(scopeId).collection('messages'),
    };
    await messages.doc(messageId).delete();
  }

  /// Removes a reported rating.
  Future<void> deleteRating(String ratingId) async {
    if (_demo) {
      DemoStore.instance.deleteRatingById(ratingId);
      return;
    }
    await _db.collection('ratings').doc(ratingId).delete();
  }

  Future<bool> isBanned(String uid) async {
    if (_demo) return DemoStore.instance.isBannedUser(uid);
    try {
      final doc = await _db.collection('banned').doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Future<void> banUser(String uid, String name) async {
    if (_demo) {
      DemoStore.instance.banUser(uid, name);
      return;
    }
    await _db.collection('banned').doc(uid).set({
      'name': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unbanUser(String uid) async {
    if (_demo) {
      DemoStore.instance.unbanUser(uid);
      return;
    }
    await _db.collection('banned').doc(uid).delete();
  }

  /// Load only on demand. Share reads across the overview and communities.
  /// One sentinel document distinguishes an exact limit from truncation.
  Future<PilotMetrics> loadMetrics() async {
    if (_demo) {
      final store = DemoStore.instance;
      return computePilotMetrics(
        users: [store.demoUser()],
        listings: store.requests,
        applications: store.applications,
        communities: [
          for (final c in store.communities)
            (id: c.id, name: c.name, members: c.memberCount),
        ],
      );
    }
    const limit = 1000;
    const groupLimit = 200;
    var partial = false;
    Future<List<T>> read<T>(String collection, int cap,
        T Function(Map<String, dynamic>, String) decode) async {
      Query<Map<String, dynamic>> query = _db.collection(collection);
      if (collection == 'requests') {
        query = query.where('visibility', isEqualTo: 'public');
      }
      final snap = await query
          .limit(cap + 1)
          .get(const GetOptions(source: Source.server));
      if (snap.docs.length > cap || snap.metadata.hasPendingWrites) {
        partial = true;
      }
      return snap.docs.take(cap).map((d) => decode(d.data(), d.id)).toList();
    }

    final listings = await read(
        'requests', limit, (data, id) => RequestModel.fromJson(data, id: id));
    // Moderators have no global application access. Report-specific grants
    // are never used for analytics. Only explicit public listings are counted.
    final users = await read(
        'users', limit, (data, id) => UserModel.fromJson(data, uid: id));
    final groups = await read('communities', groupLimit,
        (data, id) => CommunityModel.fromJson(data, id: id));
    return computePilotMetrics(
      users: users,
      listings: listings,
      applications: const [],
      partial: partial,
      publicOnly: true,
      communities: [
        for (final c in groups)
          (id: c.id, name: c.name, members: c.memberCount),
      ],
    );
  }
}
