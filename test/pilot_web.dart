// Separate browser test entry point. Never part of lib/main.dart or Hosting.
// Build only into build/pilot and serve only on the loopback interface.
import 'dart:convert';
import 'dart:js_interop';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mutual_aid_swap_app/core/application_flow.dart';
import 'package:mutual_aid_swap_app/core/chat_meeting.dart';
import 'package:mutual_aid_swap_app/core/deep_link.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/inbox.dart';
import 'package:mutual_aid_swap_app/core/locale_provider.dart';
import 'package:mutual_aid_swap_app/core/repositories/safety_repository.dart';
import 'package:mutual_aid_swap_app/main.dart' show MyApp;

@JS('window.elverPilot')
external set _pilot(JSFunction callback);

Future<void> main() async {
  if (Uri.base.host != '127.0.0.1') throw StateError('Loopback only');
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
      options: const FirebaseOptions(
          apiKey: 'demo-elver',
          projectId: 'demo-elver',
          appId: '1:123456789:web:0123456789',
          messagingSenderId: '123456789'));
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
  // Avoid restoring an emulator session before the next tab has connected
  // its auth SDK to loopback. Sign in explicitly in both pilot tabs.
  await FirebaseAuth.instance.setPersistence(Persistence.NONE);
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080);
  final store = DemoStore.instance;
  await store.init();
  final platform = WidgetsBinding.instance.platformDispatcher;
  await DeepLink.captureInitial();
  final scope = ProviderContainer();
  final lang = scope.read(localeProvider)!.languageCode;
  store.setDemoMode(false);
  store.setLanguageCode(lang);
  store.setLanguageChosen();
  store.setOnboardingSeen();
  store.setTranslateMessages(false);
  store.setPresenceEnabled(false);
  store.setThemeMode(platform.platformBrightness.name);
  final auth = FirebaseAuth.instance;
  const email = 'tabs@example.invalid';
  const password = 'local-emulator-only';
  final credential = lang != 'tr'
      ? await auth.signInAnonymously()
      : Uri.base.queryParameters['session'] == 'resume'
          ? await auth.signInWithEmailAndPassword(
              email: email, password: password)
          : await auth.createUserWithEmailAndPassword(
              email: email, password: password);
  final uid = credential.user!.uid;
  final repo = scope.read(requestRepositoryProvider);
  final apps = scope.read(applicationRepositoryProvider);
  final communities = scope.read(communityRepositoryProvider);
  final messages = scope.read(messageRepositoryProvider);
  final ratings = scope.read(ratingRepositoryProvider);
  final owner = scope.read(ownerActionsProvider);
  final db = FirebaseFirestore.instance;
  Future<Object?> execute(Map<String, dynamic> input) async {
    final String id = input['id'] ?? '';
    final String peer = input['peer'] ?? '';
    switch (input['op']) {
      case 'language':
        return lang;
      case 'who':
        return uid;
      case 'online':
        return repo.feedConfirmed;
      case 'create':
        final bool group = input['group'] == true;
        final row = await repo.createRequest(
            ownerId: uid,
            ownerName: 'Pilot neighbour',
            title: input['title'],
            description: 'A short neighbourhood pilot in Eindhoven.',
            offerCategory: 'other',
            locationLabel: 'Eindhoven',
            city: 'Eindhoven',
            countryCode: 'NL',
            validDays: 7,
            groupActivity: group,
            capacity: group ? 4 : 1,
            communityId: input['community'] ?? '',
            communityName: input['community'] == null ? '' : 'Pilot residents');
        return row.id;
      case 'read':
        return (await repo.resolveLink(id))?.status;
      case 'visible':
        return (await repo.watchRequests().first).any((r) => r.id == id);
      case 'apply':
        await apps.apply(
            requestId: id,
            ownerId: peer,
            applicantId: uid,
            intro: 'I can help on Saturday.');
        return '${id}_$uid';
      case 'status':
        return (await apps.getApplication(id, uid))?.status;
      case 'accept':
        try {
          await apps.setStatus(id, 'active');
          return 'selected';
        } on CapacityFullException {
          return 'full';
        }
      case 'participants':
        return (await repo.resolveLink(id))!.participants;
      case 'meet':
        await messages.sendMessage(
            applicationId: id,
            senderId: uid,
            text: ChatMeeting(DateTime.now().add(const Duration(days: 1)),
                    'Central Station')
                .message('Meetup'));
        return true;
      case 'readMeeting':
        final rows = await messages
            .watchMessages(id)
            .firstWhere((rows) => rows.isNotEmpty);
        return ChatMeeting.parse(rows.first.text, {'Meetup'})?.place;
      case 'finish':
        await apps.setStatus(id, 'completed');
        return true;
      case 'rate':
        await ratings.addRating(
            applicationId: id,
            requestId: input['listing'],
            fromUid: uid,
            toUid: peer,
            stars: 5);
        return true;
      case 'received':
        final page =
            await ratings.watchRatingsFor(uid).firstWhere((p) => p.complete);
        return page.rows.any((r) => r.applicationId == id && r.fromUid == peer);
      case 'reopen':
        await apps.requestChatReopen(id, uid);
        return true;
      case 'approve':
        await apps.respondChatReopen(id, uid, accept: true);
        return true;
      case 'cancel':
        final result = await owner.cancelEvent((await repo.resolveLink(id))!);
        return !result.needsRetry;
      case 'expire':
        final row = (await repo.resolveLink(id))!;
        await repo.updateRequest(row.copyWith(
            expiresAt: DateTime.now().subtract(const Duration(minutes: 2))));
        return true;
      case 'community':
        return (await communities.createCommunity(
                ownerId: uid,
                ownerName: 'Pilot neighbour',
                name: 'Pilot residents',
                areaLabel: 'Eindhoven',
                description: 'Temporary community on the emulator',
                joinMode: 'open'))
            .id;
      case 'join':
        await communities.join(id, uid);
        return true;
      case 'remove':
        await communities.removeMember(id, peer,
            actorId: uid, actorName: 'Pilot neighbour');
        return true;
      case 'blocked':
        return store.isBlocked(peer);
      case 'unblock':
        await SafetyRepository().unblockUser(blockerId: uid, blockedId: peer);
        return !store.isBlocked(peer);
      case 'oldLink':
        final listing = await repo.resolveLink(id);
        return listing != null && !store.isBlocked(listing.ownerId);
      case 'noticeTarget':
        final app = await apps.getApplication(id, uid);
        if (app == null) return 'none';
        final listing = await repo.resolveLink(app.requestId);
        if (listing == null) return 'none';
        return threadTarget(
                AppNotification(
                    id: 'previous',
                    listingId: listing.id,
                    applicationId: id,
                    actorId: peer,
                    type: NotificationType.chatReopenAccepted),
                listing,
                app,
                uid,
                store.isBlocked)
            .name;
      case 'block':
        await SafetyRepository().blockUser(
            blockerId: uid, blockedId: peer, blockedName: 'Pilot neighbour');
        return (await db
                .doc('users/$uid/blocks/$peer')
                .get(const GetOptions(source: Source.server)))
            .exists;
      case 'offline':
        await db.disableNetwork();
        return true;
      case 'connect':
        await db.enableNetwork();
        return true;
      default:
        throw StateError('Unknown pilot operation');
    }
  }

  Future<JSString> call(JSString payload) async {
    try {
      final result = await execute(jsonDecode(payload.toDart))
          .timeout(const Duration(seconds: 15));
      return jsonEncode({'value': result}).toJS;
    } on FirebaseException catch (e) {
      return jsonEncode({'error': e.code}).toJS;
    } catch (e) {
      return jsonEncode({'error': e.toString()}).toJS;
    }
  }

  _pilot = ((JSString payload) => call(payload).toJS).toJS;
  WidgetsBinding.instance.ensureSemantics();
  runApp(UncontrolledProviderScope(
      container: scope,
      child: Builder(
          builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(lang == 'nl' ? 1.35 : 1)),
              child: const MyApp()))));
}
