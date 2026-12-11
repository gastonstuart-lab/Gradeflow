import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

typedef HomeSlotBuilder = Widget Function(
    BuildContext context, bool compact, bool tight);

/// Presentation extracted from the approved 72ad2d7 teaching desktop.
/// Slots receive functional content; this widget owns no preview or saved state.
class TeacherHomePresentation extends StatefulWidget {
  const TeacherHomePresentation({
    super.key,
    required this.teacherName,
    required this.now,
    required this.header,
    required this.classCard,
    this.teachingDay,
    required this.shortcuts,
    required this.calendar,
    required this.reminders,
    required this.footer,
    this.headerBuilder,
    this.classCardBuilder,
    this.teachingDayBuilder,
    this.shortcutsBuilder,
    this.desktopLayoutSignature,
  });

  final String teacherName;
  final DateTime now;
  final Widget header;
  final Widget classCard;
  final Widget? teachingDay;
  final Widget shortcuts;
  final Widget Function(bool compact) calendar;
  final Widget Function(bool bounded) reminders;
  final Widget footer;
  final HomeSlotBuilder? headerBuilder;
  final HomeSlotBuilder? classCardBuilder;
  final HomeSlotBuilder? teachingDayBuilder;
  final HomeSlotBuilder? shortcutsBuilder;
  final String? desktopLayoutSignature;

  static bool compactDesktop(Size size) =>
      size.width >= 972 && size.height < 860;

  @override
  State<TeacherHomePresentation> createState() =>
      _TeacherHomePresentationState();
}

class _TeacherHomePresentationState extends State<TeacherHomePresentation> {
  final _stackedMainKey = GlobalKey();
  final _footerKey = GlobalKey();
  double? _fullMinViewportHeight;
  double? _balancedMinViewportHeight;
  double? _tightMinViewportHeight;
  double? _measuredInnerWidth;
  double? _lastStackedHeight;
  double _footerHeight = 18.0;
  bool _stackedCheckScheduled = false;
  bool _footerCheckScheduled = false;

