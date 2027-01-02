import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../../core/demo/demo_store.dart';
import '../../core/models/request_model.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

const feedPaper = Color(0xFFFFFAF3);
bool isGrocerySample(RequestModel r) =>
    kIsWeb &&
    DemoStore.instance.demoMode &&
    r.id == 'demo-3' &&
    r.title == 'Boodschappen voor mijn moeder' &&
    r.subcategory == 'grocery_shopping';
const feedInk = Color(0xFF032F24);
const feedOrange = Color(0xFFFF700C);
Color feedSurface(BuildContext context) =>
    AppColors.isDark(context) ? AppColors.darkBackground : feedPaper;
Color feedForeground(BuildContext context) =>
    AppColors.isDark(context) ? AppColors.darkText : feedInk;

class ElverTopBar extends StatelessWidget {
  final String city;
  final int unread;
  final VoidCallback location, notifications;
  final VoidCallback? onDemo;
  const ElverTopBar(
      {super.key,
      this.onDemo,
      required this.city,
      required this.unread,
      required this.location,
      required this.notifications});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    final compact = onDemo != null && MediaQuery.sizeOf(context).width < 380;
    return Row(children: [
      if (!compact) CustomPaint(size: const Size(40, 34), painter: _Hands(ink)),
      const SizedBox(width: 5),
      ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 68),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Elver',
                  style: TextStyle(
                      fontSize: 29,
                      height: 1,
                      letterSpacing: -1.55,
                      fontWeight: FontWeight.w900,
                      color: ink)))),
      const SizedBox(width: 9),
      SizedBox(
          height: 24,
          child: VerticalDivider(width: 1, color: ink.withOpacity(.16))),
      Expanded(
          child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: location,
                style: TextButton.styleFrom(
                    foregroundColor: ink,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!compact) ...[
                    const Icon(Icons.location_on_rounded,
                        color: feedOrange, size: 20),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                      child: Text(city.isEmpty ? t.feedCity : city,
                          semanticsLabel: city.isEmpty ? t.setMyCity : city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 16))),
                  const Icon(Icons.expand_more_rounded, size: 20),
                ]),
              ))),
      if (onDemo != null)
        Tooltip(
          message: '${t.demoMode} · ${t.navProfile}',
          child: InkWell(
            onTap: onDemo,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                    color: const Color(0xffffe6c8),
                    borderRadius: BorderRadius.circular(16)),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  child: Text('Demo',
                      style: TextStyle(
                          color: Color(0xff82380a),
                          fontWeight: FontWeight.w800,
                          fontSize: 13)),
                ),
              ),
            ),
          ),
        ),
      IconButton(
          tooltip: t.notifications,
          onPressed: notifications,
          icon: Badge(
              isLabelVisible: unread > 0,
              backgroundColor: feedOrange,
              smallSize: 9,
              child: Icon(Icons.notifications_none_rounded,
                  size: 28, color: ink))),
    ]);
  }
}

class ElverWordmark extends StatelessWidget {
  final double size;
  final Color? color;
  const ElverWordmark({super.key, this.size = 30, this.color});
  @override
  Widget build(BuildContext context) {
    final ink = color ?? feedForeground(context);
    return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CustomPaint(
              size: Size(size * 1.4, size * 1.15), painter: _Hands(ink)),
          SizedBox(width: size * .15),
          Text('Elver',
              style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: size,
                  height: 1,
                  letterSpacing: -size * .05)),
        ]));
  }
}

class _Hands extends CustomPainter {
  final Color ink;
  const _Hands(this.ink);
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 44, s.height / 36);
    final p = Paint()..color = feedOrange;
    c.drawPath(
        Path()
          ..moveTo(22, 18)
          ..cubicTo(4, 6, 16, -3, 22, 4)
          ..cubicTo(28, -3, 40, 6, 22, 18)
          ..close(),
        p);
    p.color = ink;
    for (int i = 0; i < 2; i++) {
      c.save();
      if (i == 1) {
        c.translate(44, 0);
        c.scale(-1, 1);
      }
      c.drawPath(
          Path()
            ..moveTo(20.8, 35)
            ..cubicTo(9, 34, 2, 27, 1, 16)
            ..cubicTo(.4, 10, 3.8, 10, 4.2, 15)
            ..quadraticBezierTo(5, 22, 13, 24)
            ..lineTo(8.7, 18.5)
            ..cubicTo(7, 15, 10, 14, 12, 17)
            ..lineTo(18, 22)
            ..quadraticBezierTo(21, 24, 20.8, 35)
            ..close(),
          p);
      c.drawPath(
          Path()
            ..moveTo(7, 20)
            ..quadraticBezierTo(4, 17, 5, 11)
            ..quadraticBezierTo(6, 7, 7.5, 11)
            ..lineTo(8, 15)
            ..quadraticBezierTo(6, 16, 7, 20)
            ..close(),
          p);
      c.restore();
    }
  }

  @override
  bool shouldRepaint(_Hands old) => old.ink != ink;
}

