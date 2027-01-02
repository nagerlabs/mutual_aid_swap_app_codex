import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'demo/demo_store.dart';
import 'owner_actions.dart';
import 'models/community_model.dart';
import 'models/reward_model.dart';
import 'live_pages.dart';
import 'repositories/application_repository.dart';
import 'repositories/application_repository_impl.dart';
import 'repositories/auth_repository.dart';
import 'repositories/auth_repository_impl.dart';
import 'repositories/community_repository.dart';
import 'repositories/demo_repositories.dart';
import 'repositories/message_repository.dart';
import 'repositories/message_repository_impl.dart';
import 'repositories/moderation_repository.dart';
import 'repositories/notification_repository.dart';
import 'repositories/personal_repository.dart';
import 'repositories/photo_repository.dart';
import 'repositories/request_repository.dart';
import 'repositories/rating_repository.dart';
import 'repositories/request_repository_impl.dart';
import 'repositories/user_repository.dart';
import 'repositories/user_repository_impl.dart';

/// Demo modu (yerel/çevrimdışı) açık mı?
final demoModeProvider =
    StateProvider<bool>((ref) => DemoStore.instance.demoMode);

final blockRevisionProvider = StreamProvider.autoDispose<int>((ref) {
  final store = DemoStore.instance;
  return store.blockChanges.map((_) => store.blockRevision);
});

final authRepositoryProvider =
    Provider<AuthRepository>((ref) => AuthRepositoryImpl());

final requestRepositoryProvider = Provider<RequestRepository>((ref) {
  final demo = ref.watch(demoModeProvider);
  return demo ? DemoRequestRepository() : RequestRepositoryImpl();
});

final applicationRepositoryProvider = Provider<ApplicationRepository>((ref) {
  final demo = ref.watch(demoModeProvider);
  return demo ? DemoApplicationRepository() : ApplicationRepositoryImpl();
});

final messageRepositoryProvider = Provider<MessageRepository>((ref) {
  final demo = ref.watch(demoModeProvider);
  return demo ? DemoMessageRepository() : MessageRepositoryImpl();
});

final ratingRepositoryProvider = Provider<RatingRepository>((ref) {
  ref.watch(demoModeProvider);
  return RatingRepository.create();
});

final notificationRepositoryProvider = Provider<NotificationRepository>((ref) {
  ref.watch(demoModeProvider);
  return NotificationRepository.create();
});

final ownerActionsProvider = Provider<OwnerActions>((ref) => OwnerActions(
    ref.watch(applicationRepositoryProvider),
    ref.watch(requestRepositoryProvider),
    ref.watch(notificationRepositoryProvider)));

final moderationRepositoryProvider = Provider<ModerationRepository>((ref) {
  ref.watch(demoModeProvider);
  return ModerationRepository();
});

final personalRepositoryProvider = Provider<PersonalRepository>((ref) {
  ref.watch(demoModeProvider);
  return PersonalRepository();
});

final photoRepositoryProvider = Provider<PhotoRepository>((ref) {
  ref.watch(demoModeProvider);
  return PhotoRepository.create();
});

final communityRepositoryProvider = Provider<CommunityRepository>((ref) {
  ref.watch(demoModeProvider);
  return CommunityRepository.create();
});

final discoveryGroupsProvider =
    StreamProvider.autoDispose<LoadedRows<CommunityModel>>(
        (ref) => ref.watch(communityRepositoryProvider).watchCommunities());

final joinedGroupsProvider = StreamProvider.autoDispose
    .family<List<CommunityModel>, String>(
        (ref, uid) => ref.watch(communityRepositoryProvider).watchJoined(uid));

final reviewPagesProvider = StreamProvider.autoDispose
    .family<LoadedRows<RewardModel>, (String, bool)>((ref, key) => ref
        .watch(ratingRepositoryProvider)
        .watchRatingsFor(key.$1, sent: key.$2));

final userRepositoryProvider = Provider<UserRepository>((ref) {
  final demo = ref.watch(demoModeProvider);
  return demo ? DemoUserRepository() : UserRepositoryImpl();
});

/// Live profile display name by uid ('' when unknown). List
/// surfaces resolve names through this instead of trusting the
/// denormalized snapshot stored on listings/messages, so a
/// profile rename shows up everywhere, including old listings.
final displayNameProvider =
    FutureProvider.autoDispose.family<String, String>((ref, uid) async {
  if (uid.isEmpty) return '';
  try {
    return await ref.watch(userRepositoryProvider).getDisplayName(uid);
  } catch (_) {
    return '';
  }
});

/// Synchronous current Firebase user for actions (create listing, send
/// message, save profile). Reading the StreamProvider below with
/// valueOrNull at action time can still be loading if nothing has
/// listened to it yet, which previously produced an empty uid and
/// Firestore permission-denied writes in real mode.
User? currentFirebaseUser() {
  try {
    return FirebaseAuth.instance.currentUser;
  } catch (_) {
    return null;
  }
}

String currentFirebaseUid() => currentFirebaseUser()?.uid ?? '';

final currentUserProvider = StreamProvider<User?>((ref) {
  try {
    return FirebaseAuth.instance.authStateChanges();
  } catch (_) {
    return const Stream<User?>.empty();
  }
});
