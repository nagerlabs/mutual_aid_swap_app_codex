import 'package:flutter/services.dart';
import 'package:mutual_aid_swap_app/ui/screens/request_detail_screen.dart';

import 'package:flutter/material.dart';
import 'package:mutual_aid_swap_app/core/chat_meeting.dart';
import 'package:mutual_aid_swap_app/ui/widgets/chat_meeting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/chat_file.dart';
import 'package:mutual_aid_swap_app/core/chat_presence.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/map_clustering.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/message_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/repositories/demo_repositories.dart';
import 'package:mutual_aid_swap_app/core/repositories/message_repository.dart';
import 'package:mutual_aid_swap_app/core/status.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/chat_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/chat_bits.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

PickedChatFile _file(String name, int size) => PickedChatFile(
      name: sanitizeChatFileName(name),
      mime: chatFileMimeForName(name) ?? 'application/octet-stream',
      bytes: Uint8List(size),
    );

class _RetryRatings extends DemoRatingRepository {
  int attempts = 0;
  bool existing = false;
  String? recipient;
  String? note;
  int? value;
  @override
  Future<bool> hasRated(String applicationId, String fromUid) async => existing;
  @override
  Future<void> addRating(
      {required String applicationId,
      required String requestId,
      required String fromUid,
      required String toUid,
      required int stars,
      String comment = ''}) async {
    attempts++;
    if (attempts == 1) throw StateError('offline');
    existing = true;
    recipient = toUid;
    note = comment;
    value = stars;
  }
}

class _FailingMessageRepository implements MessageRepository {
  final bool streamError;
  final List<MessageModel> messages;
  _FailingMessageRepository(
      {this.streamError = false, this.messages = const []});

  @override
  Stream<List<MessageModel>> watchMessages(String applicationId,
          {int? limit}) =>
      streamError
          ? Stream.error(StateError('offline'))
          : Stream.value(messages);

  @override
  Future<void> sendMessage(
      {required String applicationId,
      required String senderId,
      required String text}) async {
    throw StateError('send failed');
  }

  @override
  Future<void> sendPhotoMessage(
      {required String applicationId,
      required String senderId,
      required Uint8List bytes}) async {}

  @override
  Future<void> sendGroupPhotoMessage(
      {required String requestId,
      required String senderId,
      required String senderName,
      required Uint8List bytes}) async {}

  @override
  Future<Uint8List?> getChatPhoto(String messageId) async => null;

  @override
  Future<void> sendFileMessage(
      {required String applicationId,
      required String senderId,
      required PickedChatFile file}) async {
    throw StateError('send failed');
  }

  @override
  Future<void> sendGroupFileMessage(
      {required String requestId,
      required String senderId,
      required String senderName,
      required PickedChatFile file}) async {}

  @override
  Future<ChatFileData?> getChatFile(String messageId) async => null;

  @override
  Stream<List<MessageModel>> watchGroupMessages(String requestId,
          {int? limit}) =>
      Stream.value(const []);

  @override
  Future<void> sendGroupMessage(
      {required String requestId,
      required String senderId,
      required String senderName,
      required String text}) async {}

  @override
  Stream<List<MessageModel>> watchCommunityMessages(String communityId,
          {int? limit}) =>
      Stream.value(const []);

  @override
  Future<void> sendCommunityMessage(
      {required String communityId,
      required String senderId,
      required String senderName,
      required String text,
      bool pinned = false}) async {}

  @override
  Future<void> sendCommunityPhotoMessage(
      {required String communityId,
      required String senderId,
      required String senderName,
      required Uint8List bytes}) async {}

  @override
  Future<void> sendCommunityFileMessage(
      {required String communityId,
      required String senderId,
      required String senderName,
      required PickedChatFile file}) async {}

  @override
  Future<void> setCommunityMessagePinned(
      String communityId, String messageId, bool pinned) async {}

  @override
  Future<void> deleteCommunityMessage(
      String communityId, String messageId) async {}

  @override
  Stream<List<ChatPresence>> watchChatPresence(String applicationId) =>
      Stream.value(const []);

  @override
  Stream<List<ChatPresence>> watchGroupPresence(String requestId) =>
      Stream.value(const []);

  @override
  Future<void> setChatTyping(
      String applicationId, String uid, String name, bool typing) async {}