  void _scheduleFooterMeasurement() {
    if (_footerCheckScheduled) return;
    _footerCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _footerCheckScheduled = false;
      if (!mounted) return;
      final size = _footerKey.currentContext?.size;
      if (size == null) return;
      if ((size.height - _footerHeight).abs() > 0.5) {
        setState(() {
          _footerHeight = size.height;
        });
      }
    });
  }

  void _handleTwoColumnOverflow({
    required double neededViewportHeight,
    required double innerWidth,
    required bool compact,
    required bool tight,
  }) {
    if (!mounted) return;
    final sameWidth = _measuredInnerWidth != null &&
        (innerWidth - _measuredInnerWidth!).abs() <= 1.0;
    setState(() {
      if (!sameWidth) {
        _measuredInnerWidth = innerWidth;
        _fullMinViewportHeight = null;
        _balancedMinViewportHeight = null;
        _tightMinViewportHeight = null;
      }
      if (!compact) {
        _fullMinViewportHeight = math.max(
          _fullMinViewportHeight ?? 0.0,
          neededViewportHeight,
        );
      } else if (!tight) {
        _balancedMinViewportHeight = math.max(
          _balancedMinViewportHeight ?? 0.0,
          neededViewportHeight,
        );
      } else {
        _tightMinViewportHeight = math.max(
          _tightMinViewportHeight ?? 0.0,
          neededViewportHeight,
        );
      }
      _lastStackedHeight = null;
    });
  }

  void _scheduleStackedReprobe() {
    if (_stackedCheckScheduled) return;
    _stackedCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _stackedCheckScheduled = false;
      if (!mounted ||
          (_fullMinViewportHeight == null &&
              _balancedMinViewportHeight == null &&
              _tightMinViewportHeight == null)) {
        return;
      }
      final size = _stackedMainKey.currentContext?.size;
      if (size == null) return;
      final previous = _lastStackedHeight;
      _lastStackedHeight = size.height;
      // If stacked content shrank (for example, after clearing a manual
      // class override), re-probe once whether two columns now fit.
      if (previous != null && size.height < previous - 0.5) {
        setState(() {
          _fullMinViewportHeight = null;
          _balancedMinViewportHeight = null;
          _tightMinViewportHeight = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final phone = MediaQuery.sizeOf(context).width < 600;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = dark ? const Color(0xffeef6ff) : const Color(0xff133c67);
    final subtle = dark ? const Color(0xff9fb4c7) : const Color(0xff60758c);
    final line = dark ? const Color(0xff29445e) : const Color(0xffdce8f3);
    final appearance = context.watch<TeacherAppearanceController?>();
    final isCustomPhoto = appearance != null &&
        appearance.enabled &&
        appearance.background == 'custom' &&
        appearance.customImageBytes != null;
    final ambient = appearance != null &&
        appearance.enabled &&
        appearance.background != 'minimal' &&
        (isCustomPhoto || appearance.intensity > 0);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          // For custom uploaded photos, let the shared background + user's chosen
          // contrast overlay control clarity uniformly across Home and Planner.
          colors: isCustomPhoto
              ? const [Colors.transparent, Colors.transparent]
              : (dark
                      ? const [
                          Color(0xff07131f),
                          Color(0xff0a1724),
                          Color(0xff0c1d29)
                        ]
                      : const [
                          Color(0xffe5eff9),
                          Color(0xfff6f9fc),
                          Color(0xffeaf5f3)
                        ])
                  .map((colour) => ambient ? colour.withValues(alpha: .62) : colour)
                  .toList(),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: LayoutBuilder(builder: (context, rootViewport) {
        final inset = phone
            ? 12.0
            : rootViewport.maxWidth < 700
                ? 18.0
                : 36.0;
        final horizontal = math.max(inset, (rootViewport.maxWidth - 1380) / 2);
        final innerWidth = rootViewport.maxWidth - horizontal * 2;
        final wide = innerWidth >= 900;
        final sameWidthGeometry = _measuredInnerWidth != null &&
            (innerWidth - _measuredInnerWidth!).abs() <= 1.0;
        final rootHeight = rootViewport.maxHeight;
        final tight = wide &&
            (rootHeight < 700 ||
                (sameWidthGeometry &&
                    _balancedMinViewportHeight != null &&
                    rootHeight < _balancedMinViewportHeight! - 0.5));
        final compact = tight ||
            (wide &&
                sameWidthGeometry &&
                _fullMinViewportHeight != null &&
                rootHeight < _fullMinViewportHeight! - 0.5);
        final stackedFromFit = wide &&
            sameWidthGeometry &&
            _tightMinViewportHeight != null &&
            rootHeight < _tightMinViewportHeight! - 0.5;
        final gap = tight
            ? ((rootHeight - 780) * 0.06).clamp(6.0, 12.0)
            : compact
                ? ((rootHeight - 760) * 0.05).clamp(10.0, 16.0)
                : ((rootHeight - 950) * 0.06).clamp(12.0, 18.0);
        final topPadding = phone
            ? 12.0
            : tight
                ? ((rootHeight - 760) * 0.08).clamp(8.0, 18.0)
                : compact
                    ? ((rootHeight - 760) * 0.12).clamp(14.0, 28.0)
                    : ((rootHeight - 950) * 0.20).clamp(14.0, 38.0);
        final footerTopGap = tight ? 10.0 : (compact ? 12.0 : 12.0);
        final dockTopClearance =
            OSSpacing.dockHeight + OSSpacing.dockBottomMargin;
        final dockClearance = (tight ? 12 : (compact ? 18 : 24)) + dockTopClearance;
        final twoColumnReserve = math.max(
          dockClearance,
          dockTopClearance + footerTopGap + _footerHeight,
        );
        _scheduleFooterMeasurement();
        final headerWidget =
            widget.headerBuilder?.call(context, compact, tight) ?? widget.header;
        final classCardWidget =
            widget.classCardBuilder?.call(context, compact, tight) ??
                widget.classCard;
        final teachingDayWidget = widget.teachingDayBuilder != null
            ? widget.teachingDayBuilder!(context, compact, tight)
            : widget.teachingDay;
        final shortcutsWidget =
            widget.shortcutsBuilder?.call(context, compact, tight) ??
                widget.shortcuts;
        final main = Column(children: [
          classCardWidget,
          SizedBox(height: phone ? 10 : gap),
          if (teachingDayWidget != null) ...[
            teachingDayWidget,
            SizedBox(height: gap),
          ],
          shortcutsWidget,
        ]);
        return Column(children: [
          headerWidget,
          const Divider(height: 1),
          Expanded(
            child: LayoutBuilder(builder: (context, viewport) {
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontal,
                      topPadding,
                      horizontal,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LayoutBuilder(builder: (context, size) {
                            final greeting = Text(
                              'Welcome, ${widget.teacherName}.',
                              style: TextStyle(
                                fontSize: phone
                                    ? 23
                                    : size.maxWidth < 600
                                        ? 28
                                        : 34,
                                height: 1,
                                letterSpacing: -.8,
                                fontWeight: FontWeight.w900,
                                color: text,
                              ),
                            );
                            final date = Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: dark
                                    ? const Color(0xff102334)
                                    : Colors.white.withValues(alpha: .72),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: line),
                              ),
                              child: Text(
                                '${_weekdays[widget.now.weekday - 1]} · ${widget.now.day} ${_months[widget.now.month - 1]}',
                                style: TextStyle(
                                    color: subtle,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700),
                              ),
                            );
                            if (phone) {
                              return Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [greeting, date],
                              );
                            }
                            if (size.maxWidth < 620) {
                              return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    greeting,
                                    const SizedBox(height: 9),
                                    date
                                  ]);
                            }
                            return Row(
                                children: [Expanded(child: greeting), date]);
                          }),
                          SizedBox(
                              height: phone
                                  ? 10
                                  : tight
                                      ? 6
                                      : compact
                                          ? 10
                                          : 14),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: horizontal),
                    sliver: SliverLayoutBuilder(builder: (context, size) {
                      final available = size.viewportMainAxisExtent -
                          size.precedingScrollExtent -
                          (wide ? twoColumnReserve : dockClearance);
                      final minimum = 360.0 +
                          12 *
                              math.max(
                                  0.0,
                                  MediaQuery.textScalerOf(context).scale(14) -
                                      14);
                      final useTwoColumns =
                          wide && available >= minimum && !stackedFromFit;
                      if (!useTwoColumns && stackedFromFit) {
                        _scheduleStackedReprobe();
                      }
                      final nonContentHeight = rootHeight - available;
                      return SliverToBoxAdapter(
                        child: useTwoColumns
                            ? _DesktopHomeColumns(
                                classCard: classCardWidget,
                                teachingDay: teachingDayWidget,
                                shortcuts: shortcutsWidget,
                                gap: phone ? 10 : gap,
                                compact: compact,
                                tight: tight,
                                layoutSignature: widget.desktopLayoutSignature,
                                maxHeight: available,
                                minHeight: minimum,
                                onOverflow: (neededHeight) =>
                                    _handleTwoColumnOverflow(
                                  neededViewportHeight:
                                      nonContentHeight + neededHeight,
                                  innerWidth: innerWidth,
                                  compact: compact,
                                  tight: tight,
                                ),
                                calendar: widget.calendar(true),
                                reminders: widget.reminders(true),
                              )
                            : Column(children: [
                                NotificationListener<
                                    SizeChangedLayoutNotification>(
                                  onNotification: (_) {
                                    if (stackedFromFit) {
                                      _scheduleStackedReprobe();
                                    }
                                    return false;
                                  },
                                  child: SizeChangedLayoutNotifier(
                                    key: _stackedMainKey,
                                    child: main,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                widget.calendar(false),
                                const SizedBox(height: 20),
                                widget.reminders(false),
                              ]),
                      );
                    }),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                        horizontal, footerTopGap, horizontal, dockClearance),
                    sliver: SliverToBoxAdapter(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: KeyedSubtree(
                          key: _footerKey,
                          child: widget.footer,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),
        ]);
      }),
    );
  }
}

