import '../models/request_model.dart';

abstract class RequestRepository {
  /// Live first page of the merged feed (see pagination.dart).
  /// Older pages load with [loadMoreRequests] and merge into the
  /// same stream; [hasMoreRequests] says whether any sub-query
  /// still has an unfetched page.
  Stream<List<RequestModel>> watchRequests({String? focusId});

  /// Public IDs still present in a confirmed live page. Older retained
  /// documents cannot be relied on for notification previews.
  Set<String> get publicPreviewIds;
  bool get feedConfirmed;
  bool coversSearchFeed(DateTime since,
      {required bool includeBoundary, required bool publicOnly});
  Future<void> loadSearchPage(DateTime since,
      {required bool includeBoundary, required bool publicOnly});

  bool get ownComplete;
  bool get hasMoreRequests;

  /// Fetches the next cursor page of every feed sub-query that is
  /// not exhausted yet. No-op in demo mode (all demo listings are
  /// already local) and while a load is in flight.
  Future<void> loadMoreRequests();

  /// Restarts the feed from the first page (pull-to-refresh).
  void refreshRequests();

  /// Expiry sweep: flips an expired open listing to `expired`
  /// (rules allow exactly that transition for any signed-in user
  /// once the expiry instant passed) and notifies the owner once
  /// (deterministic dedupe id). Returns false when the transition
  /// was denied/already done; never throws.
  Future<bool> sweepExpiredListing(
    RequestModel listing, {
    required String actorId,
    required String actorName,
  });

  /// Single listing by id, or null when it does not exist / is
  /// not readable by the caller. Deep links and notification
  /// routing use this instead of searching the feed stream,
  /// whose first emissions are partial (per-query) and capped.
  Future<RequestModel?> getRequest(String id);

  /// Missing or forbidden returns null. A transient failure must be retried.
  Future<RequestModel?> resolveLink(String id);

  Future<RequestModel> createRequest({
    required String ownerId,
    required String ownerName,
    required String title,
    required String description,
    required String offerCategory,
    String subcategory = '',
    String kind = 'request',
    required int validDays,
    String locationLabel = '',
    String countryCode = '',
    String city = '',
    double? latitude,
    double? longitude,
    String rewardNote = '',
    bool ownerVerified = false,
    int capacity = 1,
    bool groupActivity = false,
    bool repeatWeekly = false,
    String communityId = '',
    String communityName = '',

    /// 'public' | 'community'; null (default) means community-only
    /// when posting into a community, public otherwise.
    String? visibility,
  });

  Future<void> updateRequest(RequestModel request);

  /// Returns true only for the writer that extended the observed cycle.
  Future<bool> renewIfExpired(RequestModel source, DateTime now);
  Future<void> deleteRequest(String id);
  Future<void> setStatus(String id, String status);

  /// Returns the participants at the instant the open group was cancelled.
  Future<RequestModel> cancelEvent(RequestModel source);
  Future<void> setParticipants(String id, List<String> participants);
}
