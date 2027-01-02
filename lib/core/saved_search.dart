import 'event_time.dart';
import 'local_groups.dart';
import 'listing_discovery.dart';
import 'model_parse.dart';
import 'models/request_model.dart';

/// A saved feed search: the same criteria the home filters offer
/// (free text, category, kind, radius). Stored per user in
/// `users/{uid}/savedSearches/{id}` (demo: local store). On app
/// open, listings created after [lastCheckedAt] that match produce
/// an in-app `saved_search_match` notification — there is no push
/// sender on the Spark plan, so alerts are generated on open.
class SavedSearch {
  final String id;
  final String city, country, topic;
  LocalTopic? get localTopic =>
      LocalTopic.values.where((v) => v.name == topic).firstOrNull;
  bool get local => topic.isNotEmpty || city.isNotEmpty || country.isNotEmpty;
  final String query;
  final String category; // 'all' or a category code
  final String kind; // 'all' | 'request' | 'offer'
  final int? radiusKm;
  final DateTime createdAt;
  final DateTime lastCheckedAt;
  // Nonempty only while paging through a capped batch.
  final String lastCheckedId;

  bool isNew(RequestModel r) =>
      r.createdAt.isAfter(lastCheckedAt) ||
      (lastCheckedId.isNotEmpty &&
          r.createdAt.isAtSameMomentAs(lastCheckedAt) &&
          r.id.compareTo(lastCheckedId) > 0);

  SavedSearch afterAlerts(List<RequestModel> alerted, DateTime now,
      {int cap = 5}) {
    final time = savedSearchWatermark(
        alerted: alerted, cap: cap, now: now, previous: lastCheckedAt);
    if (time.isBefore(lastCheckedAt)) return this;
    return copyWith(
        lastCheckedAt: time,
        lastCheckedId:
            alerted.isNotEmpty && alerted.length >= cap ? alerted.last.id : '');
  }

  /// A completed timestamp (no ID) covers all ties at that instant.
  /// Never let a slower tab rewind progress or edit a replacement search.
  bool canAdvanceTo(SavedSearch next) {
    if (id != next.id ||
        !sameCriteria(next) ||
        !createdAt.isAtSameMomentAs(next.createdAt)) {
      return false;
    }
    final order = next.lastCheckedAt.compareTo(lastCheckedAt);
    if (order != 0) return order > 0;
    return lastCheckedId.isNotEmpty &&
        (next.lastCheckedId.isEmpty ||
            next.lastCheckedId.compareTo(lastCheckedId) > 0);
  }

  bool sameCriteria(SavedSearch other) =>
      query.trim().toLowerCase() == other.query.trim().toLowerCase() &&
      city.trim().toLowerCase() == other.city.trim().toLowerCase() &&
      country == other.country &&
      topic == other.topic &&
      category == other.category &&
      kind == other.kind &&
      radiusKm == other.radiusKm;

  const SavedSearch({
    required this.id,
    this.city = '',
    this.country = '',
    this.topic = '',
    this.query = '',
    this.category = 'all',
    this.kind = 'all',
    this.radiusKm,
    required this.createdAt,
    this.lastCheckedId = '',
    required this.lastCheckedAt,
  });

  /// Short human label derived from the criteria (the UI localizes
  /// category/kind names around this where needed).
  String get label {
    final parts = <String>[
      if (local) ...[city, topic],
      if (query.trim().isNotEmpty) '"${query.trim()}"',
      if (category != 'all') category,
      if (kind != 'all') kind,
      if (radiusKm != null) '${radiusKm}km',
    ];
    return parts.isEmpty ? 'Elver' : parts.join(' · ');
  }

  bool matches(RequestModel r, {double? distanceKm}) {
    if (local) {
      if (city.trim().isEmpty ||
          city.trim().toLowerCase() != r.city.trim().toLowerCase() ||
          (country.isNotEmpty &&
              r.countryCode.isNotEmpty &&
              country.toUpperCase() != r.countryCode.toUpperCase()) ||
          localTopic?.matches(r) != true ||
          r.isFull ||
          r.isCommunityOnly) {
        return false;
      }
      final start = r.isGroup ? eventStart(r.description) : null;
      if (start != null && !start.isAfter(DateTime.now())) return false;
    }
    if (!r.isOpen || r.isExpired) return false;
    if (kind != 'all' && r.kind != kind) return false;
    if (category != 'all' && r.offerCategory != category) return false;
    if (radiusKm != null && (distanceKm == null || distanceKm > radiusKm!)) {
      return false;
    }
    return listingMatchesQuery(r, query.trim().toLowerCase());
  }

