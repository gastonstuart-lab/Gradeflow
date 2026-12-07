import 'dart:convert';

/// The four independent grading cycles in an academic school year.
enum AcademicCycleId {
  s1Midterm,
  s1Final,
  s2Midterm,
  s2Final;

  String get defaultLabel => switch (this) {
        AcademicCycleId.s1Midterm => 'Semester 1 — Midterm',
        AcademicCycleId.s1Final => 'Semester 1 — Final',
        AcademicCycleId.s2Midterm => 'Semester 2 — Midterm',
        AcademicCycleId.s2Final => 'Semester 2 — Final',
      };

  int get semesterNumber => switch (this) {
        AcademicCycleId.s1Midterm || AcademicCycleId.s1Final => 1,
        AcademicCycleId.s2Midterm || AcademicCycleId.s2Final => 2,
      };

  String get semesterLabel => 'Semester $semesterNumber';

  int get blockIndex => index + 1;

  static AcademicCycleId? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final value in AcademicCycleId.values) {
      if (value.name == raw) return value;
    }
    return null;
  }

  /// Match a period label (e.g. `"Semester 1 — Midterm"`) back to its cycle.
  static AcademicCycleId? matchLabel(String? rawLabel) {
    final normalized = (rawLabel ?? '').trim().toLowerCase();
    if (normalized.isEmpty) return null;
    final hasSem2 =
        normalized.contains('semester 2') || normalized.contains('sem 2') || normalized.contains('s2');
    final hasSem1 =
        normalized.contains('semester 1') || normalized.contains('sem 1') || normalized.contains('s1');
    final isMid = normalized.contains('mid');
    final isFinal = normalized.contains('final') || normalized.contains('end');
    if (hasSem1 && isMid) return AcademicCycleId.s1Midterm;
    if (hasSem1 && isFinal) return AcademicCycleId.s1Final;
    if (hasSem2 && isMid) return AcademicCycleId.s2Midterm;
    if (hasSem2 && isFinal) return AcademicCycleId.s2Final;
    return null;
  }
}

class AcademicCycleRange {
  final AcademicCycleId id;
  final String label;
  final DateTime startDate;
  final DateTime endDate;

  const AcademicCycleRange({
    required this.id,
    required this.label,
    required this.startDate,
    required this.endDate,
  });

  DateTime get normalizedStart =>
      DateTime(startDate.year, startDate.month, startDate.day);

  DateTime get normalizedEnd =>
      DateTime(endDate.year, endDate.month, endDate.day);