/// Notifies [_DesktopHomeColumns] when Within reach is collapsed or expanded
/// so the right planning column stays stationary while collapsed and tracks
/// the true left-column height (growing or shrinking) when expanded.
class HomeShelfCollapseNotification extends Notification {
  const HomeShelfCollapseNotification(this.collapsed);

  final bool collapsed;
}

/// Measure the existing left stack and distribute available viewport height
/// proportionally across the three left-hand cards while keeping the right
/// planning column aligned (and stationary when Within reach is collapsed).
class _DesktopHomeColumns extends StatefulWidget {
  const _DesktopHomeColumns({
    required this.classCard,
    required this.teachingDay,
    required this.shortcuts,
    required this.gap,
    required this.compact,
    required this.tight,
    this.layoutSignature,
    required this.maxHeight,
    required this.minHeight,
    required this.onOverflow,
    required this.calendar,
    required this.reminders,
  });

  final Widget classCard;
  final Widget? teachingDay;
  final Widget shortcuts;
  final double gap;
  final bool compact;
  final bool tight;
  final String? layoutSignature;
  final double maxHeight;
  final double minHeight;
  final ValueChanged<double> onOverflow;
  final Widget calendar;
  final Widget reminders;

  @override
  State<_DesktopHomeColumns> createState() => _DesktopHomeColumnsState();
}

