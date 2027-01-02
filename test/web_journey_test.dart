import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/locale_provider.dart'
    show initialLocale;
import 'package:mutual_aid_swap_app/core/repositories/demo_repositories.dart';
import 'package:mutual_aid_swap_app/core/repositories/notification_repository.dart';
import 'package:flutter/services.dart';
import 'package:mutual_aid_swap_app/ui/screens/chat_screen.dart';
import 'package:mutual_aid_swap_app/core/saved_search.dart';
import 'package:mutual_aid_swap_app/core/repositories/personal_repository.dart';
import 'package:mutual_aid_swap_app/ui/screens/saved_searches_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/feedback_screen.dart';
import 'package:mutual_aid_swap_app/core/metrics.dart';
import 'package:mutual_aid_swap_app/ui/screens/pilot_metrics_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/chat_composer.dart';
import 'package:mutual_aid_swap_app/core/weekly_digest.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/reward_model.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';
import 'package:mutual_aid_swap_app/ui/screens/my_reviews_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/neighbour_history.dart';
import 'package:mutual_aid_swap_app/ui/widgets/listing_gallery_editor.dart';
import 'package:mutual_aid_swap_app/ui/screens/my_requests_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/group_chat_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/thread_history.dart';
import 'package:mutual_aid_swap_app/ui/screens/notifications_screen.dart';
import 'package:mutual_aid_swap_app/core/models/message_model.dart';
import 'package:mutual_aid_swap_app/ui/screens/profile_edit_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/public_profile_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/neighbour_card.dart';
import 'dart:convert';
import 'package:mutual_aid_swap_app/core/invite.dart';
import 'package:mutual_aid_swap_app/core/deep_link.dart';
import 'package:mutual_aid_swap_app/ui/screens/weekly_screen.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mutual_aid_swap_app/core/feed_personalization.dart';
import 'package:mutual_aid_swap_app/ui/widgets/feed_interests.dart';
import 'package:mutual_aid_swap_app/core/event_calendar.dart';
import 'package:mutual_aid_swap_app/ui/widgets/event_details.dart';
import 'package:mutual_aid_swap_app/ui/screens/events_screen.dart';
import 'package:mutual_aid_swap_app/core/event_time.dart';
import 'package:mutual_aid_swap_app/core/listing_draft.dart';
import 'package:mutual_aid_swap_app/ui/screens/arrival_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/invite_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/neighbourhood_feed.dart';
import 'package:mutual_aid_swap_app/ui/widgets/elver_feed.dart';
import 'package:mutual_aid_swap_app/ui/widgets/category_style.dart';
import 'package:mutual_aid_swap_app/ui/screens/communities_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/theme/app_theme.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/language_select_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/login_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/signup_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/request_form.dart';
import 'package:mutual_aid_swap_app/ui/screens/splash_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/home_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/onboarding_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/community_headers.dart';

class _InterruptedFeed extends DemoRequestRepository {
  int attempts = 0;
  @override
  bool get hasMoreRequests => attempts < 2;
  @override
  bool coversSearchFeed(DateTime since,
          {required bool includeBoundary, required bool publicOnly}) =>
      publicOnly || attempts >= 2;
  @override
  Future<void> loadSearchPage(DateTime since,
      {required bool includeBoundary, required bool publicOnly}) async {
    if (++attempts == 1) throw StateError('page unavailable');
    final store = DemoStore.instance;
    store.updateRequest(store.requests.last);
  }
}

class _InterruptedNotices extends DemoNotificationRepository {
  bool interrupted = false;
  @override
  Future<void> notify(
      {required String recipientId,
      required String type,
      required String actorId,
      String actorName = '',
      String listingId = '',
      String listingTitle = '',
      String applicationId = '',
      int stars = 0,
      String? dedupeKey}) {
    if (!interrupted && listingId == 'match-2') {
      interrupted = true;
      throw StateError('write interrupted');
    }
    return super.notify(
        recipientId: recipientId,
        type: type,
        actorId: actorId,
        actorName: actorName,
        listingId: listingId,
        listingTitle: listingTitle,
        applicationId: applicationId,
        stars: stars,
        dedupeKey: dedupeKey);
  }
}