  SavedSearch copyWith({DateTime? lastCheckedAt, String? lastCheckedId}) =>
      SavedSearch(
        id: id,
        city: city,
        country: country,
        topic: topic,
        query: query,
        category: category,
        kind: kind,
        radiusKm: radiusKm,
        createdAt: createdAt,
        lastCheckedId:
            lastCheckedId ?? (lastCheckedAt == null ? this.lastCheckedId : ''),
        lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      );

  Map<String, dynamic> toJson() => {
        if (local) ...{'city': city, 'country': country, 'topic': topic},
        'query': query,
        'category': category,
        'kind': kind,
        'radiusKm': radiusKm,
        'createdAt': createdAt.toIso8601String(),
        if (lastCheckedId.isNotEmpty) 'lastCheckedId': lastCheckedId,
        'lastCheckedAt': lastCheckedAt.toIso8601String(),
      };

  factory SavedSearch.fromJson(Map<String, dynamic> json, {String? id}) {
    final created = parseDate(json['createdAt']);
    return SavedSearch(
      id: id ?? parseString(json['id']),
      city: parseString(json['city']),
      country: parseString(json['country']),
      topic: parseString(json['topic']),
      query: parseString(json['query']),
      category: parseString(json['category'], 'all'),
      kind: parseString(json['kind'], 'all'),
      radiusKm: json['radiusKm'] == null
          ? null
          : parseInt(json['radiusKm']).clamp(1, 500),
      createdAt: created,
      lastCheckedId: parseString(json['lastCheckedId']),
      lastCheckedAt: parseDate(json['lastCheckedAt'], fallback: created),
    );
  }
}

/// New matches for [search] among [listings]: open, not the user's
/// own, created after the last check, oldest first, capped so one
/// busy week cannot flood the inbox. Oldest-first is what lets
/// the watermark advance batch by batch (see
/// [savedSearchWatermark]); newest-first would re-return the same
/// capped batch forever and never reach the older matches.
List<RequestModel> savedSearchNewMatches(
  SavedSearch search,
  Iterable<RequestModel> listings, {
  required String uid,
  double? Function(RequestModel)? distanceKm,
  DateTime? checkedAt,
  int cap = 5,
}) {
  final now = checkedAt ?? DateTime.now();
  final out = listings
      .where((r) =>
          r.ownerId != uid &&
          !r.participants.contains(uid) &&
          !r.createdAt.isAfter(now) &&
          search.isNew(r) &&
          search.matches(r, distanceKm: distanceKm?.call(r)))
      .toList()
    ..sort((a, b) {
      final time = a.createdAt.compareTo(b.createdAt);
      return time != 0 ? time : a.id.compareTo(b.id);
    });
  return out.length <= cap ? out : out.sublist(0, cap);
}

/// Watermark to store after alerting [alerted] (oldest first,
/// capped): when the cap cut the batch, advance only to the last
/// alerted match so the remaining matches alert on the next open
/// instead of being skipped forever. A partial batch advances
/// to [now].
DateTime savedSearchWatermark({
  required List<RequestModel> alerted,
  required int cap,
  required DateTime now,
  required DateTime previous,
}) {
  if (alerted.length < cap || alerted.isEmpty) return now;
  final candidate = alerted.last.createdAt;
  return candidate.isAfter(previous) ? candidate : previous;
}

/// Check at most five candidates per user action, with one lookahead.
/// Null means the feed or account changed mid-pass. No checkpoint is written
/// until every eligible notification has been confirmed.
Future<bool?> deliverSearchBatch({
  required SavedSearch search,
  required Iterable<RequestModel> listings,
  required String uid,
  required DateTime now,
  required bool Function() valid,
  required bool Function(String) blocked,
  required Future<RequestModel?> Function(String) resolve,
  required Future<void> Function(RequestModel) notify,
  required Future<void> Function(SavedSearch) commit,
  required Set<String> delivered,
  double? Function(RequestModel)? distanceKm,
}) async {
  const size = 5;
  final candidates = savedSearchNewMatches(
      search, listings.where((r) => !blocked(r.ownerId)),
      checkedAt: now, uid: uid, distanceKm: distanceKm, cap: size + 1);
  final batch = candidates.take(size).toList();
  for (final item in batch) {
    if (!valid()) return null;
    if (delivered.contains(item.id)) continue;
    // Older pages can outlive a deletion, an edit or a membership change.
    final current = await resolve(item.id);
    if (!valid()) return null;
    if (current == null ||
        current.id != item.id ||
        blocked(current.ownerId) ||
        savedSearchNewMatches(search, [current],
                uid: uid, checkedAt: now, distanceKm: distanceKm)
            .isEmpty) {
      continue;
    }
    await notify(current);
    delivered.add(item.id);
  }
  if (!valid()) return null;
  final more = candidates.length > size;
  await commit(search.afterAlerts(batch, now, cap: more ? size : size + 1));
  return more;
}