class _DesktopHomeColumnsState extends State<_DesktopHomeColumns> {
  final _leftKey = GlobalKey();
  final _heroKey = GlobalKey();
  final _railKey = GlobalKey();
  final _shelfKey = GlobalKey();

  double _targetHeight = 0;
  double? _heroHeight;
  double? _railHeight;
  double? _shelfHeight;
  double? _measuredWidth;
  double? _measuredMaxHeight;
  bool _measurementScheduled = false;
  bool _shelfCollapsed = false;

  @override
  void didUpdateWidget(covariant _DesktopHomeColumns oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.compact != oldWidget.compact ||
        widget.tight != oldWidget.tight ||
        widget.layoutSignature != oldWidget.layoutSignature ||
        (widget.gap - oldWidget.gap).abs() > 0.5 ||
        (widget.maxHeight - oldWidget.maxHeight).abs() > 0.5 ||
        (widget.teachingDay == null) != (oldWidget.teachingDay == null)) {
      _resetMeasurement();
    }
  }

  void _resetMeasurement() {
    if (_shelfCollapsed) {
      _measuredMaxHeight = widget.maxHeight;
      return;
    }
    _targetHeight = 0;
    _heroHeight = null;
    _railHeight = null;
    _shelfHeight = null;
    _measuredWidth = null;
    _measuredMaxHeight = null;
  }

  void _scheduleMeasurement() {
    if (_measurementScheduled) return;
    _measurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementScheduled = false;
      if (!mounted) return;
      final leftSize = _leftKey.currentContext?.size;
      if (leftSize == null) return;

      // Keep the right column stationary when Within reach is intentionally
      // collapsed.
      if (_shelfCollapsed && _targetHeight > 0) {
        return;
      }

      // If already distributed for this exact width and maxHeight, verify the
      // natural/unconstrained case only when unallocated.
      if (_heroHeight != null &&
          _measuredWidth != null &&
          (leftSize.width - _measuredWidth!).abs() <= 0.5 &&
          _measuredMaxHeight != null &&
          (widget.maxHeight - _measuredMaxHeight!).abs() <= 0.5) {
        return;
      }

      final heroNatural = _heroKey.currentContext?.size?.height;
      final railNatural = widget.teachingDay != null
          ? _railKey.currentContext?.size?.height
          : 0.0;
      final shelfNatural = _shelfKey.currentContext?.size?.height;
      if (heroNatural == null || railNatural == null || shelfNatural == null) {
        return;
      }

      final gaps = widget.teachingDay != null ? widget.gap * 2 : widget.gap;
      final naturalTotal = heroNatural + railNatural + shelfNatural + gaps;

      // Switch to the usable stacked layout when the left stack runs out of
      // room above the floating dock instead of overflowing into it.
      if (naturalTotal > widget.maxHeight + 0.5) {
        widget.onOverflow(naturalTotal);
        return;
      }

      final targetHeight = math.max(naturalTotal, widget.maxHeight);
      final extra = math.max(0.0, targetHeight - naturalTotal);
      final hasRail = widget.teachingDay != null;
      final heroShare = extra * (hasRail ? 0.42 : 0.56);
      final railShare = extra * (hasRail ? 0.30 : 0.0);
      final shelfShare = extra - heroShare - railShare;

      setState(() {
        _measuredWidth = leftSize.width;
        _measuredMaxHeight = widget.maxHeight;
        _targetHeight = targetHeight;
        _heroHeight = heroNatural + heroShare;
        _railHeight = hasRail ? railNatural + railShare : null;
        _shelfHeight = shelfNatural + shelfShare;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMeasurement();
    final effectiveTarget =
        _targetHeight > 0 ? _targetHeight : widget.minHeight;
    final height = effectiveTarget.clamp(0.0, widget.maxHeight).toDouble();
    final allocated = _heroHeight != null && _shelfHeight != null;
    final calendarHeight = math.min(
      280.0,
      math.min(height * .48, math.max(0.0, height - 180.0)),
    );

    final hero = allocated
        ? SizedBox(
            height: _heroHeight,
            child: KeyedSubtree(key: _heroKey, child: widget.classCard),
          )
        : KeyedSubtree(key: _heroKey, child: widget.classCard);

    final rail = widget.teachingDay == null
        ? null
        : (allocated && _railHeight != null
            ? SizedBox(
                height: _railHeight,
                child: KeyedSubtree(key: _railKey, child: widget.teachingDay!),
              )
            : KeyedSubtree(key: _railKey, child: widget.teachingDay!));

    final shelf = allocated && !_shelfCollapsed
        ? SizedBox(
            height: _shelfHeight,
            child: KeyedSubtree(key: _shelfKey, child: widget.shortcuts),
          )
        : KeyedSubtree(key: _shelfKey, child: widget.shortcuts);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: NotificationListener<HomeShelfCollapseNotification>(
            onNotification: (notification) {
              setState(() {
                _shelfCollapsed = notification.collapsed;
              });
              if (!notification.collapsed) {
                _scheduleMeasurement();
              }
              return false;
            },
            child: NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                if (!_shelfCollapsed && _heroHeight == null) {
                  _scheduleMeasurement();
                }
                return false;
              },
              child: SizeChangedLayoutNotifier(
                key: _leftKey,
                child: Column(
                  children: [
                    hero,
                    SizedBox(height: widget.gap),
                    if (rail != null) ...[
                      rail,
                      SizedBox(height: widget.gap),
                    ],
                    shelf,
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          flex: 2,
          child: SizedBox(
            height: height,
            child: Column(children: [
              SizedBox(height: calendarHeight, child: widget.calendar),
              const SizedBox(height: 12),
              Expanded(child: widget.reminders),
            ]),
          ),
        ),
      ],
    );
  }
}

/// Approved desktop card material and spacing, without domain behavior.
/// Optional frosted rendering for decorative Home surfaces only.
Widget homeGlassSurface(String style, BorderRadius radius, Widget child,
    {double blur = 12}) {
  if (!TeacherAppearanceController.isGlassStyle(style) || blur <= 0) return child;
  return ClipRRect(
    borderRadius: radius,
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
      child: child,
    ),
  );
}

