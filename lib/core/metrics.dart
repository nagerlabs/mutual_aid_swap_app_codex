import 'models/application_model.dart';
import 'models/request_model.dart';
import 'models/user_model.dart';

/// Owner/admin pilot metrics, computed client-side from data the
/// admin can already read (listings, applications, public
/// profiles). No analytics service, no extra tracking: counts only,
/// derived from existing documents at view time.
class PilotMetrics {
  final bool publicOnly;
  final int publishers;
  final int listingsWithResponse;
  final int listingsWithCompletion;
  final bool partial;
  final List<CommunityPilotMetrics> communities;
  final int users;
  final int listings;
  final int openListings;
  final int offers;
  final int requests;
  final int applications;
  final int matches; // applications that reached active/completed
  final int completedHelps;
  final int chatting; // owner started a chat (response signal)
  final Map<String, int> referralCounts;

  const PilotMetrics({
    required this.publicOnly,
    required this.publishers,
    required this.listingsWithResponse,
    required this.listingsWithCompletion,
    required this.partial,
    required this.communities,
    required this.users,
    required this.listings,
    required this.openListings,
    required this.offers,
    required this.requests,
    required this.applications,
    required this.matches,
    required this.completedHelps,
    required this.chatting,
    required this.referralCounts,
  });

  /// Share of applications the owner responded to (chat started,
  /// selected or completed) — the pilot's response-rate signal.
  double? get responseRate =>
      partial || applications == 0 ? null : (chatting + matches) / applications;

  /// Share of matches that finished as completed help.
  double? get completionRate =>
      partial || matches == 0 ? null : completedHelps / matches;
}

PilotMetrics computePilotMetrics({
  required List<UserModel> users,
  List<({String id, String name, int members})> communities = const [],
  required List<RequestModel> listings,
  required List<ApplicationModel> applications,
  bool partial = false,
  bool publicOnly = false,
}) {
  if (publicOnly) {
    listings = listings.where((r) => r.visibility == 'public').toList();
    applications = const [];
  }
  final referrals = <String, int>{};
  for (final u in users) {
    if (u.referralSource.isNotEmpty) {
      referrals[u.referralSource] = (referrals[u.referralSource] ?? 0) + 1;
    }
  }
  bool isMatch(ApplicationModel a) =>
      a.status == 'active' || a.status == 'completed';
  final ids = listings.map((r) => r.id).where((id) => id.isNotEmpty).toSet();
  final linked = applications.where((a) => ids.contains(a.requestId));
  return PilotMetrics(
    publicOnly: publicOnly,
    publishers: listings
        .map((r) => r.ownerId)
        .where((id) => id.isNotEmpty)
        .toSet()
        .length,
    listingsWithResponse: linked
        .where((a) => a.status == 'chatting' || isMatch(a))
        .map((a) => a.requestId)
        .toSet()
        .length,
    listingsWithCompletion:
        listings.where((r) => r.status == 'completed').length,
    partial: partial,
    communities: computeCommunityMetrics(
        communities: communities,
        listings: listings,
        applications: applications,
        partial: partial),
    users: users.length,
    listings: listings.length,
    openListings: listings.where((r) => r.isOpen && !r.isExpired).length,
    offers: listings.where((r) => r.isOffer).length,
    requests: listings.where((r) => !r.isOffer).length,
    applications: applications.length,
    matches: applications.where(isMatch).length,
    completedHelps: applications.where((a) => a.status == 'completed').length,
    chatting: applications.where((a) => a.status == 'chatting').length,
    referralCounts: referrals,
  );
}

/// Per-community pilot numbers for the admin view: members,
/// listings (total/open/community-only), completed helps and
/// response rate among applications to that community's listings.
class CommunityPilotMetrics {
  final bool partial;
  final String communityId;
  final String name;
  final int members;
  final int listings;
  final int openListings;
  final int communityOnlyListings;
  final int applications;
  final int completedHelps;
  final int chatting;
  final int matches;

  const CommunityPilotMetrics({
    required this.partial,
    required this.communityId,
    required this.name,
    required this.members,
    required this.listings,
    required this.openListings,
    required this.communityOnlyListings,
    required this.applications,
    required this.completedHelps,
    required this.chatting,
    required this.matches,
  });

  double? get responseRate =>
      partial || applications == 0 ? null : (chatting + matches) / applications;
}

List<CommunityPilotMetrics> computeCommunityMetrics({
  required List<({String id, String name, int members})> communities,
  required List<RequestModel> listings,
  required List<ApplicationModel> applications,
  bool partial = false,
}) {
  final listingCommunity = {
    for (final r in listings)
      if (r.communityId.isNotEmpty) r.id: r.communityId,
  };
  final result = <CommunityPilotMetrics>[];
  for (final c in communities) {
    final mine = listings.where((r) => r.communityId == c.id).toList();
    final apps = applications
        .where((a) => listingCommunity[a.requestId] == c.id)
        .toList();
    result.add(CommunityPilotMetrics(
      partial: partial,
      communityId: c.id,
      name: c.name,
      members: c.members,
      listings: mine.length,
      openListings: mine.where((r) => r.isOpen && !r.isExpired).length,
      communityOnlyListings: mine.where((r) => r.isCommunityOnly).length,
      applications: apps.length,
      completedHelps: apps.where((a) => a.status == 'completed').length,
      chatting: apps.where((a) => a.status == 'chatting').length,
      matches: apps
          .where((a) => a.status == 'active' || a.status == 'completed')
          .length,
    ));
  }
  result.sort((a, b) => b.members.compareTo(a.members));
  return result;
}
