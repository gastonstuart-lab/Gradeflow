class InstructOSBranding {
  static const String productName = 'InstructOS';
  static const String productShortName = 'I/OS';
  static const String productTagline = 'Teaching, organised.';
  static const String legacyName = 'GradeFlow';
  static const String defaultSchoolName = String.fromEnvironment(
    'INSTRUCTOS_DEFAULT_SCHOOL_NAME',
    defaultValue: 'My School',
  );
}