  @override
  Future<void> setGroupTyping(
      String requestId, String uid, String name, bool typing) async {}

  @override
  Future<void> markChatReadPresence(
      String applicationId, String uid, String name) async {}

  @override
  Future<void> markGroupReadPresence(
      String requestId, String uid, String name) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  DemoStore.instance.translateMessages = false;

  group('chat file validation', () {
    test('accepts allowlisted types up to the cap', () {
      expect(validateChatFile('notes.pdf', 1000), isNull);
      expect(validateChatFile('photo.JPG', kChatFileMaxBytes), isNull);
      expect(validateChatFile('a.zip', 1), isNull);
    });

    test('rejects oversize, empty and active/executable types', () {
      expect(validateChatFile('big.pdf', kChatFileMaxBytes + 1),
          ChatFileProblem.tooLarge);
      expect(validateChatFile('empty.pdf', 0), ChatFileProblem.empty);
      for (final name in [
        'run.exe',
        'page.html',
        'icon.svg',
        'script.js',
        'app.apk',
        'noext',
      ]) {
        expect(validateChatFile(name, 100), ChatFileProblem.typeNotAllowed,
            reason: name);
      }
    });

    test('sanitizes paths, control chars and length, keeps extension', () {
      expect(sanitizeChatFileName('../../etc/passwd.pdf'), 'passwd.pdf');
      expect(sanitizeChatFileName(r'C:\Users\x\Report.PDF'), 'Report.pdf');
      expect(sanitizeChatFileName('...hidden.txt'), 'hidden.txt');
      final long = sanitizeChatFileName('${'a' * 200}.pdf');
      expect(long.length, kChatFileMaxNameLength);
      expect(long.endsWith('.pdf'), isTrue);
    });

    test('mime is derived from the allowlist table', () {
      expect(chatFileMimeForName('x.pdf'), 'application/pdf');
      expect(chatFileMimeForName('x.html'), isNull);
    });

    test('size formatting', () {
      expect(formatChatFileSize(812), '812 B');
      expect(formatChatFileSize(12698), '12.4 KB');
      expect(formatChatFileSize(700000), '683.6 KB');
      expect(formatChatFileSize(2 * 1024 * 1024), '2.0 MB');
    });
  });

  group('file message model + demo repository', () {
    test('message json round-trips file metadata only for files', () {
      final m = MessageModel(
        id: 'm1',
        senderId: 'u1',
        text: '',
        kind: MessageKind.file,
        fileName: 'notes.pdf',
        fileSize: 1234,
        fileMime: 'application/pdf',
      );
      final back = MessageModel.fromJson(m.toJson(), id: 'm1');
      expect(back.isFile, isTrue);
      expect(back.fileName, 'notes.pdf');
      expect(back.fileSize, 1234);
      final text = MessageModel(id: 'm2', senderId: 'u1', text: 'hi');
      expect(text.toJson().containsKey('fileName'), isFalse);
    });

    test('demo 1:1 + group file send/fetch, denials throw', () async {
      final repo = DemoMessageRepository();
      await repo.sendFileMessage(
          applicationId: 'app-c1',
          senderId: DemoStore.demoUid,
          file: _file('hello.txt', 5));
      final messages = await repo.watchMessages('app-c1').first;
      final fileMsg = messages.lastWhere((m) => m.isFile);
      expect(fileMsg.fileName, 'hello.txt');
      final fetched = await repo.getChatFile(fileMsg.id);
      expect(fetched?.bytes.length, 5);
      expect(fetched?.mime, 'text/plain');

      await repo.sendGroupFileMessage(
          requestId: 'grp-c1',
          senderId: DemoStore.demoUid,
          senderName: 'Demo',
          file: _file('plan.pdf', 10));
      final group = await repo.watchGroupMessages('grp-c1').first;
      expect(group.last.isFile, isTrue);
      expect((await repo.getChatFile(group.last.id))?.name, 'plan.pdf');

      expect(
        () => repo.sendFileMessage(
            applicationId: 'app-c1',
            senderId: DemoStore.demoUid,
            file: _file('big.pdf', kChatFileMaxBytes + 1)),
        throwsA(ChatFileProblem.tooLarge),
      );
      expect(
        () => repo.sendFileMessage(
            applicationId: 'app-c1',
            senderId: DemoStore.demoUid,
            file: _file('evil.exe', 10)),
        throwsA(ChatFileProblem.typeNotAllowed),
      );
      // Moderation delete removes the demo file payload too.
      DemoStore.instance.deleteMessageById('application', 'app-c1', fileMsg.id);
      expect(await repo.getChatFile(fileMsg.id), isNull);
    });
  });