void main() {
  test('Invitation language previews only on a fresh visit', () {
    Locale? preview(String query, {String saved = '', bool chosen = false}) {
      final uri = Uri.parse('https://elver-codex.web.app/?ref=test&$query');
      return initialLocale(
          saved: saved, chosen: chosen, hint: DeepLink.parseLanguage(uri));
    }

    for (final code in ['en', 'tr', 'de', 'nl']) {
      expect(preview('lang=$code'), Locale(code));
      expect(preview('lang=$code', chosen: true), isNull);
      expect(preview('lang=$code', saved: 'nl'), const Locale('nl'));
    }
    expect(preview('lang=invalid'), isNull);
    expect(preview('lang=tr&lang=en'), isNull);
    expect(preview('listing=abc'), isNull);
    expect(DeepLink.parseLanguage(Uri.parse('https://example.org/?lang=en')),
        isNull);
  });

  test('saved search resumes equal timestamps in id order across app opens',
      () {
    final end = DateTime.now().toUtc();
    final start = end.subtract(const Duration(hours: 2));
    final tie = end.subtract(const Duration(hours: 1));
    var search =
        SavedSearch(id: 'saved', createdAt: start, lastCheckedAt: start);
    final rows = [
      for (final id in ['g', 'b', 'f', 'a', 'c', 'e', 'd'])
        RequestModel(
            id: id,
            ownerId: 'other',
            title: id,
            description: '',
            offerCategory: 'vehicle',
            createdAt: tie,
            expiresAt: end.add(const Duration(days: 1)))
    ];
    final first =
        savedSearchNewMatches(search, rows, uid: 'me', checkedAt: end);
    expect(first.map((r) => r.id), ['a', 'b', 'c', 'd', 'e']);
    search = SavedSearch.fromJson(search.afterAlerts(first, end).toJson(),
        id: search.id);
    expect(search.lastCheckedId, 'e');
    final second =
        savedSearchNewMatches(search, rows.reversed, uid: 'me', checkedAt: end);
    expect(second.map((r) => r.id), ['f', 'g']);
    search = search.afterAlerts(second, end);
    expect(search.lastCheckedId, isEmpty);
    expect(savedSearchNewMatches(search, rows, uid: 'me'), isEmpty);
    expect(search.afterAlerts([], start).lastCheckedAt, end);
  });
  test(
      'Topic alerts only include new, joinable local posts and survive storage',
      () {
    final now = DateTime.now().toUtc();
    final before = now.subtract(const Duration(hours: 1));
    final saved = SavedSearch(
        id: 'topic',
        city: 'Eindhoven',
        country: 'NL',
        topic: 'bike',
        createdAt: before,
        lastCheckedAt: before);
    final restored = SavedSearch.fromJson(saved.toJson(), id: saved.id);
    expect(restored.sameCriteria(saved), isTrue);
    RequestModel bike(String id,
            {String city = ' eindhoven ',
            String country = 'NL',
            String owner = 'someone',
            DateTime? date,
            String sub = 'bike_repair',
            bool full = false,
            bool private = false}) =>
        RequestModel(
            id: id,
            ownerId: owner,
            title: id,
            description: '',
            city: city,
            countryCode: country,
            offerCategory: 'vehicle',
            subcategory: sub,
            createdAt: date ?? now,
            expiresAt: now.add(const Duration(days: 2)),
            participants: full ? ['third'] : [],
            communityId: private ? 'group' : '',
            visibility: private ? 'community' : 'public');
    final rows = [
      bike('ok'),
      bike('wrong city', city: 'Helmond'),
      bike('wrong country', country: 'DE'),
      bike('old', date: before),
      bike('future', date: now.add(const Duration(hours: 1))),
      bike('mine', owner: 'me'),
      bike('other', sub: ''),
      bike('full', full: true),
      bike('private', private: true)
    ];
    expect(savedSearchNewMatches(restored, rows, uid: 'me').map((r) => r.id),
        ['ok']);
    expect(
        savedSearchNewMatches(restored.copyWith(lastCheckedAt: now), rows,
            uid: 'me'),
        isEmpty);
  });
  test('Weekly matches use eligible local topics, with unread first', () {
    final now = DateTime(2026, 1, 16);
    RequestModel post(String id,
            {String city = 'Eindhoven',
            String owner = 'other',
            String country = 'NL',
            String category = 'education',
            int age = 1,
            bool private = false,
            List<String> participants = const [],
            int days = 2}) =>
        RequestModel(
            id: id,
            ownerId: owner,
            title: id,
            description: id,
            offerCategory: category,
            city: city,
            countryCode: country,
            participants: participants,
            communityId: private ? 'group' : '',
            visibility: private ? 'community' : 'public',
            createdAt: now.subtract(Duration(days: age)),
            expiresAt: now.add(Duration(days: days)));
    final posts = [
      post('seen'),
      post('new', age: 3),
      post('otherCity', city: 'Utrecht'),
      post('otherCountry', country: 'DE'),
      post('blocked', owner: 'blocked'),
      post('mine', owner: 'me'),
      post('private', private: true),
      post('full', participants: ['other', 'friend']),
      post('expired', days: 0),
      post('tooOld', age: 7),
      post('future', age: -1),
      post('extra', category: 'home_repair')
    ];
    WeeklyDigest digest(Set<String> topics) => WeeklyDigest(
        posts: posts,
        uid: 'me',
        city: ' Eindhoven ',
        country: 'NL',
        now: now,
        interests: topics,
        seen: {'seen'},
        blocked: (id) => id == 'blocked');
    final week = digest({'education'});
    expect(week.matches.map((r) => r.id), ['new', 'seen']);
    expect(week.fresh, 1);
    expect(digest({}).matches, isEmpty);
    expect(weeklySeenKey('me', 'NL', ' Eindhoven '),
        weeklySeenKey('me', 'NL', 'eindhoven'));
    expect(weeklySeenKey('other', 'NL', 'Eindhoven'),
        isNot(weeklySeenKey('me', 'NL', 'Eindhoven')));
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({'demo_mode': true});
    await DemoStore.instance.init();
  });

  Future<void> show(
      WidgetTester tester, Widget screen, Locale locale, double width,
      {bool interruptAlerts = false}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 780);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          if (interruptAlerts)
            requestRepositoryProvider.overrideWithValue(_InterruptedFeed()),
          if (interruptAlerts)
            notificationRepositoryProvider
                .overrideWithValue(_InterruptedNotices())
        ],
        child: MaterialApp(
          locale: locale,
          theme: AppTheme.light(),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: screen,
        )));
    await tester.pumpAndSettle();
  }

  testWidgets('Owner returns after another client swept an expired listing',
      (tester) async {
    final store = DemoStore.instance;
    store.demoMode = true;
    final translate = store.translateMessages;
    store.translateMessages = false;
    addTearDown(() => store.translateMessages = translate);
    final i = store.requests.indexWhere((r) => r.id == 'demo-own');
    final old = store.requests[i];
    final apps = [...store.applications];
    addTearDown(() {
      store.requests[i] = old;
      store.applications
        ..clear()
        ..addAll(apps);
    });
    store.requests[i] = old.copyWith(
        status: 'expired',
        expiresAt: DateTime.now().subtract(const Duration(hours: 2)));
    for (var n = 0; n < 105; n++) {
      store.applications.add(ApplicationModel(
          id: 'older-$n',
          requestId: old.id,
          applicantId: 'older-guest-$n',
          ownerId: old.ownerId,
          status: n == 0 ? 'active' : 'waitlisted'));
    }
    await show(tester, const HomeScreen(), const Locale('tr'), 390);
    expect(store.applications.last.status, 'not_selected');
    expect(store.applications[apps.length].status, 'active');
    expect(store.requests[i].status, 'expired');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Community search keeps its query to reach record 201',
      (tester) async {
    final store = DemoStore.instance;
    store.demoMode = true;
    final old = [...store.communities];
    addTearDown(() => store.communities
      ..clear()
      ..addAll(old));
    store.communities
      ..clear()
      ..addAll(List.generate(
          201,
          (i) => CommunityModel(
              id: 'group-${i.toString().padLeft(3, '0')}',
              name: i == 0 ? 'Hidden orchard' : 'Other group',
              ownerId: i == 0 ? DemoStore.demoUid : 'neighbour',
              createdAt: DateTime.utc(2025))));
    await show(tester, const CommunitiesScreen(), const Locale('tr'), 350);
    final t =
        AppLocalizations.of(tester.element(find.byType(CommunitiesScreen)))!;
    await tester.enterText(
        find.byKey(const ValueKey('community-search')), 'orchard');
    await tester.pumpAndSettle();
    expect(find.text(t.noCommunitiesFound), findsNothing);
    for (var i = 0; i < 4; i++) {
      final more = find.byKey(const ValueKey('next-page'));
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
    }
    expect(find.text('Hidden orchard'), findsOneWidget);
    expect(find.byKey(const ValueKey('next-page')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Review filter survives older pages and average waits for all rows',
      (tester) async {
    final store = DemoStore.instance;
    store.demoMode = true;
    final old = [...store.ratings];
    addTearDown(() => store.ratings
      ..clear()
      ..addAll(old));
    store.ratings
      ..clear()
      ..addAll(List.generate(
          51,
          (i) => RewardModel(
              id: 'rating-$i',
              requestId: 'old-$i',
              fromUid: 'guest-$i',
              toUid: DemoStore.demoUid,
              stars: i == 0 ? 1 : 5,
              comment: i == 0 ? 'Oldest review' : '',
              createdAt: DateTime.utc(2026, 1, 1, 0, i))));
    await show(tester, const MyReviewsScreen(), const Locale('tr'), 350);
    final t =
        AppLocalizations.of(tester.element(find.byType(MyReviewsScreen)))!;
    expect(find.text(t.loadedReviews(50)), findsOneWidget);
    expect(find.text('5,0'), findsNothing);
    final one = find.byKey(const ValueKey('review-stars-1'));
    await tester.ensureVisible(one);
    await tester.pumpAndSettle();
    await tester.tap(one);
    await tester.pumpAndSettle();
    final more = find.byKey(const ValueKey('next-page'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Oldest review'), findsOneWidget);
    expect(find.text('4,9'), findsOneWidget);
    expect(find.byTooltip(t.report), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final interrupted in [false, true]) {
    testWidgets(
        'Seven tied matches resume from the feed without reopening the app (failures $interrupted)',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final original = [...store.requests];
      final searches = [...store.savedSearches];
      final notices = [...store.notifications];
      final translate = store.translateMessages;
      store.translateMessages = false;
      addTearDown(() {
        store.translateMessages = translate;
        store.requests
          ..clear()
          ..addAll(original);
        store.savedSearches
          ..clear()
          ..addAll(searches);
        store.notifications
          ..clear()
          ..addAll(notices);
      });
      final start = DateTime.now().subtract(const Duration(hours: 2));
      store.savedSearches
        ..clear()
        ..addAll([
          for (final id in ['one', 'two'])
            SavedSearch(
                id: id,
                query: 'orchard',
                createdAt: start,
                lastCheckedAt: start)
        ]);
      store.requests.addAll([
        for (var i = 0; i < 7; i++)
          RequestModel(
              id: 'match-$i',
              ownerId: 'another',
              title: 'Orchard visit $i',
              description: 'Orchard',
              offerCategory: 'other',
              createdAt: start.add(const Duration(hours: 1)),
              expiresAt: start.add(const Duration(days: 2)))
      ]);
      await show(tester, const HomeScreen(), const Locale('tr'), 390,
          interruptAlerts: interrupted);
      int count() => store.notifications
          .where((n) => n.id.startsWith('ss_listing_match-'))
          .length;
      final more = find.byKey(const ValueKey('saved-check'));
      Future<void> tapCheck() async {
        await Scrollable.ensureVisible(tester.element(more), alignment: 0.6);
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
      }

      if (interrupted) {
        final t = AppLocalizations.of(tester.element(find.byType(HomeScreen)))!;
        expect(count(), 0);
        await tapCheck();
        expect(find.text(t.feedOlderFailed), findsOneWidget);
        expect(
            store.savedSearches.every((s) => s.lastCheckedAt == start), isTrue);
        await tapCheck();
        expect(find.text(t.feedAlertError), findsOneWidget);
        expect(
            store.savedSearches.firstWhere((s) => s.id == 'one').lastCheckedAt,
            start);
        await tapCheck();
      }
      expect(count(), 5);
      expect(store.savedSearches.every((s) => s.lastCheckedId == 'match-4'),
          isTrue);
      await tapCheck();
      expect(count(), 7);
      expect(store.savedSearches.every((s) => s.lastCheckedId.isEmpty), isTrue);
      expect(more, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  test('startup selects one destination from persisted choices', () {
    final store = DemoStore.instance;
    store.languageChosen = false;
    expect(initialDestination(), isA<LanguageSelectScreen>());
    store.languageChosen = true;
    store.onboardingSeen = false;
    expect(initialDestination(), isA<OnboardingScreen>());
    store.onboardingSeen = true;
    expect(initialDestination(), isA<HomeScreen>());
    store.demoMode = false;
    expect(initialDestination(), isA<LoginScreen>());
  });

  for (final theme in [ThemeData.light(), ThemeData.dark()]) {
    testWidgets('Readable invitation logo in ${theme.brightness}',
        (tester) async {
      await show(tester, Theme(data: theme, child: const InviteScreen()),
          const Locale('tr'), 360);
      final logo = find.descendant(
          of: find.byType(ElverWordmark), matching: find.text('Elver'));
      final fg = tester.widget<Text>(logo).style!.color!.computeLuminance();
      final bg = tester
          .widget<Scaffold>(find.byType(Scaffold).first)
          .backgroundColor!
          .computeLuminance();
      expect(fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05),
          greaterThanOrEqualTo(4.5));
    });
  }

  test('Event descriptions preserve local date and reject invalid dates', () {
    final date = DateTime(2028, 2, 29, 18, 30);
    final text = '${eventStamp(date)}Meet at the park';
    expect(eventStart(text), date);
    expect(eventBody(text), 'Meet at the park');
    expect(eventStart('2027-02-29 · 18:30\nInvalid'), isNull);
    expect(eventStart('Next Sunday'), isNull);
  });

  test('Calendar handles Dutch venue times, Unicode and private events', () {
    final r =
        DemoStore.instance.requests.firstWhere((r) => r.id == 'demo-ride');
    final now = DateTime(2027, 1, 1);
    final start = DateTime(2027, 7, 10, 19, 30);
    final event = r.copyWith(
        description: '${eventStamp(start)}Secret text', expiresAt: start);
    final title =
        'Strijp, spel; café \nATTENDEE:test ${List.filled(50, '🚲').join()}';
    final data = eventCalendar(event, title: title, now: now)!;
    expect(data, contains('DTSTART;TZID=Europe/Amsterdam:20270710T193000'));
    expect(data, contains('URL:'));
    expect(data, isNot(contains('Secret text')));
    expect(data, isNot(contains('\r\nATTENDEE:')));
    expect(data.replaceAll('\r\n ', ''),
        contains(r'Strijp\, spel\; café \nATTENDEE:test'));
    for (final line in data.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    expect(
        eventCalendar(
            event.copyWith(communityId: 'group', visibility: 'community'),
            title: title,
            now: now),
        isNot(contains('URL:')));
    expect(eventCalendar(event, title: title, now: start), isNull);
    expect(
        eventCalendar(event.copyWith(description: 'No date'),
            title: title, now: now),
        isNull);
  });

  test(
      'Personal ranking respects specific skills, needs, distance and capacity',
      () {
    final requests = DemoStore.instance.requests;
    final language = requests.firstWhere((r) => r.id == 'demo-5');
    final coffee = requests.firstWhere((r) => r.id == 'demo-arrival-coffee');
    final games = requests.firstWhere((r) => r.id == 'demo-games');
    final rank = FeedPersonalization(
        uid: 'me',
        interests: {'social'},
        skills: ['math'],
        openRequests: [language.copyWith(ownerId: 'me')]);
    expect(rank.rank(language, null).reason, isNull);
    expect(rank.rank(language.copyWith(subcategory: 'math'), null).reason,
        FeedReason.skill);
    expect(rank.rank(coffee, 4).reason, FeedReason.request);
    expect(
        rank.rank(coffee.copyWith(subcategory: 'math'), null).reason, isNull);
    expect(rank.rank(games, 1).reason, FeedReason.interest);
    expect(rank.rank(games, 1).score, greaterThan(rank.rank(games, 12).score));
    expect(rank.rank(games.copyWith(ownerId: 'me'), 1).score, 0);
    expect(rank.rank(games.copyWith(capacity: 1), 1).score, 0);
    expect(rank.rank(language, 4).reason, FeedReason.nearby);
  });

  test('A community draft restores the audience and neighbourhood', () {
    const d = ListingDraft(
        title: 'Lend a bike',
        communityId: 'strijp',
        communityName: 'Strijp',
        visibility: 'community',
        areaLabel: 'Strijp, Eindhoven');
    final restored = ListingDraft.decode(d.encode())!;
    expect(restored.communityId, 'strijp');
    expect(restored.visibility, 'community');
    expect(restored.areaLabel, d.areaLabel);
    expect(
        ListingDraft.decode('{"title":"Test","communityId":"c"}')!.visibility,
        'community');
    expect(
        ListingDraft.decode(
                const ListingDraft(title: 'Test', visibility: 'public')
                    .encode())!
            .visibility,
        'public');
  });
  testWidgets(
      'Switch cover, remove and undo without modifying the original list',
      (tester) async {
    final bytes = await rootBundle.load('assets/illustrations/groceries.jpg');
    final original = [bytes.buffer.asUint8List(), bytes.buffer.asUint8List()];
    var current = original;
    await show(
        tester,
        Scaffold(
            body: StatefulBuilder(
                builder: (context, update) => ListingGalleryEditor(
                    photos: current,
                    pick: () {},
                    change: (v) => update(() => current = v),
                    busy: false,
                    isNew: true))),
        const Locale('tr'),
        350);
    await tester.tap(find.byType(Image).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.star_outline_rounded));
    await tester.pumpAndSettle();
    expect(current.first, same(original.last));
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(current.length, 1);
    await tester.tap(find.byIcon(Icons.undo));
    await tester.pumpAndSettle();
    expect(current.first, same(original.last));
    expect(original.length, 2);
  });
  test(
      'Invitation routes accept only known destinations and respect specific links',
      () {
    expect(visitUrl(InviteVisit.general), inviteUrl());
    for (final visit in [InviteVisit.eindhoven, InviteVisit.week]) {
      final url = Uri.parse(visitUrl(visit, language: 'nl'));
      expect(url.path, '/get');
      expect(DeepLink.parseVisit(url), visit);
      expect(DeepLink.parseReferral(url), 'invite_${visit.name}');
      expect(DeepLink.parseVisit(url.replace(host: 'example.org')), isNull);
      expect(DeepLink.parseVisit(Uri.parse('$url&listing=123')), isNull);
      expect(DeepLink.parseVisit(Uri.parse('$url&community=abc')), isNull);
    }
    expect(
        DeepLink.parseVisit(Uri.parse('$kLandingUrl?visit=unknown')), isNull);
  });
  test('Demo reload respects explicitly cleared favorites', () async {
    final store = DemoStore.instance;
    for (final id in store.favorites.toList()) {
      store.setFavorite(id, false);
    }
    await store.init();
    expect(store.favorites, isEmpty);
  });
  test(
      'Shared history is pair-scoped, deduplicated and respects hidden archives',
      () {
    ApplicationModel entry(
            String id, String owner, String applicant, String status,
            {List<String> hidden = const []}) =>
        ApplicationModel(
            id: id,
            requestId: id,
            ownerId: owner,
            applicantId: applicant,
            status: status,
            archiveHiddenFor: hidden);
    final done = entry('1', 'a', 'b', 'completed');
    final rows = [
      done,
      done,
      entry('2', 'b', 'a', 'active'),
      entry('3', 'a', 'c', 'completed'),
      entry('4', 'b', 'd', 'active'),
      entry('5', 'b', 'a', 'pending'),
      entry('6', 'b', 'a', 'completed', hidden: ['a'])
    ];
    expect(sharedHistory(rows, 'a', 'b'), (completed: 1, active: 1));
    expect(sharedHistory(rows, 'b', 'a'), (completed: 2, active: 1));
    expect(sharedHistory(rows, 'a', 'a'), (completed: 0, active: 0));
    expect(sharedHistory(rows, '', 'b'), (completed: 0, active: 0));
  });
  testWidgets('Large German text wraps on a dark 350px arrival screen',
      (tester) async {
    DemoStore.instance.demoMode = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(350, 780);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            locale: const Locale('de'),
            theme: AppTheme.dark(),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const ArrivalScreen(city: 'Eindhoven', country: 'NL'))));
    await tester.pumpAndSettle();
    final t = AppLocalizations.of(tester.element(find.byType(ArrivalScreen)))!;
    expect(find.text(t.arrivalLanguage), findsOneWidget);
    expect(
        find.ancestor(
            of: find.text(t.arrivalLanguage), matching: find.byType(FittedBox)),
        findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, -510));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Saved search controls and deletion at 350px $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final original = [...store.savedSearches];
      addTearDown(() => store.savedSearches
        ..clear()
        ..addAll(original));
      final now = DateTime.now();
      final search = SavedSearch(
          id: 'sample',
          query: 'Short bike rides around Eindhoven',
          category: 'vehicle',
          kind: 'offer',
          radiusKm: 5,
          createdAt: now,
          lastCheckedAt: now);
      store.savedSearches
        ..clear()
        ..add(search);
      await show(tester, const SavedSearchesScreen(), locale, 350);
      final t = AppLocalizations.of(
          tester.element(find.byType(SavedSearchesScreen)))!;
      expect(find.text(t.searchApply), findsOneWidget);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip(t.commonDelete));
      await tap(find.text(t.commonCancel));
      expect(store.savedSearches.single.id, 'sample');
      await tap(find.byTooltip(t.commonDelete));
      await tap(find.text(t.commonDelete));
      expect(find.text(t.savedSearchEmpty), findsOneWidget);
      await PersonalRepository(demo: true)
          .markSearchChecked(DemoStore.demoUid, search);
      expect(store.savedSearches, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Pilot report recovers and marks partial data at 350px $locale',
        (tester) async {
      var calls = 0;
      await show(tester, PilotMetricsScreen(load: () async {
        if (++calls == 1) throw StateError('offline');
        return computePilotMetrics(
            users: [],
            listings: [],
            applications: [],
            publicOnly: true,
            partial: true);
      }), locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(PilotMetricsScreen)))!;
      await tester.tap(find.text(t.commonRetry));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.text(t.metricsPartial), findsOneWidget);
      expect(find.text(t.metricsScope), findsOneWidget);
      expect(find.text(t.metricsResponseRate), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Feedback validation at 350px $locale', (tester) async {
      await show(tester, const FeedbackScreen(), locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(FeedbackScreen)))!;
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      final bug = find.widgetWithText(ChoiceChip, t.feedbackCategoryBug);
      await tester.ensureVisible(bug);
      await tester.pumpAndSettle();
      await tester.tap(bug);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(bug).selected, isTrue);
      await tap(t.feedbackAny);
      await tester.tap(find.text(t.feedbackReply).last);
      await tester.pumpAndSettle();
      expect(find.text(t.feedbackReply), findsOneWidget);
      await tap(t.feedbackSend);
      expect(find.text(t.feedbackMessageRequired), findsOneWidget);
      await tap(t.feedbackContact);
      await tester.enterText(find.byType(TextField).at(1), 'invalid');
      await tap(t.feedbackSend);
      expect(find.text(t.validEmailError), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Narrow chat attachments do not send text $locale',
        (tester) async {
      final controller = TextEditingController(text: 'Draft');
      addTearDown(controller.dispose);
      var actions = <String>[];
      await show(
          tester,
          Scaffold(
              body: ChatComposer(
                  controller: controller,
                  enabled: true,
                  send: () => actions.add('send'),
                  file: () => actions.add('file'),
                  photo: () => actions.add('photo'))),
          locale,
          320);
      final t = AppLocalizations.of(tester.element(find.byType(ChatComposer)))!;
      await tester.tap(find.byTooltip(t.threadMedia));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.sendFile));
      await tester.pumpAndSettle();
      expect(actions, ['file']);
      expect(controller.text, 'Draft');
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Private reviews, comment filter and reporting $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final backup = [...store.ratings];
      addTearDown(() => store.ratings
        ..clear()
        ..addAll(backup));
      RewardModel review(
              String id, String recipient, int stars, String comment) =>
          RewardModel(
              id: id,
              requestId: id,
              fromUid: 'author$id',
              toUid: recipient,
              stars: stars,
              comment: comment);
      store.ratings
        ..clear()
        ..addAll([
          review('1', DemoStore.demoUid, 5, 'Great help'),
          review('2', DemoStore.demoUid, 2, ' '),
          review('3', 'another', 1, 'Private'),
          RewardModel(
              id: '4',
              requestId: '4',
              fromUid: DemoStore.demoUid,
              toUid: 'neighbour',
              stars: 3,
              comment: 'My own review')
        ]);
      await show(tester, const MyReviewsScreen(), locale, 350);
      final ctx = tester.element(find.byType(MyReviewsScreen));
      final t = AppLocalizations.of(ctx)!;
      expect(find.text('Private'), findsNothing);
      expect(find.text('Great help'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.byTooltip(t.report), findsNWidgets(2));
      await tester.ensureVisible(find.text(t.writtenOnly));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.writtenOnly));
      await tester.pumpAndSettle();
      expect(find.byTooltip(t.report), findsOneWidget);
      expect(find.text('Great help'), findsOneWidget);
      expect(find.text('${t.reviewsLabel} · 2'), findsOneWidget);
      final two = find.byKey(const ValueKey('review-stars-2'));
      await tester.ensureVisible(two);
      await tester.pumpAndSettle();
      await tester.tap(two);
      await tester.pumpAndSettle();
      expect(find.text(t.reviewMatchesEmpty), findsOneWidget);
      expect(find.text('Great help'), findsNothing);
      await tester.tap(find.text(t.reviewsSent));
      await tester.pumpAndSettle();
      expect(find.text('My own review'), findsOneWidget);
      expect(find.byTooltip(t.report), findsNothing);
      expect(find.text('Private'), findsNothing);
      expect(find.text('${t.reviewsLabel} · 1'), findsOneWidget);
      await tester.tap(find.text(t.reviewsReceived));
      await tester.pumpAndSettle();
      // ListView builds the second review only as it enters the viewport.
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('My own review'), findsNothing);
      expect(find.byTooltip(t.report), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Invitation QR matches chosen language $locale',
        (tester) async {
      await show(tester, const InviteScreen(initial: InviteVisit.eindhoven),
          locale, 350);
      final code = locale.languageCode == 'en' ? 'nl' : 'en';
      await tester.tap(find.text(code == 'en' ? 'English' : 'Nederlands'));
      await tester.pumpAndSettle();
      expect(
          tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
          visitUrl(InviteVisit.eindhoven, language: code));
      expect(find.text(lookupAppLocalizations(Locale(code)).inviteArrivalText),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Weekly topics and read state at 350px $locale',
        (tester) async {
      Set<String>? selected;
      await show(
          tester,
          WeeklyScreen(
              city: 'Eindhoven',
              country: 'NL',
              uid: DemoStore.demoUid,
              personal: true,
              initialTopics: const {'education'},
              onTopics: (v) => selected = v),
          locale,
          350);
      final t = AppLocalizations.of(tester.element(find.byType(WeeklyScreen)))!;
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.textContaining(t.weekMark));
      final prefs = await SharedPreferences.getInstance();
      final ids = prefs
          .getStringList(weeklySeenKey(DemoStore.demoUid, 'NL', 'Eindhoven'))!;
      expect(ids, contains('demo-arrival-coffee'));
      expect(ids, isNot(contains('demo-arrival-tools')));
      expect(find.text(t.weekAllSeen), findsOneWidget);
      await tap(find.text(t.feedInterests));
      await tap(find.text(t.commonSave));
      expect(selected, {'education'});
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
        'Weekly guide marks local events seen and saves a place for later $locale',
        (tester) async {
      await show(
          tester,
          const WeeklyScreen(
              city: 'Eindhoven', country: 'NL', uid: DemoStore.demoUid),
          locale,
          350);
      final t = AppLocalizations.of(tester.element(find.byType(WeeklyScreen)))!;
      await tester.ensureVisible(find.textContaining(t.weekMark));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(t.weekMark));
      await tester.pumpAndSettle();
      expect(find.text(t.weekAllSeen), findsOneWidget);
      await tester.ensureVisible(find.byTooltip(t.favoriteAdd).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.favoriteAdd).first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(t.weekSaved));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.weekSaved));
      await tester.pumpAndSettle();
      expect(find.byTooltip(t.favoriteRemove), findsWidgets);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
        'Listing review filters and close cancellation at 350px $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      await show(tester, const MyRequestsScreen(focusListingId: 'demo-own'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('review-demo-own')));
      await tap(find.text('${t.statusChatting} · 1'));
      expect(find.text(t.demoLadderCar), findsOneWidget);
      expect(find.text(t.demoLadderSunday), findsNothing);
      await tap(find.byKey(const ValueKey('close-demo-own')));
      expect(find.text(t.ownerCloseBody), findsOneWidget);
      await tester.tap(find.text(t.commonCancel));
      await tester.pumpAndSettle();
      expect(
          store.requests.firstWhere((r) => r.id == 'demo-own').isOpen, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('A specific application comes first on owner review $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(
          tester,
          const MyRequestsScreen(
              focusListingId: 'demo-own',
              focusApplicationId: 'demo-app-pending2'),
          locale,
          350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      expect(tester.getTopLeft(find.text(t.demoLadderSunday)).dy,
          lessThan(tester.getTopLeft(find.text(t.demoLadderSaturday)).dy));
      expect(find.text(t.reviewChatHint), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Profile shortcut opens pending responses $locale',
        (tester) async {
      final store = DemoStore.instance;
      final translate = store.translateMessages;
      store.translateMessages = true;
      addTearDown(() => store.translateMessages = translate);
      await show(
          tester, const MyRequestsScreen(reviewPending: true), locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      expect(find.text('Marta V.'), findsOneWidget);
      expect(find.text('Ayşe K.'), findsOneWidget);
      expect(find.text(t.demoLadderSunday), findsOneWidget);
      expect(find.text(t.demoLadderSaturday), findsOneWidget);
      expect(find.text(t.startChat), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Owner reply queue at 350px $locale', (tester) async {
      final store = DemoStore.instance;
      final translate = store.translateMessages;
      store.translateMessages = false;
      addTearDown(() => store.translateMessages = translate);
      await show(tester, const MyRequestsScreen(), locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      await tester.tap(find.text(t.reviewQueue));
      await tester.pumpAndSettle();
      expect(find.text(t.startChat), findsWidgets);
      expect(find.text(t.statusPending), findsWidgets);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Offer preview and audience at 350px $locale', (tester) async {
      await show(
          tester,
          const RequestFormDialog(guided: true, startWithOffer: true),
          locale,
          350);
      final t =
          AppLocalizations.of(tester.element(find.byType(RequestFormDialog)))!;
      await tester.enterText(find.byType(TextField).first, 'Bike repair');
      await tester.enterText(find.byType(TextField).at(1),
          'I can repair your bicycle this Saturday.');
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text(t.commonNext));
        await tester.pumpAndSettle();
      }
      expect(find.text(t.listingPreview), findsOneWidget);
      expect(find.text(t.visibilityPublic), findsOneWidget);
      await tester.tap(find.byTooltip(t.listingStepDetails));
      await tester.pumpAndSettle();
      expect(find.text('Bike repair'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Chat attachment and name filters at 350px $locale',
        (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await show(
          tester,
          Scaffold(
              body: ThreadHistory(
                  uid: 'self',
                  controller: scroll,
                  messages: [
                    MessageModel(
                        id: '1',
                        senderId: '1',
                        senderName: 'Işık',
                        text: 'Merhaba'),
                    MessageModel(
                        id: '2',
                        senderId: '2',
                        kind: 'file',
                        fileName: 'rota.pdf',
                        text: 'PDF'),
                    MessageModel(
                        id: '3', senderId: '2', kind: 'photo', text: 'Photo'),
                  ],
                  onSeen: (_) {},
                  bubble: (ctx, m, _, latest) => Text(m.text))),
          locale,
          350);
      await tester.tap(find.byType(ChoiceChip));
      await tester.pumpAndSettle();
      expect(find.text('Merhaba'), findsNothing);
      expect(find.text('Photo'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rota');
      await tester.pumpAndSettle();
      expect(find.text('Photo'), findsNothing);
      expect(find.text('PDF'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.folder_rounded));
      await tester.enterText(find.byType(TextField), 'ışık');
      await tester.pumpAndSettle();
      expect(find.text('Merhaba'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets(
        'Unavailable owner link offers retry and dismissal at 350px $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(
          tester,
          const MyRequestsScreen(
              focusListingId: 'missing-link',
              focusApplicationId: 'missing-app'),
          locale,
          350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      expect(find.text(t.linkListingMissing), findsOneWidget);
      await tester.ensureVisible(find.text(t.commonRetry));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.commonRetry));
      await tester.pumpAndSettle();
      expect(find.text(t.linkListingMissing), findsOneWidget);
      await tester.ensureVisible(find.text(t.linkDismiss));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.linkDismiss));
      await tester.pumpAndSettle();
      expect(find.text(t.linkListingMissing), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Missing listing stays in the inbox and retries safely $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final original = [...store.notifications];
      addTearDown(() => store.notifications
        ..clear()
        ..addAll(original));
      store.notifications
        ..clear()
        ..add(AppNotification(
            id: 'old-alert',
            actorId: DemoStore.demoUid,
            type: NotificationType.savedSearchMatch,
            listingId: 'missing-link',
            listingTitle: 'Bike',
            read: true));
      await show(tester, const NotificationsScreen(), locale, 350);
      final t = AppLocalizations.of(
          tester.element(find.byType(NotificationsScreen)))!;
      expect(find.text(t.savedMatchAccess), findsOneWidget);
      expect(find.text(t.notifSavedSearchBody('Bike')), findsNothing);
      final alert = find.byKey(const ValueKey('notif-old-alert'));
      await tester.ensureVisible(alert);
      await tester.pumpAndSettle();
      await tester.tap(alert);
      await tester.pumpAndSettle();
      expect(find.text(t.linkListingMissing), findsOneWidget);
      await tester.tap(find.text(t.commonRetry));
      await tester.pumpAndSettle();
      expect(find.text(t.linkListingMissing), findsOneWidget);
      await tester.tap(find.text(t.commonClose));
      await tester.pumpAndSettle();
      expect(alert, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Inbox filters and clear cancellation at 350px $locale',
        (tester) async {
      await show(tester, const NotificationsScreen(), locale, 350);
      final t = AppLocalizations.of(
          tester.element(find.byType(NotificationsScreen)))!;
      await tester.tap(find.text(t.inboxApplications));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-demo-notif-application')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey('notif-demo-notif-message')), findsNothing);
      await tester.tap(find.text(t.inboxChats));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('notif-demo-notif-message')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('notif-demo-notif-application')),
          findsNothing);
      await tester.tap(find.byTooltip(t.clearReadNotifications));
      await tester.pumpAndSettle();
      expect(find.text(t.inboxClearConfirm), findsOneWidget);
      await tester.tap(find.text(t.commonCancel));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      final message = find.byKey(const ValueKey('notif-demo-notif-message'));
      await tester.ensureVisible(message);
      await tester.tap(message);
      await tester.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Private draft preview at 350px $locale', (tester) async {
      await show(tester, const ProfileEditScreen(), locale, 350);
      final original = DemoStore.instance.profileName;
      await tester.enterText(find.byType(TextField).first, 'Ada Test');
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();
      expect(tester.widget<NeighbourCard>(find.byType(NeighbourCard)).name,
          'Ada Test');
      expect(DemoStore.instance.profileName, original);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Neighbour identity and listings at 350px $locale',
        (tester) async {
      await show(
          tester, const PublicProfileScreen(uid: 'seed-demo-2'), locale, 350);
      final card = tester.widget<NeighbourCard>(find.byType(NeighbourCard));
      expect(card.demo, isTrue);
      expect(card.languages, contains('tr'));
      expect(card.bio, isNotEmpty);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);
      final t =
          AppLocalizations.of(tester.element(find.byType(NeighbourCard)))!;
      expect(find.text(t.myReviews), findsNothing);
      await tester.ensureVisible(find.text(t.trustGuide));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.trustGuide));
      await tester.pumpAndSettle();
      expect(find.text(t.emailScope), findsOneWidget);
      expect(find.text(t.sharedHelp), findsWidgets);
      expect(historyMessage(t, (completed: 0, active: 0), partial: false),
          t.sharedFirst);
      expect(
          historyMessage(t, (completed: 0, active: 0), partial: true), isNull);
      expect(historyMessage(t, (completed: 3, active: 1), partial: false),
          '${t.sharedDone(3)} ${t.sharedActive(1)}');
      expect(historyMessage(t, (completed: 0, active: 1), partial: false),
          t.sharedActive(1));
      await tester.ensureVisible(find.text(t.commonClose));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.commonClose));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsWidgets);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Interest picker saves only confirmed selections $locale',
        (tester) async {
      Set<String>? saved;
      final initial = {'food'};
      await show(
          tester,
          Scaffold(
              body: Builder(
                  builder: (context) => TextButton(
                      onPressed: () async {
                        saved = await showDialog<Set<String>>(
                            context: context,
                            builder: (_) => FeedInterests(initial: initial));
                      },
                      child: const Text('Choose')))),
          locale,
          350);
      await tester.tap(find.text('Choose'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(FeedInterests));
      final t = AppLocalizations.of(context)!;
      await tester.tap(find.text(localizedCategory(context, 'home_repair')));
      await tester.pumpAndSettle();
      expect(initial, {'food'});
      await tester.tap(find.text('${t.feedPersonal} · ${t.commonSave}'));
      await tester.pumpAndSettle();
      expect(saved, {'food', 'home_repair'});
    });
    testWidgets('Calendar appears only on scheduled upcoming events $locale',
        (tester) async {
      final r =
          DemoStore.instance.requests.firstWhere((r) => r.id == 'demo-ride');
      await show(
          tester,
          Scaffold(body: EventDetails(request: r, title: r.title)),
          locale,
          320);
      final t = AppLocalizations.of(tester.element(find.byType(EventDetails)))!;
      expect(find.text(t.eventDownload), findsOneWidget);
      await show(
          tester,
          Scaffold(
              body: EventDetails(
                  request: r.copyWith(description: 'Undated'), title: r.title)),
          locale,
          320);
      expect(find.text(t.eventDownload), findsNothing);
    });
    testWidgets('Events show dates, participation and creation $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(
          tester,
          const EventsScreen(uid: DemoStore.demoUid, city: 'Eindhoven'),
          locale,
          360);
      final t = AppLocalizations.of(tester.element(find.byType(EventsScreen)))!;
      expect(find.text('A bike ride in the city park'), findsOneWidget);
      expect(find.text('${t.eventFree} · 4'), findsOneWidget);
      await tester.tap(find.text(t.eventsMine));
      await tester.pumpAndSettle();
      expect(find.text('A bike ride in the city park'), findsNothing);
      expect(find.text(t.eventGoing), findsOneWidget);
      await tester.tap(find.text(t.eventCreate));
      await tester.pumpAndSettle();
      expect(find.byType(RequestFormDialog), findsOneWidget);
      expect(find.text(t.walkHint), findsNothing);
      expect(find.text(t.eventSchedule), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
        'Copy closed listing without moving conversations at 350px $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final before = [...store.requests];
      addTearDown(() => store.requests
        ..clear()
        ..addAll(before));
      final index = store.requests.indexWhere((r) => r.id == 'demo-own');
      final old = store.requests[index].copyWith(
          status: 'closed',
          participants: [DemoStore.demoUid, 'previous'],
          repeatWeekly: true);
      store.requests[index] = old;
      final statuses = {for (final a in store.applications) a.id: a.status};
      await show(tester, const MyRequestsScreen(focusListingId: 'demo-own'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      final copy = find.byKey(const ValueKey('republish-demo-own'));
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(find.text(t.republishHint), findsOneWidget);
      expect(find.text(old.title), findsWidgets);
      final title = 'New ladder listing $locale';
      await tester.enterText(find.byType(TextField).first, title);
      for (final label in [
        t.commonNext,
        t.commonNext,
        t.publishListing,
        t.postManage
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      final fresh = store.requests.singleWhere((r) => r.title == title);
      expect(fresh.id, isNot(old.id));
      expect(fresh.participants, [DemoStore.demoUid]);
      expect(fresh.repeatWeekly, isFalse);
      expect(fresh.city, old.city);
      expect(fresh.description, old.description);
      expect(store.requests.singleWhere((r) => r.id == old.id), same(old));
      expect({for (final a in store.applications) a.id: a.status}, statuses);
      expect(find.text(title), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
        'Cancel a group and preserve its read-only chat at 350px $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final i = store.requests.indexWhere((r) => r.id == 'demo-own-group');
      final old = store.requests[i];
      addTearDown(() => store.requests[i] = old);
      store.requests[i] = old.copyWith(groupActivity: true);
      await show(tester, MyRequestsScreen(focusListingId: old.id), locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(MyRequestsScreen)))!;
      final cancel = find.byKey(ValueKey('cancel-event-${old.id}'));
      await tester.ensureVisible(cancel);
      await tester.pumpAndSettle();
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, t.cancelEvent));
      await tester.pumpAndSettle();
      final cancelled = store.requests[i];
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.participants, old.participants);
      expect(find.text(t.cancelledLabel), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await show(tester, GroupChatScreen(request: cancelled), locale, 350);
      expect(find.text(t.cancelledArchive), findsOneWidget);
      expect(find.byTooltip(t.completeEvent), findsNothing);
      expect(find.byTooltip(t.chatMessageAgain), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Publish demo idea and manage the exact listing $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(tester, const ArrivalScreen(city: 'Teststad', country: 'NL'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(ArrivalScreen)))!;
      await tester.drag(find.byType(ListView).first, const Offset(0, -420));
      await tester.pumpAndSettle();
      final idea = find.byKey(const ValueKey('idea-dutch_practice'));
      await tester.ensureVisible(idea);
      await tester.pumpAndSettle();
      await tester.tap(idea);
      await tester.pumpAndSettle();
      final title = 'Coffee in Eindhoven $locale';
      await tester.enterText(find.byType(TextField).first, title);
      for (final label in [t.commonNext, t.commonNext, t.publishListing]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(find.text(t.postDemoReady), findsOneWidget);
      expect(find.text(t.postReady), findsNothing);
      final posted =
          DemoStore.instance.requests.singleWhere((r) => r.title == title);
      await tester.tap(find.text(t.postManage));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<MyRequestsScreen>(find.byType(MyRequestsScreen))
              .focusListingId,
          posted.id);
      expect(find.text(title), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets(
        'Follow a topic and reopen it from saved searches at 350px $locale',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      final original = [...store.savedSearches];
      addTearDown(() => store.savedSearches
        ..clear()
        ..addAll(original));
      store.savedSearches.clear();
      await show(tester, const ArrivalScreen(city: 'Volgstad', country: 'NL'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(ArrivalScreen)))!;
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(t.arrivalBike);
      expect(store.savedSearches, isEmpty);
      await tap(t.arrivalFollow);
      expect(store.savedSearches.single.topic, 'bike');
      expect(store.savedSearches.single.city, 'Volgstad');
      expect(find.text(t.arrivalFollowing), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, 650));
      await tester.pumpAndSettle();
      await tap(t.arrivalHome);
      expect(find.text(t.arrivalFollow), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await show(tester, const SavedSearchesScreen(), locale, 350);
      await tap(t.searchApply);
      expect(find.byType(ArrivalScreen), findsOneWidget);
      expect(find.text(t.arrivalFollowing), findsOneWidget);
      await tap(t.arrivalUnfollow);
      expect(store.savedSearches, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Empty city offers editable ideas without publishing $locale',
        (tester) async {
      final before = DemoStore.instance.requests.length;
      await show(tester, const ArrivalScreen(city: 'Teststad', country: 'NL'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(ArrivalScreen)))!;
      await tester.drag(find.byType(ListView).first, const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(find.text(t.arrivalIdeas), findsOneWidget);
      expect(find.text(t.arrivalExamples), findsNothing);
      expect(find.text(t.arrivalReal), findsNothing);
      final idea = find.byKey(const ValueKey('idea-dutch_practice'));
      await tester.ensureVisible(idea);
      await tester.pumpAndSettle();
      await tester.tap(idea);
      await tester.pumpAndSettle();
      expect(find.byType(RequestFormDialog), findsOneWidget);
      expect(find.text(t.tplDutchTitle), findsWidgets);
      await tester.enterText(find.byType(TextField).first, 'My draft');
      await tester.tap(find.text(t.commonCancel));
      await tester.pumpAndSettle();
      await tester.ensureVisible(idea);
      await tester.pumpAndSettle();
      await tester.tap(idea);
      await tester.pumpAndSettle();
      expect(find.text('My draft'), findsOneWidget);
      expect(DemoStore.instance.requests.length, before);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('Arrival guide filters by city and topic $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(tester, const ArrivalScreen(city: 'Eindhoven', country: 'NL'),
          locale, 350);
      final t =
          AppLocalizations.of(tester.element(find.byType(ArrivalScreen)))!;
      expect(find.text('Dutch over coffee'), findsOneWidget);
      expect(find.text('Dutch conversation practice'), findsNothing);
      await tester.tap(find.text(t.arrivalHome));
      await tester.pumpAndSettle();
      expect(find.text('Borrow tools for your furniture'), findsOneWidget);
      await tester.tap(find.text(t.arrivalBike));
      await tester.pumpAndSettle();
      expect(find.text('Bisiklet tamiri yapabilirim'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(find.text('Eindhoven Bike Helpers'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, 1200));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.arrivalSocial));
      await tester.pumpAndSettle();
      expect(
          find.text('Sunday walking group in Genneper Parken'), findsOneWidget);
    });
    testWidgets('Desktop menu and neighbourhood shortcuts $locale',
        (tester) async {
      var selected = -1;
      var picked = '';
      var opened = false;
      final group =
          DemoStore.instance.communityById('demo-community-newcomers')!;
      await show(
          tester,
          Scaffold(
              body: Column(children: [
            DesktopMenu(
                topBar: ElverTopBar(
                    city: 'Eindhoven',
                    unread: 2,
                    location: () {},
                    notifications: () {},
                    onDemo: () {}),
                tab: 0,
                unread: 2,
                select: (i) => selected = i,
                create: () {}),
            Expanded(
                child: SizedBox(
                    width: 320,
                    child: NeighbourhoodPanel(
                      counts: const {
                        'food': 4,
                        'tech': 2,
                        'official': 1,
                        'education': 3
                      },
                      category: 'all',
                      onCategory: (v) => picked = v,
                      favorites: false,
                      onFavorites: () {},
                      onSaved: () {},
                      onCommunities: () {},
                      spotlight:
                          GroupSpotlight(group, open: () => opened = true),
                    ))),
          ])),
          locale,
          1100);
      final context = tester.element(find.byType(DesktopMenu));
      await tester.tap(find.text(AppLocalizations.of(context)!.navConnections));
      expect(selected, 2);
      await tester.tap(find.text(localizedCategory(context, 'food')));
      expect(picked, 'food');
      await tester.tap(find.text(group.name));
      expect(opened, isTrue);
    });
    testWidgets('Find an open newcomer group on a narrow screen $locale',
        (tester) async {
      DemoStore.instance.demoMode = true;
      await show(tester, const CommunitiesScreen(), locale, 350);
      final labels =
          AppLocalizations.of(tester.element(find.byType(CommunitiesScreen)))!;
      await tester.tap(find.text(labels.exploreGroups));
      await tester.pumpAndSettle();
      expect(find.text('Strijp Neighbours'), findsNothing);
      final open = find.byKey(const ValueKey('community-open'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.text('Eindhoven Bike Helpers'), findsNothing);
      expect(find.text('Eindhoven Newcomers'), findsOneWidget);
      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('community-search')), 'veldhoven');
      await tester.pumpAndSettle();
      expect(find.text('Eindhoven Newcomers'), findsOneWidget);
      expect(find.text('Eindhoven Bike Helpers'), findsNothing);
    });
    testWidgets('Narrow profile and edit action $locale', (tester) async {
      var edited = false;
      await show(
          tester,
          Scaffold(
              body: ProfileCover(
            name: 'Sanne van den Berg',
            location: 'Strijp, Eindhoven',
            email: 'sanne@example.org',
            verified: true,
            onEdit: () => edited = true,
          )),
          locale,
          320);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.edit_rounded));
      expect(edited, isTrue);
    });
    testWidgets('Account screens $locale', (tester) async {
      for (final width in [320.0, 1100.0]) {
        for (final page in const [
          LanguageSelectScreen(useEntryFrame: true),
          LoginScreen(useEntryFrame: true),
          SignupScreen(useEntryFrame: true)
        ]) {
          await show(tester, page, locale, width);
          expect(find.text('Elver'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
  testWidgets(
      'A newcomer draft never overwrites another topic or the general draft',
      (tester) async {
    DemoStore.instance.demoMode = true;
    final prefs = await SharedPreferences.getInstance();
    final general = const ListingDraft(
            title: 'Moving house', category: 'transport', kind: 'offer')
        .encode();
    await prefs.setString(kListingDraftPrefsKey, general);
    Future<void> open(String skill) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await show(tester, RequestFormDialog(initialSkill: skill, guided: true),
          const Locale('en'), 390);
    }

    String title() =>
        tester.widget<TextField>(find.byType(TextField).first).controller!.text;
    await open('conversation_practice');
    expect(title(), isEmpty);
    await tester.enterText(find.byType(TextField).first, 'Coffee and Dutch');
    await tester.pump(const Duration(seconds: 1));
    await open('bike_repair');
    expect(title(), isEmpty);
    await open('conversation_practice');
    expect(title(), 'Coffee and Dutch');
    final t =
        AppLocalizations.of(tester.element(find.byType(RequestFormDialog)))!;
    await tester.tap(find.text(t.discardDraft));
    await tester.pumpAndSettle();
    expect(title(), isEmpty);
    expect(find.text(t.practiceHint), findsOneWidget);
    expect(prefs.getString(kListingDraftPrefsKey), general);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<void> activateWithKeyboard(WidgetTester tester, Finder target) async {
    final element = tester.element(target);
    for (var i = 0; i < 45; i++) {
      if (Focus.of(element).hasPrimaryFocus) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        return;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    fail('Keyboard could not reach $target');
  }

  testWidgets('Choose a first language by keyboard at 350px', (tester) async {
    final store = DemoStore.instance;
    final old = store.languageCode;
    addTearDown(() => store.setLanguageCode(old));
    await show(tester, const LanguageSelectScreen(useEntryFrame: true),
        const Locale('en'), 350);
    await activateWithKeyboard(tester, find.text('Deutsch'));
    expect(store.languageCode, 'de');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Validate, preview and revise a listing without posting',
      (tester) async {
    await show(
        tester, const RequestFormDialog(guided: true), const Locale('tr'), 390);
    final t =
        AppLocalizations.of(tester.element(find.byType(RequestFormDialog)))!;
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap(t.commonNext);
    expect(find.text(t.listingStepDetails), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Bisiklet tamiri');
    await tester.enterText(find.byType(TextField).at(1),
        'Frenleri ayarlamak için yardıma ihtiyacım var.');
    await tap(t.commonNext);
    expect(find.text(t.listingStepPlace), findsOneWidget);
    await tap(t.commonNext);
    expect(find.text(t.publishListing), findsOneWidget);
    expect(find.text('Bisiklet tamiri'), findsOneWidget);
    await activateWithKeyboard(tester, find.text(t.listingBack));
    await tap(t.listingBack);
    expect(find.text('Bisiklet tamiri'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