  bool containsDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return !d.isBefore(normalizedStart) && !d.isAfter(normalizedEnd);
  }

  int daysRemainingFrom(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return normalizedEnd.difference(d).inDays;
  }

  AcademicCycleRange copyWith({
    String? label,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return AcademicCycleRange(
      id: id,
      label: label ?? this.label,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id.name,
        'label': label,
        'startDate': _isoDate(normalizedStart),
        'endDate': _isoDate(normalizedEnd),
      };

  static AcademicCycleRange? fromJson(Map<String, dynamic> json) {
    final id = AcademicCycleId.fromName(json['id'] as String?);
    final start = DateTime.tryParse('${json['startDate'] ?? ''}');
    final end = DateTime.tryParse('${json['endDate'] ?? ''}');
    if (id == null || start == null || end == null) return null;
    final cleanLabel = (json['label'] as String?)?.trim();
    return AcademicCycleRange(
      id: id,
      label: (cleanLabel == null || cleanLabel.isEmpty)
          ? id.defaultLabel
          : cleanLabel,
      startDate: DateTime(start.year, start.month, start.day),
      endDate: DateTime(end.year, end.month, end.day),
    );
  }
}

class AcademicCalendarConfig {
  final String yearLabel;
  final List<AcademicCycleRange> cycles;
  final DateTime updatedAt;

  const AcademicCalendarConfig({
    required this.yearLabel,
    required this.cycles,
    required this.updatedAt,
  });

  /// Build sensible editable defaults for the school year containing [reference].
  ///
  /// Uses Aug–Jul academic year boundaries (e.g. Sept–Nov S1 Midterm,
  /// Nov–Jan S1 Final, Feb–Apr S2 Midterm, Apr–Jun S2 Final) while letting
  /// teachers customize any date or year label.
  factory AcademicCalendarConfig.defaultsFor(DateTime reference) {
    final startYear =
        reference.month >= 8 ? reference.year : reference.year - 1;
    final endYear = startYear + 1;
    return AcademicCalendarConfig(
      yearLabel: '$startYear–$endYear',
      updatedAt: reference.toUtc(),
      cycles: [
        AcademicCycleRange(
          id: AcademicCycleId.s1Midterm,
          label: AcademicCycleId.s1Midterm.defaultLabel,
          startDate: DateTime(startYear, 9, 1),
          endDate: DateTime(startYear, 11, 13),
        ),
        AcademicCycleRange(
          id: AcademicCycleId.s1Final,
          label: AcademicCycleId.s1Final.defaultLabel,
          startDate: DateTime(startYear, 11, 14),
          endDate: DateTime(endYear, 1, 22),
        ),
        AcademicCycleRange(
          id: AcademicCycleId.s2Midterm,
          label: AcademicCycleId.s2Midterm.defaultLabel,
          startDate: DateTime(endYear, 2, 16),
          endDate: DateTime(endYear, 4, 24),
        ),
        AcademicCycleRange(
          id: AcademicCycleId.s2Final,
          label: AcademicCycleId.s2Final.defaultLabel,
          startDate: DateTime(endYear, 4, 25),
          endDate: DateTime(endYear, 6, 30),
        ),
      ],
    );
  }

  AcademicCycleRange cycleForId(AcademicCycleId id) {
    return cycles.firstWhere(
      (c) => c.id == id,
      orElse: () => AcademicCalendarConfig.defaultsFor(DateTime.now())
          .cycles
          .firstWhere((c) => c.id == id),
    );
  }

  /// Determine which academic cycle matches [date] by configured calendar bounds.
  AcademicCycleRange resolveForDate(DateTime date) {
    for (final cycle in cycles) {
      if (cycle.containsDate(date)) return cycle;
    }
    final d = DateTime(date.year, date.month, date.day);
    AcademicCycleRange? lastEnded;
    for (final cycle in cycles) {
      if (!cycle.normalizedEnd.isAfter(d)) {
        lastEnded = cycle;
      } else if (lastEnded == null) {
        // Before first cycle -> upcoming first cycle.
        return cycle;
      } else {
        // Between cycles -> follow the upcoming next cycle if closer/next.
        return cycle;
      }
    }
    return lastEnded ?? cycles.first;
  }

  /// Suggest the next grading cycle label given already existing/active labels.
  AcademicCycleRange suggestNextCycle(
    Iterable<String> existingLabels, {
    DateTime? now,
  }) {
    final matched = existingLabels
        .map(AcademicCycleId.matchLabel)
        .whereType<AcademicCycleId>()
        .toSet();
    final reference = now ?? DateTime.now();
    final scheduled = resolveForDate(reference);
    if (matched.isEmpty) {
      return scheduled;
    }
    if (now != null &&
        !matched.contains(scheduled.id) &&
        scheduled.containsDate(reference)) {
      return scheduled;
    }
    for (final cycle in cycles) {
      if (!matched.contains(cycle.id)) return cycle;
    }
    // If all 4 already exist, suggest the calendar cycle for today (or final).
    return scheduled;
  }

  AcademicCalendarConfig copyWith({
    String? yearLabel,
    List<AcademicCycleRange>? cycles,
    DateTime? updatedAt,
  }) {
    return AcademicCalendarConfig(
      yearLabel: yearLabel ?? this.yearLabel,
      cycles: cycles ?? this.cycles,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'yearLabel': yearLabel,
        'cycles': [for (final cycle in cycles) cycle.toJson()],
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  static AcademicCalendarConfig? fromJson(Map<String, dynamic> json) {
    final rawCycles = json['cycles'];
    if (rawCycles is! List) return null;
    final parsed = <AcademicCycleRange>[];
    for (final item in rawCycles) {
      if (item is Map<String, dynamic>) {
        final range = AcademicCycleRange.fromJson(item);
        if (range != null) parsed.add(range);
      } else if (item is Map) {
        final range = AcademicCycleRange.fromJson(Map<String, dynamic>.from(item));
        if (range != null) parsed.add(range);
      }
    }
    if (parsed.length != AcademicCycleId.values.length) return null;
    final ordered = [
      for (final id in AcademicCycleId.values)
        parsed.firstWhere((c) => c.id == id),
    ];
    final yearLabel = (json['yearLabel'] as String?)?.trim();
    return AcademicCalendarConfig(
      yearLabel: (yearLabel == null || yearLabel.isEmpty)
          ? AcademicCalendarConfig.defaultsFor(DateTime.now()).yearLabel
          : yearLabel,
      cycles: ordered,
      updatedAt: DateTime.tryParse('${json['updatedAt'] ?? ''}')?.toUtc() ??
          DateTime.now().toUtc(),
    );
  }

  static AcademicCalendarConfig? decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return fromJson(decoded);
      if (decoded is Map) return fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {}
    return null;
  }

  String encode() => jsonEncode(toJson());
}

String _isoDate(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}