  group('map clustering', () {
    final pins = [
      (id: 'a', lat: 51.44, lng: 5.47),
      (id: 'b', lat: 51.441, lng: 5.471),
      (id: 'c', lat: 52.37, lng: 4.90),
      (id: 'd', lat: 0.0, lng: 0.0),
    ];
    test('nearby pins cluster at city zoom, far pins stay separate', () {
      final clusters = clusterPins(pins,
          zoom: 12,
          pointOf: (p) => p.id == 'd' ? null : (lat: p.lat, lng: p.lng));
      expect(clusters.length, 2);
      expect(clusters.first.isCluster, isTrue);
      expect(clusters.first.items.length, 2);
      expect(clusters.last.items.single.id, 'c');
    });

    test('zooming in separates the cluster', () {
      final clusters = clusterPins(pins,
          zoom: 18,
          pointOf: (p) => p.id == 'd' ? null : (lat: p.lat, lng: p.lng));
      expect(clusters.length, 3);
      expect(clusters.every((c) => !c.isCluster), isTrue);
    });

    test('cell size halves per zoom level', () {
      expect(clusterCellDegrees(12), closeTo(clusterCellDegrees(11) / 2, 1e-9));
    });
  });

  group('status constants', () {
    test('stored spellings are pinned', () {
      expect(ApplicationStatus.notSelected, 'not_selected');
      // Completed is a read-only archive until a reopen request
      // is accepted, so it is not unconditionally writable.
      expect(ApplicationStatus.chatWritable, ['chatting', 'active']);
      expect(ChatReopenState.requested, 'requested');
      expect(ChatReopenState.declined, 'declined');
      expect(ChatReopenState.open, 'open');
      expect(ListingStatus.open, 'open');
      expect(MessageKind.file, 'file');
    });
  });

  group('block mirror isolation', () {
    test('late block reads cannot replace another account or a newer edit', () {
      final store = DemoStore.instance;
      store.setBlockOwner('before');
      final old = store.blockRevision;
      store.setBlockOwner('after');
      expect(store.applyBlockSnapshot('before', {'a': 'A'}), isFalse);
      store.blockUser('b', 'B');
      expect(store.applyBlockSnapshot('after', {}, expectedRevision: old),
          isFalse);
      final revision = store.blockRevision;
      expect(store.applyBlockSnapshot('after', {'c': 'C'}), isTrue);
      expect(store.blockRevision, greaterThan(revision));
      expect(store.isBlocked('b'), isFalse);
      expect(store.isBlocked('c'), isTrue);
      store.setBlockOwner('');
    });
    test('switching accounts clears the previous list', () {
      final store = DemoStore.instance;
      store.setBlockOwner('account-a');
      store.blockUser('blocked-1', 'Blocked One');
      expect(store.isBlocked('blocked-1'), isTrue);
      store.setBlockOwner('account-b');
      expect(store.isBlocked('blocked-1'), isFalse);
      store.setBlockOwner('');
      expect(store.blockedUsers, isEmpty);
      store.replaceBlockedUsers('account-b', {'x': 'X'});
      expect(store.isBlocked('x'), isTrue);
      store.setBlockOwner('');
    });
  });

