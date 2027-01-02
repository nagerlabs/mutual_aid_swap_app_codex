import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'demo/demo_store.dart';
import 'invite.dart';

/// Deep links to a single listing.
///
/// Share links look like
/// `https://elver-codex.web.app/?listing=<id>` (see
/// listingShareUrl). On web the id arrives in [Uri.base]; on Android
/// the VIEW intent for that host is handed over by MainActivity via
/// the `paylas/deep_link` channel. The id is parked here until the
/// home feed has loaded, then the listing detail opens once.
/// Unknown ids are ignored gracefully by the consumer.
abstract final class DeepLink {
  static const _channel = MethodChannel('paylas/deep_link');

  /// Accept only test Hosting domains and local development links.
  static const Set<String> kAcceptedHosts = {
    'elver-codex.web.app',
    'elver-codex.firebaseapp.com',
  };

  static bool isAcceptedHost(Uri uri) {
    final host = uri.host.toLowerCase();
    return host.isEmpty ||
        host == 'localhost' ||
        host == '127.0.0.1' ||
        kAcceptedHosts.contains(host);
  }

  static String? invitationLanguage;
  static String? parseLanguage(Uri uri) {
    if (!isAcceptedHost(uri)) return null;
    final codes = uri.queryParametersAll['lang'];
    return codes != null && codes.length == 1 ? codes.single : null;
  }

  static String? pendingListingId;
  static InviteVisit? pendingVisit;
  static InviteVisit? parseVisit(Uri uri) {
    if (parseListingId(uri) != null || parseCommunityId(uri) != null) {
      return null;
    }
    return switch (_param(uri, 'visit')) {
      'eindhoven' => InviteVisit.eindhoven,
      'week' => InviteVisit.week,
      _ => null,
    };
  }

  /// Community invite link (`?community=<id>&code=<code>`) waiting
  /// to be opened by the home screen. The code (when present) is
  /// handed to the community screen, which joins immediately if
  /// the code is still valid.
  static String? pendingCommunityId;
  static String pendingCommunityCode = '';

  static String? _param(Uri uri, String key) {
    if (!isAcceptedHost(uri)) return null;
    var raw = uri.queryParameters[key];
    if ((raw == null || raw.trim().isEmpty) && uri.fragment.contains('?')) {
      raw = Uri.tryParse(uri.fragment)?.queryParameters[key];
    }
    final v = raw?.trim() ?? '';
    if (v.isEmpty || v.length > 200) return null;
    return v;
  }

  static String? parseCommunityId(Uri uri) => _param(uri, 'community');
  static String parseCommunityCode(Uri uri) => _param(uri, 'code') ?? '';

  /// Extracts a referral tag (`?ref=`) from [uri], normalized;
  /// null when absent or not a safe tag.
  static String? parseReferral(Uri uri) {
    final tag = normalizeReferralTag(_param(uri, 'ref'));
    return tag.isEmpty ? null : tag;
  }

  /// Extracts the listing id from [uri], or null when there is none.
  ///
  /// Accepts the canonical `?listing=<id>` query parameter and, for
  /// hash-routed copies of the link, `#/?listing=<id>`. Blank or
  /// absurdly long values are rejected.
  static String? parseListingId(Uri uri) => _param(uri, 'listing');

  /// Captures the initial link at startup. Never throws: a missing
  /// channel (iOS, tests) or malformed URL just means no deep link.
  static Future<void> captureInitial() async {
    try {
      // Web: the PWA URL itself. Non-web Uri.base is a file path
      // with no query, so this is a harmless no-op there.
      if (kIsWeb) invitationLanguage = parseLanguage(Uri.base);
      pendingListingId = parseListingId(Uri.base);
      pendingVisit = parseVisit(Uri.base);
      pendingCommunityId = parseCommunityId(Uri.base);
      pendingCommunityCode = parseCommunityCode(Uri.base);
      final ref = parseReferral(Uri.base);
      if (ref != null) DemoStore.instance.setPendingReferral(ref);
      if (pendingListingId == null && pendingCommunityId == null && !kIsWeb) {
        final initial = await _channel
            .invokeMethod<String>('getInitialLink')
            .timeout(const Duration(seconds: 2));
        if (initial != null) {
          final uri = Uri.parse(initial);
          pendingListingId = parseListingId(uri);
          pendingCommunityId = parseCommunityId(uri);
          pendingCommunityCode = parseCommunityCode(uri);
          final ref = parseReferral(uri);
          if (ref != null) DemoStore.instance.setPendingReferral(ref);
        }
      }
    } catch (_) {
      // Deep linking is best-effort; the app must always open.
    }
  }
}
