import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/metrics.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/elver_feed.dart';
import '../widgets/section_page.dart';

class PilotMetricsScreen extends StatefulWidget {
  final Future<PilotMetrics> Function() load;
  const PilotMetricsScreen({super.key, required this.load});

  @override
  State<PilotMetricsScreen> createState() => _PilotMetricsScreenState();
}

class _PilotMetricsScreenState extends State<PilotMetricsScreen> {
  late Future<PilotMetrics> _report = widget.load();

  void _reload() {
    final next = widget.load();
    setState(() {
      _report = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return FutureBuilder<PilotMetrics>(
      future: _report,
      builder: (context, snap) {
        final busy = snap.connectionState != ConnectionState.done;
        return Scaffold(
          backgroundColor: feedSurface(context),
          appBar: sectionBar(context, t.metricsTitle, actions: [
            IconButton(
                tooltip: t.metricsRefresh,
                onPressed: busy ? null : _reload,
                icon: const Icon(Icons.refresh_rounded)),
          ]),
          body: busy
              ? const Center(child: CircularProgressIndicator())
              : snap.hasError
                  ? Center(
                      child: SingleChildScrollView(
                          padding: sectionInsets(context),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(t.actionFailedRetry,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                                onPressed: _reload, child: Text(t.commonRetry)),
                          ])))
                  : _content(t, snap.requireData),
        );
      },
    );
  }

  Widget _content(AppLocalizations t, PilotMetrics m) {
    final pct = NumberFormat.percentPattern(t.localeName);
    final muted = AppColors.mutedOf(context);
    final primary = AppColors.primaryOf(context);
    final referrals = m.referralCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    Widget row(String label, Object value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Text('$value',
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: primary, fontSize: 17)),
        ]));
    Widget panel(IconData icon, String title, List<Widget> children) =>
        Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: AppColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(20)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: primary),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 10),
              ...children,
            ]));
    String rate(double? value) => value == null ? '—' : pct.format(value);
    return ListView(padding: sectionInsets(context), children: [
      if (m.publicOnly)
        panel(Icons.public_rounded, t.metricsScope, [Text(t.metricsScopeHint)]),
      if (m.partial)
        panel(Icons.info_outline_rounded, t.metricsPartial,
            [Text(t.metricsPartialHint)]),
      panel(Icons.people_outline_rounded, t.metricsActivity, [
        row(t.metricsUsers, m.users),
        row(t.metricsPublishers, m.publishers),
        row(t.metricsListings, m.listings),
        if (!m.publicOnly)
          row(t.metricsRespondedListings, m.listingsWithResponse),
        row(t.metricsFinishedListings, m.listingsWithCompletion),
        const Divider(),
        row(t.metricsOpenListings, m.openListings),
        row(t.metricsOffers, m.offers),
        row(t.metricsRequests, m.requests),
      ]),
      if (!m.publicOnly)
        panel(Icons.handshake_outlined, t.metricsApplications, [
          row(t.metricsApplications, m.applications),
          row(t.metricsMatches, m.matches),
          row(t.metricsCompleted, m.completedHelps),
          if (!m.partial) ...[
            const Divider(),
            row(t.metricsResponseRate, rate(m.responseRate)),
            row(t.metricsCompletionRate, rate(m.completionRate)),
          ],
          const SizedBox(height: 8),
          Text(t.metricsMethod,
              style: TextStyle(color: muted, fontSize: 13, height: 1.4)),
        ]),
      if (referrals.isNotEmpty)
        panel(Icons.link_rounded, t.metricsReferrals, [
          for (final item in referrals) row(item.key, item.value),
        ]),
      if (m.communities.isNotEmpty)
        panel(Icons.groups_outlined, t.communityMetricsTitle, [
          for (final c in m.communities)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(c.name),
              subtitle: Text('${t.metricsMembers} · ${c.members}'),
              children: [
                row(t.metricsListings, c.listings),
                row(t.metricsOpenListings, c.openListings),
                if (!m.publicOnly) ...[
                  row(t.communityOnlyBadge, c.communityOnlyListings),
                  row(t.metricsApplications, c.applications),
                  row(t.metricsCompleted, c.completedHelps),
                  if (!m.partial)
                    row(t.metricsResponseRate, rate(c.responseRate)),
                ],
              ],
            ),
        ]),
    ]);
  }
}
