import 'dart:convert';

enum CoverStatus {
  outstanding,
  agreed;

  String get label => switch (this) {
        CoverStatus.outstanding => 'Outstanding',
        CoverStatus.agreed => 'Agreed',
      };

  static CoverStatus fromName(String? raw) {
    return CoverStatus.values.where((v) => v.name == raw).firstOrNull ??
        CoverStatus.outstanding;
  }
}

class CoverPeriodSlot {
  final String periodId;
  final String label;
  final int startMinutes;
  final int endMinutes;
  final bool selected;

  const CoverPeriodSlot({
    required this.periodId,
    required this.label,
    required this.startMinutes,
    required this.endMinutes,
    this.selected = true,
  });

  CoverPeriodSlot copyWith({
    String? periodId,
    String? label,
    int? startMinutes,
    int? endMinutes,
    bool? selected,
  }) {
    return CoverPeriodSlot(
      periodId: periodId ?? this.periodId,
      label: label ?? this.label,
      startMinutes: startMinutes ?? this.startMinutes,
      endMinutes: endMinutes ?? this.endMinutes,
      selected: selected ?? this.selected,
    );
  }

  Map<String, dynamic> toJson() => {
        'periodId': periodId,
        'label': label,
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
        'selected': selected,
      };

  factory CoverPeriodSlot.fromJson(Map<String, dynamic> json) {
    return CoverPeriodSlot(
      periodId: json['periodId'] as String? ?? '',
      label: json['label'] as String? ?? '',
      startMinutes: (json['startMinutes'] as num?)?.toInt() ?? 0,
      endMinutes: (json['endMinutes'] as num?)?.toInt() ?? 0,
      selected: json['selected'] as bool? ?? true,
    );
  }
}

String coverDateIso(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String coverHandoverKey({
  required String classId,
  required String dateIso,
  String? lessonSlotKey,
}) {
  final slot = lessonSlotKey?.trim() ?? '';
  return slot.isEmpty ? '$classId::$dateIso' : '$classId::$dateIso::$slot';
}

class CoverHandover {
  final String dateIso;
  final String classId;
  final String lessonSlotKey;
  final String className;
  final String subject;
  final List<CoverPeriodSlot> periods;
  final CoverStatus status;
  final String coverTeacher;
  final String topic;
  final String lessonPlan;
  final String materials;
  final String feedback;
  final DateTime updatedAt;

  const CoverHandover({
    required this.dateIso,
    required this.classId,
    this.lessonSlotKey = '',
    required this.className,
    required this.subject,
    required this.periods,
    required this.status,
    this.coverTeacher = '',
    this.topic = '',
    this.lessonPlan = '',
    this.materials = '',
    this.feedback = '',
    required this.updatedAt,
  });

  String get key => coverHandoverKey(
        classId: classId,
        dateIso: dateIso,
        lessonSlotKey: lessonSlotKey,
      );

  List<CoverPeriodSlot> get selectedPeriods =>
      periods.where((p) => p.selected).toList();

  bool get isPartial =>
      periods.length > 1 &&
      selectedPeriods.isNotEmpty &&
      selectedPeriods.length < periods.length;

  String get formattedPeriodSummary {
    final chosen = selectedPeriods;
    if (chosen.isEmpty) return 'No period selected';
    return chosen.map((p) => p.label).join(', ');
  }

  String get badgeLabel {
    final chosen = selectedPeriods;
    final prefix = status == CoverStatus.agreed ? 'Cover agreed' : 'Cover needed';
    if (periods.length > 1 && chosen.isNotEmpty && chosen.length < periods.length) {
      return '$prefix (${chosen.length}/${periods.length})';
    }
    return prefix;
  }

  CoverHandover copyWith({
    String? dateIso,
    String? classId,
    String? lessonSlotKey,
    String? className,
    String? subject,
    List<CoverPeriodSlot>? periods,
    CoverStatus? status,
    String? coverTeacher,
    String? topic,
    String? lessonPlan,
    String? materials,
    String? feedback,
    DateTime? updatedAt,
  }) {
    return CoverHandover(
      dateIso: dateIso ?? this.dateIso,
      classId: classId ?? this.classId,
      lessonSlotKey: lessonSlotKey ?? this.lessonSlotKey,
      className: className ?? this.className,
      subject: subject ?? this.subject,
      periods: periods ?? this.periods,
      status: status ?? this.status,
      coverTeacher: coverTeacher ?? this.coverTeacher,
      topic: topic ?? this.topic,
      lessonPlan: lessonPlan ?? this.lessonPlan,
      materials: materials ?? this.materials,
      feedback: feedback ?? this.feedback,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'dateIso': dateIso,
        'classId': classId,
        'lessonSlotKey': lessonSlotKey,
        'className': className,
        'subject': subject,
        'periods': periods.map((p) => p.toJson()).toList(),
        'status': status.name,
        'coverTeacher': coverTeacher,
        'topic': topic,
        'lessonPlan': lessonPlan,
        'materials': materials,
        'feedback': feedback,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory CoverHandover.fromJson(Map<String, dynamic> json) {
    final rawPeriods = (json['periods'] as List<dynamic>?) ?? const [];
    return CoverHandover(
      dateIso: json['dateIso'] as String? ?? '',
      classId: json['classId'] as String? ?? '',
      lessonSlotKey: json['lessonSlotKey'] as String? ?? '',
      className: json['className'] as String? ?? '',
      subject: json['subject'] as String? ?? '',
      periods: rawPeriods
          .whereType<Map<String, dynamic>>()
          .map(CoverPeriodSlot.fromJson)
          .toList(),
      status: CoverStatus.fromName(json['status'] as String?),
      coverTeacher: json['coverTeacher'] as String? ?? '',
      topic: json['topic'] as String? ?? '',
      lessonPlan: json['lessonPlan'] as String? ?? '',
      materials: json['materials'] as String? ?? '',
      feedback: json['feedback'] as String? ?? '',
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  static String encodeMap(Map<String, CoverHandover> handovers) {
    return jsonEncode({
      for (final entry in handovers.entries) entry.key: entry.value.toJson(),
    });
  }

  static Map<String, CoverHandover> decodeMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final out = <String, CoverHandover>{};
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is Map<String, dynamic>) {
          final item = CoverHandover.fromJson(value);
          if (item.classId.isNotEmpty && item.dateIso.isNotEmpty) {
            out[item.key] = item;
          }
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }
}
