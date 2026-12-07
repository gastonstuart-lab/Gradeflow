import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';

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

  static bool compactDesktop(Size size) =>
      size.width >= 972 && size.height < 1070;

  @override
  State<TeacherHomePresentation> createState() =>
      _TeacherHomePresentationState();
}

class _TeacherHomePresentationState extends State<TeacherHomePresentation> {
  final _stackedMainKey = GlobalKey();
  final _footerKey = GlobalKey();
  double? _twoColumnOverflowThreshold;
  double? _measuredInnerWidth;
  bool? _measuredCompact;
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
    required double neededHeight,
    required double innerWidth,
    required bool compact,
  }) {
    if (!mounted) return;
    if (_twoColumnOverflowThreshold == neededHeight &&
        _measuredInnerWidth == innerWidth &&
        _measuredCompact == compact) {
      return;
    }
    setState(() {
      _twoColumnOverflowThreshold = neededHeight;
      _measuredInnerWidth = innerWidth;
      _measuredCompact = compact;
      _lastStackedHeight = null;
    });
  }

  void _scheduleStackedReprobe() {
    if (_stackedCheckScheduled) return;
    _stackedCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _stackedCheckScheduled = false;
      if (!mounted || _twoColumnOverflowThreshold == null) return;
      final size = _stackedMainKey.currentContext?.size;
      if (size == null) return;
      final previous = _lastStackedHeight;
      _lastStackedHeight = size.height;
      // If stacked content shrank (for example, after clearing a manual
      // class override), re-probe once whether two columns now fit.
      if (previous != null && size.height < previous - 0.5) {
        setState(() {
          _twoColumnOverflowThreshold = null;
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
    final ambient = appearance != null &&
        appearance.enabled &&
        appearance.background != 'minimal' &&
        appearance.intensity > 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          // The teacher's neon colour belongs exclusively to the backdrop.
          // Preserve the approved gradient, with slight transparency only
          // when an ambient background is intentionally selected.
          colors: (dark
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
              .map((colour) => ambient ? colour.withValues(alpha: .78) : colour)
              .toList(),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(children: [
        widget.header,
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(builder: (context, viewport) {
            final inset = phone
                ? 12.0
                : viewport.maxWidth < 700
                    ? 18.0
                    : 36.0;
            final horizontal = math.max(inset, (viewport.maxWidth - 1380) / 2);
            final innerWidth = viewport.maxWidth - horizontal * 2;
            final wide = innerWidth >= 900;
            final compact =
                wide && TeacherHomePresentation.compactDesktop(MediaQuery.sizeOf(context));
            final gap = compact ? 6.0 : 18.0;
            final footerTopGap = compact ? 10.0 : 14.0;
            final dockTopClearance =
                OSSpacing.dockHeight + OSSpacing.dockBottomMargin;
            final dockClearance = (compact ? 12 : 24) + dockTopClearance;
            final twoColumnReserve = math.max(
              dockClearance,
              dockTopClearance + footerTopGap + _footerHeight,
            );
            _scheduleFooterMeasurement();
            final main = Column(children: [
              widget.classCard,
              SizedBox(height: phone ? 10 : gap),
              if (widget.teachingDay != null) ...[
                widget.teachingDay!,
                SizedBox(height: gap),
              ],
              widget.shortcuts,
            ]);
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                      horizontal,
                      phone
                          ? 12
                          : compact
                              ? 8
                              : 38,
                      horizontal,
                      0),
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
                            height: compact
                                ? 6
                                : phone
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
                    final minimum = 438.0 +
                        12 *
                            math.max(
                                0.0,
                                MediaQuery.textScalerOf(context).scale(14) -
                                    14);
                    final sameTwoColumnGeometry =
                        _measuredCompact == compact &&
                            _measuredInnerWidth != null &&
                            (innerWidth - _measuredInnerWidth!).abs() <= 1.0;
                    final twoColumnOverflows = sameTwoColumnGeometry &&
                        _twoColumnOverflowThreshold != null &&
                        available < _twoColumnOverflowThreshold! - 0.5;
                    final useTwoColumns =
                        wide && available >= minimum && !twoColumnOverflows;
                    if (!useTwoColumns && twoColumnOverflows) {
                      _scheduleStackedReprobe();
                    }
                    return SliverToBoxAdapter(
                      child: useTwoColumns
                          ? _DesktopHomeColumns(
                              main: main,
                              compact: compact,
                              maxHeight: available,
                              minHeight: minimum,
                              onOverflow: (neededHeight) =>
                                  _handleTwoColumnOverflow(
                                neededHeight: neededHeight,
                                innerWidth: innerWidth,
                                compact: compact,
                              ),
                              calendar: widget.calendar(true),
                              reminders: widget.reminders(true),
                            )
                          : Column(children: [
                              NotificationListener<
                                  SizeChangedLayoutNotification>(
                                onNotification: (_) {
                                  if (twoColumnOverflows) {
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
      ]),
    );
  }
}

/// Measure the existing left stack to keep the planning column aligned.
class _DesktopHomeColumns extends StatefulWidget {
  const _DesktopHomeColumns({
    required this.main,
    required this.compact,
    required this.maxHeight,
    required this.minHeight,
    required this.onOverflow,
    required this.calendar,
    required this.reminders,
  });

  final Widget main;
  final bool compact;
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
  double _expandedHeight = 0;
  double? _measuredWidth;
  bool _measurementScheduled = false;

  @override
  void didUpdateWidget(covariant _DesktopHomeColumns oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.compact != oldWidget.compact) {
      _expandedHeight = 0;
      _measuredWidth = null;
    }
  }

  void _scheduleMeasurement() {
    if (_measurementScheduled) return;
    _measurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementScheduled = false;
      if (!mounted) return;
      final size = _leftKey.currentContext?.size;
      if (size == null) return;
      // Switch to the usable stacked layout when the left stack runs out of
      // room above the floating dock instead of overflowing into it.
      if (size.height > widget.maxHeight + 0.5) {
        widget.onOverflow(size.height);
        return;
      }
      // Retain the expanded height when Within reach is collapsed.
      final expandedHeight = size.width == _measuredWidth
          ? math.max(size.height, _expandedHeight)
          : size.height;
      if (expandedHeight == _expandedHeight && size.width == _measuredWidth) {
        return;
      }
      setState(() {
        _measuredWidth = size.width;
        _expandedHeight = expandedHeight;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMeasurement();
    final height =
        _expandedHeight.clamp(widget.minHeight, widget.maxHeight).toDouble();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _scheduleMeasurement();
              return false;
            },
            child: SizeChangedLayoutNotifier(key: _leftKey, child: widget.main),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          flex: 2,
          child: SizedBox(
            height: height,
            child: Column(children: [
              SizedBox(
                  height: math.min(280.0, height * .54),
                  child: widget.calendar),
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
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 12 : 22),
      decoration: BoxDecoration(
        color:
            dark ? const Color(0xff0d1d2c) : Colors.white.withValues(alpha: .9),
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
