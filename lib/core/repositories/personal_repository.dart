import 'package:cloud_firestore/cloud_firestore.dart';

import '../demo/demo_store.dart';
import '../saved_search.dart';

/// Per-user private state: favorite listings and chat read markers.
/// Streams are capped at 500 docs each (far beyond real use) so a
/// runaway client cannot make them unbounded reads.
/// Firestore: users/{uid}/favorites/{listingId} and
/// users/{uid}/readState/{threadKey}, both owner-only in rules.
/// Demo mode mirrors both in the local store.
class PersonalRepository {
  static const savedSearchLimit = 20;
  final bool _demo;
  PersonalRepository({bool? demo})
      : _demo = demo ?? DemoStore.instance.demoMode;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Stream<Set<String>> watchFavorites(String uid) {
    if (_demo) {
      final store = DemoStore.instance;
      return Stream.multi((controller) {
        controller.add({...store.favorites});
        final sub =
            store.changes.listen((_) => controller.add({...store.favorites}));
        controller.onCancel = sub.cancel;
      });
    }
    if (uid.isEmpty) return Stream.value(const {});
    return _db
        .collection('users')
        .doc(uid)
        .collection('favorites')
        .limit(500)
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  Future<void> setFavorite(String uid, String listingId, bool favorite) async {
    if (_demo) {
      DemoStore.instance.setFavorite(listingId, favorite);
      return;
    }
    if (uid.isEmpty) return;
    final doc =
        _db.collection('users').doc(uid).collection('favorites').doc(listingId);
    if (favorite) {
      await doc.set({'createdAt': FieldValue.serverTimestamp()});
    } else {
      await doc.delete();
    }
  }

  Stream<Map<String, DateTime>> watchReadState(String uid) {
    if (_demo) {
      final store = DemoStore.instance;
      return Stream.multi((controller) {
        controller.add({...store.readState});
        final sub =
            store.changes.listen((_) => controller.add({...store.readState}));
        controller.onCancel = sub.cancel;
      });
    }
    if (uid.isEmpty) return Stream.value(const {});
    return _db
        .collection('users')
        .doc(uid)
        .collection('readState')
        .limit(500)
        .snapshots()
        .map((snap) => {
              for (final d in snap.docs)
                if (_readAt(d.data()['lastReadAt']) != null)
                  d.id: _readAt(d.data()['lastReadAt'])!,
            });
  }

  Future<void> markRead(String uid, String threadKey) async {
    if (_demo) {
      DemoStore.instance.markRead(threadKey);
      return;
    }
    if (uid.isEmpty || threadKey.isEmpty) return;
    try {
      await _db
          .collection('users')
          .doc(uid)
          .collection('readState')
          .doc(threadKey)
          .set({'lastReadAt': FieldValue.serverTimestamp()});
    } catch (_) {
      // Read markers are best-effort; a failed write only means the
      // badge lingers until the next open.
    }
  }

  // ---- Saved searches ----
  // users/{uid}/savedSearches/{id}, owner-only in rules, capped at
  // 20 by the client (rules validate the field shapes).

  Stream<List<SavedSearch>> watchSavedSearches(String uid) {
    if (_demo) {
      final store = DemoStore.instance;
      return Stream.multi((controller) {
        controller.add(List.of(store.savedSearches));
        final sub = store.changes
            .listen((_) => controller.add(List.of(store.savedSearches)));
        controller.onCancel = sub.cancel;
      });
    }
    if (uid.isEmpty) return Stream.value(const []);
    return _db
        .collection('users')
        .doc(uid)
        .collection('savedSearches')
        .limit(savedSearchLimit)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => SavedSearch.fromJson(d.data(), id: d.id))
            .toList());
  }

  // The first stream snapshot may contain only a subset cached offline.
  Future<List<SavedSearch>> searchesForAlerts(String uid) async {
    if (_demo) return List.of(DemoStore.instance.savedSearches);
    final snap = await _db
        .collection('users')
        .doc(uid)
        .collection('savedSearches')
        .limit(savedSearchLimit)
        .get(const GetOptions(source: Source.server));
    return snap.docs
        .map((d) => SavedSearch.fromJson(d.data(), id: d.id))
        .toList();
  }

  Future<void> saveSavedSearch(String uid, SavedSearch search) async {
    if (_demo) {
      DemoStore.instance.upsertSavedSearch(search);
      return;
    }
    if (uid.isEmpty) return;
    await _db
        .collection('users')
        .doc(uid)
        .collection('savedSearches')
        .doc(search.id)
        .set(search.toJson());
  }

  // An alert check may finish after a search has been deleted. Never recreate it.
  Future<void> markSearchChecked(String uid, SavedSearch search) async {
    if (uid.isEmpty) return;
    if (_demo) {
      final store = DemoStore.instance;
      if (store.savedSearches.any((s) => s.canAdvanceTo(search))) {
        store.upsertSavedSearch(search);
      }
      return;
    }
    final doc = _db
        .collection('users')
        .doc(uid)
        .collection('savedSearches')
        .doc(search.id);
    await _db.runTransaction((tx) async {
      final data = (await tx.get(doc)).data();
      if (data == null ||
          !SavedSearch.fromJson(data, id: doc.id).canAdvanceTo(search)) {
        return;
      }
      tx.update(doc, {
        'lastCheckedAt': search.lastCheckedAt.toUtc().toIso8601String(),
        'lastCheckedId': search.lastCheckedId
      });
    });
  }

  Future<void> deleteSavedSearch(String uid, String id) async {
    if (_demo) {
      DemoStore.instance.deleteSavedSearch(id);
      return;
    }
    if (uid.isEmpty) return;
    await _db
        .collection('users')
        .doc(uid)
        .collection('savedSearches')
        .doc(id)
        .delete();
  }
}

/// Read markers are server timestamps now; legacy docs hold ISO
/// strings. Parse both.
DateTime? _readAt(dynamic value) {
  if (value is Timestamp) return value.toDate();
  return DateTime.tryParse((value ?? '').toString());
}
