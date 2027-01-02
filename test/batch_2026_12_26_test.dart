import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/chat_presence.dart';
import 'package:mutual_aid_swap_app/core/invite.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/core/metrics.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/user_model.dart';
import 'package:mutual_aid_swap_app/core/saved_search.dart';

RequestModel listing({
  String id = 'r1',
  String ownerId = 'other',
  String title = 'Bike repair help',
  String category = 'vehicle',
  String kind = 'offer',
  DateTime? createdAt,
}) =>
    RequestModel(
      id: id,
      ownerId: ownerId,
      title: title,
      description: 'I can fix your bike',
      offerCategory: category,
      kind: kind,
      city: 'Eindhoven',
      locationLabel: 'Eindhoven',
      createdAt: createdAt ?? DateTime(2026, 12, 26, 12),
      expiresAt: DateTime(2027, 1, 26),
    );

void main() {
  group('saved searches', () {
    final search = SavedSearch(
      id: 'ss1',
      query: 'bike',
      category: 'vehicle',
      kind: 'offer',
      createdAt: DateTime(2026, 12, 25),
      lastCheckedAt: DateTime(2026, 12, 26),
    );

    test('matches criteria, rejects others', () {
      expect(search.matches(listing()), isTrue);
      expect(search.matches(listing(category: 'food')), isFalse);
      expect(search.matches(listing(kind: 'request')), isFalse);
      expect(search.matches(listing(title: 'Cooking class')), isTrue,
          reason: 'description still mentions bike');
    });

    test('radius requires a known distance within range', () {
      final near = SavedSearch(
        id: 'ss2',
        radiusKm: 5,
        createdAt: DateTime(2026, 12, 25),
        lastCheckedAt: DateTime(2026, 12, 26),
      );
      expect(near.matches(listing(), distanceKm: 3), isTrue);
      expect(near.matches(listing(), distanceKm: 9), isFalse);
      expect(near.matches(listing()), isFalse);
    });

    test('new matches: after last check, not own, capped, oldest first', () {
      final listings = [
        listing(id: 'old', createdAt: DateTime(2026, 12, 25)),
        listing(id: 'mine', ownerId: 'me'),
        listing(id: 'a', createdAt: DateTime(2026, 12, 26, 10)),
        listing(id: 'b', createdAt: DateTime(2026, 12, 26, 14)),
      ];
      final out = savedSearchNewMatches(search, listings, uid: 'me');
      expect(out.map((r) => r.id), ['a', 'b']);
    });

    test('json round-trip', () {
      final back = SavedSearch.fromJson(search.toJson(), id: 'ss1');
      expect(back.query, 'bike');
      expect(back.category, 'vehicle');
      expect(back.lastCheckedAt, search.lastCheckedAt);
    });
  });

  group('chat presence', () {
    final now = DateTime(2026, 12, 26, 12);
    test('typing expires', () {
      final p = ChatPresence(
          uid: 'b', typingUntil: now.add(const Duration(seconds: 3)));
      expect(p.isTyping(now), isTrue);
      expect(p.isTyping(now.add(const Duration(seconds: 10))), isFalse);
    });

    test('seen counts others only, with skew tolerance', () {
      final msgAt = DateTime(2026, 12, 26, 11, 59);
      final presence = [
        ChatPresence(uid: 'me', lastReadAt: now),
        ChatPresence(uid: 'b', lastReadAt: now),
        ChatPresence(
            uid: 'c', lastReadAt: msgAt.subtract(const Duration(seconds: 2))),
        const ChatPresence(uid: 'd'),
      ];
      expect(seenByCount(presence, 'me', msgAt), 2);
      expect(
          typingOthers([
            ChatPresence(
                uid: 'b', typingUntil: now.add(const Duration(seconds: 1)))
          ], 'me', now)
              .length,
          1);
    });
  });

  group('invite + share links', () {
    test('share links point at the landing page', () {
      expect(listingShareUrl('abc 123'),
          'https://elver-codex.web.app/get?listing=abc+123');
      expect(inviteUrl(), 'https://elver-codex.web.app/get?ref=invite');
      expect(inviteShareText('Join'), contains('ref=invite'));
    });

    test('referral tag normalization', () {
      expect(normalizeReferralTag(' QR '), 'qr');
      expect(normalizeReferralTag('pilot-eindhoven_1'), 'pilot-eindhoven_1');
      expect(normalizeReferralTag('bad tag!'), '');
      expect(normalizeReferralTag(null), '');
      expect(normalizeReferralTag('x' * 41), '');
    });
  });

  group('pilot metrics', () {
    test('Count unique publishers and listings, suppress unavailable rates',
        () {
      final rows = [listing().copyWith(status: 'completed'), listing(id: 'r2')];
      final apps = [
        for (final id in ['a', 'b'])
          ApplicationModel(
              id: id,
              requestId: 'r1',
              ownerId: 'other',
              applicantId: id,
              status: 'active')
      ];
      PilotMetrics report({bool partial = false, bool publicOnly = false}) =>
          computePilotMetrics(
              users: [],
              listings: rows,
              applications: apps,
              partial: partial,
              publicOnly: publicOnly);
      final full = report();
      expect(full.publishers, 1);
      expect(full.listingsWithResponse, 1);
      expect(full.listingsWithCompletion, 1);
      expect(full.completionRate, 0);
      expect(report(partial: true).responseRate, isNull);
      expect(report(partial: true).completionRate, isNull);
      expect(report(publicOnly: true).applications, 0);
      expect(report(publicOnly: true).responseRate, isNull);
      final empty =
          computePilotMetrics(users: [], listings: [], applications: []);
      expect(empty.responseRate, isNull);
      expect(empty.completionRate, isNull);
    });

    test('counts, rates and referral sources', () {
      final m = computePilotMetrics(
        users: [
          UserModel(uid: 'a', name: 'A', referralSource: 'qr'),
          UserModel(uid: 'b', name: 'B', referralSource: 'qr'),
          UserModel(uid: 'c', name: 'C'),
        ],
        listings: [listing(), listing(id: 'r2', kind: 'request')],
        applications: [
          ApplicationModel(
              id: '1',
              requestId: 'r',
              ownerId: 'a',
              applicantId: 'b',
              status: 'completed'),
          ApplicationModel(
              id: '2',
              requestId: 'r',
              ownerId: 'a',
              applicantId: 'c',
              status: 'chatting'),
          ApplicationModel(
              id: '3',
              requestId: 'r',
              ownerId: 'a',
              applicantId: 'c',
              status: 'pending'),
          ApplicationModel(
              id: '4',
              requestId: 'r',
              ownerId: 'a',
              applicantId: 'b',
              status: 'active'),
        ],
      );
      expect(m.users, 3);
      expect(m.matches, 2);
      expect(m.completedHelps, 1);
      expect(m.responseRate, 0.75);
      expect(m.completionRate, 0.5);
      expect(m.referralCounts, {'qr': 2});
    });
  });

  group('multi-photo model', () {
    test('copyWith photoCount drives hasPhoto both ways', () {
      final r = listing();
      expect(r.photoCount, 0);
      final withPhotos = r.copyWith(photoCount: 4);
      expect(withPhotos.hasPhoto, isTrue);
      expect(withPhotos.copyWith(photoCount: 0).hasPhoto, isFalse);
      // Legacy hasPhoto copy keeps an existing count.
      expect(withPhotos.copyWith(hasPhoto: true).photoCount, 4);
      expect(withPhotos.copyWith(hasPhoto: false).photoCount, 0);
    });
  });
}
