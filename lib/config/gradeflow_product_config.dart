import 'package:gradeflow/config/instructos_branding.dart';

class GradeFlowProductConfig {
  static const String appName = InstructOSBranding.productName;
  static const String marketingTagline = InstructOSBranding.productTagline;
  static const String defaultSchoolName = InstructOSBranding.defaultSchoolName;
  static const String defaultAttendancePortalUrl = String.fromEnvironment(
    'INSTRUCTOS_ATTENDANCE_PORTAL_URL',
    defaultValue: '',
  );

  static const String dashboardWeatherLocationName = String.fromEnvironment(
    'INSTRUCTOS_WEATHER_LOCATION',
    defaultValue: 'Taichung City',
  );
  static const double dashboardWeatherLatitude = 24.1469;
  static const double dashboardWeatherLongitude = 120.6839;
  static const String dashboardWeatherTimeZone = String.fromEnvironment(
    'INSTRUCTOS_WEATHER_TIMEZONE',
    defaultValue: 'Asia/Taipei',
  );

  static const String dashboardLocalNewsQuery = String.fromEnvironment(
    'INSTRUCTOS_NEWS_QUERY',
    defaultValue: 'education technology teaching',
  );
  static const String dashboardLocalNewsLanguage = String.fromEnvironment(
    'INSTRUCTOS_NEWS_LANGUAGE',
    defaultValue: 'en-US',
  );
  static const String dashboardLocalNewsGeo = String.fromEnvironment(
    'INSTRUCTOS_NEWS_GEO',
    defaultValue: 'US',
  );
  static const String dashboardLocalNewsEdition = String.fromEnvironment(
    'INSTRUCTOS_NEWS_EDITION',
    defaultValue: 'US:en',
  );

  static String resolvedSchoolName(String? schoolName) {
    final trimmed = schoolName?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return defaultSchoolName;
    }
    return trimmed;
  }
}