class FeedHero extends StatelessWidget {
  const FeedHero({super.key});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return LayoutBuilder(builder: (context, b) {
      final w = b.maxWidth;
      final h = (w * .402).clamp(136.0, 265.0);
      final dark = AppColors.isDark(context);
      final paper = feedSurface(context);
      return SizedBox(
          height: h,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: paper),
            Align(
                alignment: Alignment.centerRight,
                child: Image.asset('assets/illustrations/street.jpg',
                    width: (h * 2.5).clamp(0.0, w),
                    height: h,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true)),
            DecoratedBox(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [paper, paper, paper.withOpacity(0)],
                        stops: [0, .32, dark ? .61 : .51]))),
            Positioned(
                left: w > 700 ? 30 : 16,
                top: h * .08,
                bottom: h * .16,
                width: w * .436,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.feedSlogan,
                              style: TextStyle(
                                  color: feedForeground(context),
                                  fontSize: w > 700 ? 54 : 36,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1.4,
                                  height: 1.02)),
                          const SizedBox(height: 6),
                          Text(t.feedSubheading,
                              style: TextStyle(
                                  color: feedForeground(context),
                                  fontSize: w > 700 ? 21 : 15,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 7),
                          Transform.rotate(
                              angle: -.05,
                              child: Container(
                                  width: 68,
                                  height: 3.5,
                                  decoration: BoxDecoration(
                                      color: feedOrange,
                                      borderRadius: BorderRadius.circular(5)))),
                        ]))),
          ]));
    });
  }
}

class FeedFilterIcon extends CustomPainter {
  final Color color;
  const FeedFilterIcon(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    for (final center in const [Offset(15, 5), Offset(8, 12), Offset(15, 19)]) {
      canvas.drawLine(Offset(2, center.dy), center.translate(-2.5, 0), stroke);
      canvas.drawCircle(center, 2.5, stroke);
      canvas.drawLine(center.translate(2.5, 0), Offset(22, center.dy), stroke);
    }
  }

  @override
  bool shouldRepaint(FeedFilterIcon oldDelegate) => oldDelegate.color != color;
}

class FeedTabs extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelect;
  const FeedTabs({super.key, required this.selected, required this.onSelect});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    return Row(children: [
      for (final entry in [
        ('all', t.categoryAll),
        ('request', t.feedRequests),
        ('offer', t.filterOffers)
      ])
        Flexible(
            fit: FlexFit.tight,
            flex: entry.$1 == 'request' ? 5 : 3,
            child: Semantics(
                selected: entry.$1 == selected,
                button: true,
                child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => onSelect(entry.$1),
                    child: Center(
                        child: Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 3, vertical: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                color: selected == entry.$1
                                    ? const Color(0xff105b49)
                                    : AppColors.isDark(context)
                                        ? AppColors.darkSurface
                                        : const Color(0xffebe9dc)),
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(entry.$2,
                                    style: TextStyle(
                                        color: selected == entry.$1
                                            ? Colors.white
                                            : ink,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700)))))))),
    ]);
  }
}

class FeedNavigation extends StatelessWidget {
  final int tab, unread;
  final ValueChanged<int> select;
  final VoidCallback create;
  const FeedNavigation(
      {super.key,
      required this.tab,
      required this.unread,
      required this.select,
      required this.create});
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ink = feedForeground(context);
    Widget item(int i, String label, IconData icon, IconData active) {
      final selected = i == tab;
      return Expanded(
          child: Semantics(
              button: true,
              selected: selected,
              child: InkWell(
                  onTap: () => select(i),
                  child: SizedBox(
                      height: 66,
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Badge(
                                isLabelVisible: i == 2 && unread > 0,
                                label: Text('$unread'),
                                backgroundColor: const Color(0xffb93c1b),
                                child: Icon(selected ? active : icon,
                                    color: ink, size: 26)),
                            const SizedBox(height: 3),
                            Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(label,
                                        style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: selected
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: ink)))),
                          ])))));
    }

    return Material(
        color: AppColors.surfaceOf(context),
        child: SafeArea(
            top: false,
            child: Container(
                decoration: BoxDecoration(
                    border: Border(
                        top: BorderSide(color: AppColors.borderOf(context)))),
                child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 940),
                        child: Row(children: [
                          item(0, t.navHome, Icons.home_outlined,
                              Icons.home_rounded),
                          item(1, t.navMap, Icons.map_outlined,
                              Icons.map_rounded),
                          Expanded(
                              child: Center(
                                  heightFactor: 1,
                                  child: IconButton.filled(
                                      tooltip: t.addRequest,
                                      onPressed: create,
                                      style: IconButton.styleFrom(
                                          minimumSize: const Size.square(50),
                                          backgroundColor: feedOrange,
                                          foregroundColor: Colors.white),
                                      icon: const Icon(Icons.add_rounded,
                                          size: 32)))),
                          item(
                              2,
                              t.navConnections,
                              Icons.chat_bubble_outline_rounded,
                              Icons.chat_bubble_rounded),
                          item(3, t.navProfile, Icons.person_outline_rounded,
                              Icons.person_rounded),
                        ]))))));
  }
}