class TeacherHomeCard extends StatelessWidget {
  const TeacherHomeCard({
    super.key,
    required this.title,
    required this.child,
    this.compact = false,
    this.fill = false,
  });
  final String title;
  final Widget child;
  final bool compact;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final appearance = context.watch<TeacherAppearanceController?>();
    final style = appearance?.homeCardsStyle ?? 'original';
    final card = Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 12 : 22),
      decoration: BoxDecoration(
        color: TeacherAppearanceController.surfaceFill(appearance, 'cards',
            dark ? const Color(0xff0d1d2c) : Colors.white.withValues(alpha: .9),
            style, dark: dark),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: dark ? const Color(0xff29445e) : const Color(0xffdce8f3)),
        boxShadow: [
          BoxShadow(
              color: dark
                  ? Colors.black.withValues(alpha: .24)
                  : const Color(0x0c284d78),
              blurRadius: 24,
              offset: const Offset(0, 8))
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: TextStyle(
                color: dark ? const Color(0xffeef6ff) : const Color(0xff133c67),
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -.5)),
        SizedBox(height: compact ? 6 : 18),
        if (fill) Expanded(child: child) else child,
      ]),
    );
    return homeGlassSurface(style, BorderRadius.circular(24), card,
        blur: appearance?.surfaceBlur('cards') ?? 12);
  }
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December'
];
const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday'
];
