import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/saved_search.dart';

void main() {
  final now = DateTime.now().toUtc();
  final start = now.subtract(const Duration(hours: 2));
  final tie = now.subtract(const Duration(hours: 1));
  final initial =
      SavedSearch(id: 'query', createdAt: start, lastCheckedAt: start);
  final rows = [
    for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g'])
      RequestModel(
          id: id,
          title: id,
          ownerId: 'other',
          description: '',
          offerCategory: 'other',
          createdAt: tie,
          expiresAt: now.add(const Duration(days: 1)))
  ];
  test('a second tab cannot rewind or replace a search checkpoint', () {
    final partial = initial.copyWith(lastCheckedAt: tie, lastCheckedId: 'e');
    final done = initial.copyWith(lastCheckedAt: tie);
    expect(initial.canAdvanceTo(partial), isTrue);
    expect(partial.canAdvanceTo(initial), isFalse);
    expect(partial.canAdvanceTo(partial.copyWith(lastCheckedId: 'b')), isFalse);
    expect(partial.canAdvanceTo(done), isTrue);
    expect(done.canAdvanceTo(partial), isFalse);
    expect(
        initial.canAdvanceTo(SavedSearch(
            id: 'query',
            query: 'edited',
            createdAt: start,
            lastCheckedAt: now)),
        isFalse);
  });
  test('a failed write does not skip a listing on retry', () async {
    final inbox = <String>{};
    var saved = initial;
    var fail = true;
    Future<bool?> run() => deliverSearchBatch(
        search: saved,
        listings: rows.reversed,
        uid: 'me',
        now: now,
        valid: () => true,
        blocked: (_) => false,
        delivered: {},
        resolve: (id) async => rows.singleWhere((r) => r.id == id),
        notify: (listing) async {
          if (fail && listing.id == 'c') throw StateError('offline');
          inbox.add(listing.id);
        },
        commit: (s) async {
          saved = s;
        });
    await expectLater(run(), throwsStateError);
    expect(saved, same(initial));
    expect(inbox, {'a', 'b'});
    fail = false;
    expect(await run(), isTrue);
    expect(saved.lastCheckedId, 'e');
    expect(await run(), isFalse);
    expect(inbox, {'a', 'b', 'c', 'd', 'e', 'f', 'g'});
    expect(saved.lastCheckedAt, now);
  });
  test('membership loss during lookup aborts the page without exposing content',
      () async {
    var confirmed = true;
    final more = await deliverSearchBatch(
        search: initial,
        listings: rows,
        uid: 'me',
        now: now,
        valid: () => confirmed,
        blocked: (_) => false,
        delivered: {},
        resolve: (id) async {
          confirmed = false;
          return rows.first;
        },
        notify: (_) async => fail('access has changed'),
        commit: (_) async => fail('must not skip unconfirmed records'));
    expect(more, isNull);
  });
  test('deleted, closed and blocked candidates cannot trigger an alert',
      () async {
    final notified = <String>[];
    final more = await deliverSearchBatch(
        search: initial,
        listings: rows.take(5),
        uid: 'me',
        now: now,
        valid: () => true,
        blocked: (owner) => owner == 'blocked',
        delivered: {'d'},
        resolve: (id) async => switch (id) {
              'a' => null,
              'b' => rows[1].copyWith(status: 'closed'),
              'c' => rows[2].copyWith(ownerId: 'blocked'),
              _ => rows.firstWhere((r) => r.id == id)
            },
        notify: (row) async {
          notified.add(row.id);
        },
        commit: (s) async {
          expect(s.lastCheckedAt, now);
        });
    expect(more, isFalse);
    expect(notified, ['e']);
  });
}