  group('accessibility semantics', () {
    testWidgets('file bubble is a labelled button with 44dp target',
        (tester) async {
      final handle = tester.ensureSemantics();
      final message = MessageModel(
        id: 'mf1',
        senderId: 'other',
        text: '',
        kind: MessageKind.file,
        fileName: 'notes.pdf',
        fileSize: 12698,
        fileMime: 'application/pdf',
      );
      await tester.pumpWidget(_wrap(
        Align(
          alignment: Alignment.topLeft,
          child: ChatFileBubble(message: message, mine: false),
        ),
        overrides: [
          messageRepositoryProvider
              .overrideWithValue(_FailingMessageRepository()),
        ],
      ));
      await tester.pump();
      expect(
        find.bySemanticsLabel(RegExp(r'notes\.pdf, 12\.4 KB')),
        findsOneWidget,
      );
      final size = tester.getSize(find.byType(ChatFileBubble));
      expect(size.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('file bubble survives 2.0 text scale', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final message = MessageModel(
        id: 'mf2',
        senderId: 'other',
        text: '',
        kind: MessageKind.file,
        fileName: 'a-very-long-document-name-for-testing.pdf',
        fileSize: 700000,
        fileMime: 'application/pdf',
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          messageRepositoryProvider
              .overrideWithValue(_FailingMessageRepository()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: ChatFileBubble(message: message, mine: true),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('chat send failure + stream error', () {
    RequestModel request() => RequestModel(
          id: 'req-c1',
          ownerId: 'owner-1',
          ownerName: 'Owner',
          title: 'Help with groceries',
          description: 'Weekly shopping',
          offerCategory: 'food',
          expiresAt: DateTime.now().add(const Duration(days: 7)),
        );
    ApplicationModel application() => ApplicationModel(
          id: 'req-c1_${DemoStore.demoUid}',
          requestId: 'req-c1',
          ownerId: 'owner-1',
          applicantId: DemoStore.demoUid,
          status: ApplicationStatus.active,
        );

    test('Meeting text preserves the instant and rejects impossible dates', () {
      const stamp =
          '📅 Meeting proposal\n2032-03-01 01:15 UTC+02:00\n📍 Library';
      final parsed = ChatMeeting.parse(stamp, meetingTitles)!;
      expect(parsed.start.toUtc(), DateTime.utc(2032, 2, 29, 23, 15));
      expect(parsed.place, 'Library');
      expect(
          ChatMeeting.parse(
              stamp.replaceFirst('03-01', '02-30'), meetingTitles),
          isNull);
      expect(
          ChatMeeting.parse(
              stamp.replaceFirst('+02:00', '+02:60'), meetingTitles),
          isNull);
      expect(ChatMeeting.parse('$stamp\nNotes', meetingTitles), isNull);
      for (final title in meetingTitles) {
        expect(ChatMeeting.parse(parsed.message(title), meetingTitles)!.start,
            parsed.start);
      }
    });

    test('Meeting notes remain intact and ambiguous blocks stay plain', () {
      final proposal =
          ChatMeeting(DateTime.utc(2031, 8, 24, 15, 30), 'Library');
      MeetingMessage? read(String text) =>
          MeetingMessage.read(text, meetingTitles, meetingReplies);
      for (final title in meetingTitles) {
        final block = proposal.message(title);
        final message = read('Hello\n\n$block\nEntrance B')!;
        expect(message.isReply, isFalse);
        expect(message.meeting.start.toUtc(), proposal.start);
        expect(message.replaceWith('updated'), 'Hello\n\nupdated\nEntrance B');
        expect(read('$block\n$block'), isNull);
        expect(read('📅 Unknown\n${proposal.stamp}\n📍 Library'), isNull);
        expect(read(block.replaceFirst('08-24', '02-30')), isNull);
        expect(
            read('Hi\r\n${block.replaceAll('\n', '\r\n')}\r\nBye')!
                .replaceWith('new'),
            'Hi\r\nnew\r\nBye');
      }
      for (final reply in meetingReplies) {
        final response = read('OK\n$reply\n${proposal.stamp}\n📍 Library')!;
        expect(response.isReply, isTrue);
        expect(response.meeting.start.toUtc(), proposal.start);
      }
    });

    for (final locale in AppLocalizations.supportedLocales) {
      testWidgets(
          'First private reply is editable at 350px with keyboard $locale',
          (tester) async {
        DemoStore.instance.demoMode = true;
        addTearDown(() => DemoStore.instance.demoMode = false);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(350, 740);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final app = ApplicationModel(
            id: 'first-private',
            requestId: 'req-c1',
            ownerId: DemoStore.demoUid,
            applicantId: 'other',
            status: ApplicationStatus.chatting,
            intro: 'Saturday morning. ' * 15);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              messageRepositoryProvider
                  .overrideWithValue(_FailingMessageRepository())
            ],
            child: MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ChatScreen(
                    request: request().copyWith(ownerId: DemoStore.demoUid),
                    application: app))));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(tester.element(find.byType(ChatScreen)))!;
        expect(find.text(t.firstChatOwner), findsOneWidget);
        expect(find.text(t.firstChatIntro), findsOneWidget);
        final action = find.text(t.firstChatEdit);
        await tester.scrollUntilVisible(action, 220,
            scrollable: find
                .descendant(
                    of: find.byType(ListView),
                    matching: find.byType(Scrollable))
                .first);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 325);
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller!.text, t.firstChatPrivate);
        expect(field.focusNode!.hasFocus, isTrue);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text(t.firstChatEdit), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
      testWidgets('Suggest and reply without sending at 350px $locale',
          (tester) async {
        DemoStore.instance.demoMode = true;
        addTearDown(() => DemoStore.instance.demoMode = false);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(350, 740);
        addTearDown(tester.view.reset);
        final proposal = ChatMeeting(
            DateTime.now().add(const Duration(days: 2)), 'Eindhoven Library');
        final repo = _FailingMessageRepository(messages: [
          MessageModel(
              id: 'meet1',
              senderId: 'owner-1',
              applicationId: application().id,
              text: 'Hi\n${proposal.message('Meeting proposal')}\nEntrance B')
        ]);
        await tester.pumpWidget(ProviderScope(
            overrides: [messageRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ChatScreen(
                    request: request(), application: application()))));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(tester.element(find.byType(ChatScreen)))!;
        expect(find.text(t.meetTitle), findsOneWidget);
        expect(find.byType(MeetingBubble), findsOneWidget);
        final bubble = tester.widget<MeetingBubble>(find.byType(MeetingBubble));
        expect(bubble.before, isNotNull);
        expect(bubble.after, isNotNull);
        final input =
            tester.widget<TextField>(find.byType(TextField)).controller!;
        input.text = 'Hello';
        await tester.tap(find.text(t.meetAgree));
        await tester.pumpAndSettle();
        expect(input.text, startsWith('Hello\n${t.meetConfirm}'));
        expect(input.text, contains('Eindhoven Library'));
        final before = input.text;
        await tester.tap(find.text(t.meetOther));
        await tester.pumpAndSettle();
        expect(find.byType(MeetingEditor), findsOneWidget);
        expect(find.text('Eindhoven Library'), findsWidgets);
        expect(
            tester
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, t.meetInsert))
                .onPressed,
            isNull);
        await tester.tap(find.byTooltip(t.commonClose));
        await tester.pumpAndSettle();
        expect(input.text, before);
        await tester.tap(find.text(t.meetSuggest));
        await tester.pumpAndSettle();
        expect(
            tester
                .widget<TextField>(find.descendant(
                    of: find.byType(MeetingEditor),
                    matching: find.byType(TextField)))
                .controller!
                .text,
            isEmpty);
        await tester.tap(find.byTooltip(t.commonClose));
        await tester.pumpAndSettle();
        input.text = 'Hi\n${proposal.message(t.meetTitle)}\nEntrance B';
        await tester.pumpAndSettle();
        await tester.tap(find.text(t.meetEdit));
        await tester.pumpAndSettle();
        final place = find.descendant(
            of: find.byType(MeetingEditor), matching: find.byType(TextField));
        expect(tester.widget<TextField>(place).controller!.text,
            'Eindhoven Library');
        await tester.enterText(place, 'City hall');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(t.commonSave));
        await tester.tap(find.text(t.commonSave));
        await tester.pumpAndSettle();
        expect(input.text,
            'Hi\n📅 ${t.meetTitle}\n${proposal.stamp}\n📍 City hall\nEntrance B');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final locale in ['tr', 'en', 'de', 'nl']) {
      testWidgets(
          'Archived conversation preserves a failed review and permits one retry $locale',
          (tester) async {
        DemoStore.instance.demoMode = true;
        addTearDown(() => DemoStore.instance.demoMode = false);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(350, 740);
        addTearDown(tester.view.reset);
        final ratings = _RetryRatings();
        await tester.pumpWidget(ProviderScope(
            overrides: [
              messageRepositoryProvider
                  .overrideWithValue(_FailingMessageRepository()),
              ratingRepositoryProvider.overrideWithValue(ratings)
            ],
            child: MaterialApp(
                locale: Locale(locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ChatScreen(
                    request: request(),
                    application: application().copyWith(
                        status: ApplicationStatus.completed,
                        chatReopenState: ChatReopenState.requested,
                        chatReopenRequestedBy: 'owner-1')))));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(tester.element(find.byType(ChatScreen)))!;
        expect(find.text(t.chatReopenAccept), findsOneWidget);
        expect(find.text(t.chatReopenDecline), findsOneWidget);
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap(find.text(t.chatReopenAccept));
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(t.chatReopenAccept), findsOneWidget);
        await tap(find.text(t.rateHelp));
        expect(find.text(t.skipRating), findsNothing);
        expect(
            tester
                .widget<FilledButton>(
                    find.widgetWithText(FilledButton, t.commonSend))
                .onPressed,
            isNull);
        await tap(find.byTooltip('4/5'));
        await tester.enterText(
            find.byKey(const ValueKey('rating-comment')), 'Thank you!');
        await tap(find.text(t.commonSend));
        expect(find.text(t.ratingFailed), findsOneWidget);
        expect(find.text(t.ratingSaved), findsNothing);
        await tap(find.text(t.rateHelp));
        expect(find.text('Thank you!'), findsOneWidget);
        await tap(find.text(t.commonSend));
        expect(ratings.recipient, 'owner-1');
        expect(ratings.value, 4);
        expect(ratings.note, 'Thank you!');
        expect(find.text(t.ratingSaved), findsOneWidget);
        expect(find.text(t.rateHelp), findsNothing);
        expect(find.text(t.chatReopenAccept), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final capacity in [1, 4]) {
      testWidgets(
          'Explain completion and allow cancellation for capacity $capacity',
          (tester) async {
        DemoStore.instance.demoMode = true;
        addTearDown(() => DemoStore.instance.demoMode = false);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(350, 740);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              messageRepositoryProvider
                  .overrideWithValue(_FailingMessageRepository())
            ],
            child: MaterialApp(
              locale: const Locale('de'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatScreen(
                  request: request().copyWith(capacity: capacity),
                  application: application()),
            )));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(tester.element(find.byType(ChatScreen)))!;
        await tester.tap(find.text(t.commonComplete));
        await tester.pumpAndSettle();
        expect(find.text(capacity == 1 ? t.finishSingle : t.finishGroup),
            findsOneWidget);
        expect(find.text(t.skipRating), findsOneWidget);
        await tester.tap(find.text(t.commonCancel));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(t.commonComplete), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets(
        'A live block locks the open chat and old listing and keeps the draft',
        (tester) async {
      final store = DemoStore.instance;
      store.demoMode = true;
      store.setBlockOwner(DemoStore.demoUid);
      addTearDown(() {
        store.unblockUser('owner-1');
        store.demoMode = false;
      });
      await tester.pumpWidget(_wrap(
          ChatScreen(request: request(), application: application()),
          overrides: [
            messageRepositoryProvider
                .overrideWithValue(_FailingMessageRepository()),
          ]));
      await tester.pumpAndSettle();
      final t = AppLocalizations.of(tester.element(find.byType(ChatScreen)))!;
      await tester.enterText(find.byType(TextField), 'Keep this draft');
      store.blockUser('owner-1', 'Owner');
      await tester.pumpAndSettle();
      expect(find.text(t.blockedChatNote), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      store.unblockUser('owner-1');
      await tester.pumpAndSettle();
      expect(find.text('Keep this draft'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_wrap(RequestDetailScreen(request: request())));
      await tester.pumpAndSettle();
      store.blockUser('owner-1', 'Owner');
      await tester.pumpAndSettle();
      expect(find.text(t.listingLinkBlocked), findsOneWidget);
      expect(find.text(request().title), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('failed send restores the typed text', (tester) async {
      DemoStore.instance.demoMode = true;
      addTearDown(() => DemoStore.instance.demoMode = false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          messageRepositoryProvider
              .overrideWithValue(_FailingMessageRepository()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatScreen(request: request(), application: application()),
        ),
      ));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'hello neighbour');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, 'hello neighbour');
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('stream error shows retry state, not empty chat',
        (tester) async {
      DemoStore.instance.demoMode = true;
      addTearDown(() => DemoStore.instance.demoMode = false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          messageRepositoryProvider
              .overrideWithValue(_FailingMessageRepository(streamError: true)),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatScreen(request: request(), application: application()),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    });
  });
}
