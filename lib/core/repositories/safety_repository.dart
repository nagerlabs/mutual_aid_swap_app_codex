import 'package:cloud_firestore/cloud_firestore.dart';
import '../demo/demo_store.dart';

/// Deterministic report id: one report per reporter + target.
/// Repeat reports collide (rules deny the update a second write
/// becomes) instead of flooding the moderation queue.
String reportDocId(String reporterId, String targetType, String targetId) =>
    'report_${reporterId}_${targetType}_$targetId';

/// Report + block actions. Blocking is always mirrored into the local
/// DemoStore list so feed filtering works identically in demo and real
/// mode; in real mode the report/block also lands in Firestore, where
/// rules keep reports write-only for the reporter (moderation reads
/// them outside the app).
class SafetyRepository {
  final bool _demo;
  SafetyRepository({bool? demo}) : _demo = demo ?? DemoStore.instance.demoMode;

  /// Files a report. [targetType] is listing | photo | message |
  /// rating | user; [targetId] is the exact document moderation
  /// should act on (defaults to the listing). For messages,
  /// [scope]/[scopeId] locate the thread ('application' +
  /// applicationId, 'group' + listingId, or 'community' +
  /// communityId). [ownerId] is the
  /// reported user (listing owner / message sender / rating author).
  Future<void> reportListing({
    required String listingId,
    required String ownerId,
    required String reporterId,
    required String reason,
    String targetType = 'listing',
    String targetId = '',
    String scope = '',
    String scopeId = '',
  }) async {
    final effectiveTargetId = targetId.isEmpty ? listingId : targetId;
    DemoStore.instance.addReport(
      listingId: listingId,
      ownerId: ownerId,
      reason: reason,
      targetType: targetType,
      targetId: effectiveTargetId,
      scope: scope,
      scopeId: scopeId,
    );
    if (_demo) return;
    try {
      await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportDocId(reporterId, targetType, effectiveTargetId))
          .set({
        'listingId': listingId,
        'ownerId': ownerId,
        'reporterId': reporterId,
        'reason': reason,
        'status': 'open',
        'targetType': targetType,
        'targetId': effectiveTargetId,
        'scope': scope,
        'scopeId': scopeId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      // Already reported this target: the deterministic id turned
      // the repeat into an update, which rules deny for reporters.
      // That is the anti-flood working, not a failure.
      if (e.code == 'permission-denied') return;
      rethrow;
    }
  }

  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
    required String blockedName,
  }) async {
    final store = DemoStore.instance;
    if (_demo) {
      store.setBlockOwner(DemoStore.demoUid);
      store.blockUser(blockedId, blockedName);
      return;
    }
    if (blockerId.isEmpty || blockedId.isEmpty || blockerId == blockedId) {
      throw StateError('invalid-block');
    }
    await FirebaseFirestore.instance
        .doc('users/$blockerId/blocks/$blockedId')
        .set({
      'name': blockedName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (store.blockOwnerUid == blockerId && !store.isBlocked(blockedId)) {
      store.blockUser(blockedId, blockedName);
    }
  }

  /// Follow only the signed-in user's own list. Never replace a complete
  /// list with a cache fragment, a capped page or an uncommitted deletion.
  Stream<void> watchBlocks(String uid) {
    final store = DemoStore.instance;
    store.setBlockOwner(_demo ? DemoStore.demoUid : uid);
    if (_demo || uid.isEmpty) return Stream.value(null);
    return FirebaseFirestore.instance
        .collection('users/$uid/blocks')
        .snapshots(includeMetadataChanges: true)
        .where((snap) =>
            !snap.metadata.isFromCache && !snap.metadata.hasPendingWrites)
        .where((snap) => store.applyBlockSnapshot(uid, {
              for (final doc in snap.docs)
                doc.id: (doc.data()['name'] ?? '').toString(),
            }))
        .map<void>((_) {});
  }

  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    final store = DemoStore.instance;
    if (_demo) {
      store.setBlockOwner(DemoStore.demoUid);
      store.unblockUser(blockedId);
      return;
    }
    if (blockerId.isEmpty || blockedId.isEmpty) {
      throw StateError('invalid-block');
    }
    await FirebaseFirestore.instance
        .doc('users/$blockerId/blocks/$blockedId')
        .delete();
    if (store.blockOwnerUid == blockerId && store.isBlocked(blockedId)) {
      store.unblockUser(blockedId);
    }
  }
}
