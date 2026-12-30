import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';
import 'package:gradeflow/config/browser_entry_path_stub.dart'
    if (dart.library.js_interop) 'package:gradeflow/config/browser_entry_path_web.dart'
    as browser_entry;
import 'package:gradeflow/screens/login_screen.dart';
import 'package:gradeflow/screens/class_list_screen.dart';
import 'package:gradeflow/screens/class_detail_screen.dart';
import 'package:gradeflow/screens/student_list_screen.dart';
import 'package:gradeflow/screens/student_detail_screen.dart';
import 'package:gradeflow/screens/native_gradebook_screen.dart';
import 'package:gradeflow/screens/category_management_screen.dart';
import 'package:gradeflow/screens/exam_input_screen.dart';
import 'package:gradeflow/screens/export_screen.dart';
import 'package:gradeflow/screens/final_results_screen.dart';
import 'package:gradeflow/screens/demo_dashboard_preview_screen.dart';
import 'package:gradeflow/screens/communication_hub_screen.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/components/admin/cover_handover_workspace.dart';
import 'package:gradeflow/screens/school_data_inbox_screen.dart';
import 'package:gradeflow/screens/teacher_whiteboard_screen.dart';
import 'package:gradeflow/components/teacher_whiteboard.dart';
import 'package:gradeflow/components/global_system_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:gradeflow/screens/deleted_students_screen.dart';
import 'package:gradeflow/screens/deleted_classes_screen.dart';
import 'package:gradeflow/os/gradeflow_os_shell.dart';
import 'package:gradeflow/os/os_controller.dart';
import 'package:gradeflow/os/os_presenter_mode.dart';
import 'package:gradeflow/os/surfaces/home_surface.dart';
import 'package:gradeflow/os/surfaces/planner_surface.dart';
import 'package:gradeflow/os/surfaces/class_directory_surface.dart';
import 'package:gradeflow/os/surfaces/class_surface.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/os/surfaces/equipment_surface.dart';
import 'package:gradeflow/os/surfaces/teach_surface.dart';
import 'package:gradeflow/services/global_system_shell_service.dart';
import 'package:gradeflow/widgets/teacher_appearance_studio.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

class AppRouter {
  static final _RouterRefreshNotifier _routerRefresh =
      _RouterRefreshNotifier();

  static void refreshRouter() => _routerRefresh.trigger();

  static String? resolveRedirect(BuildContext context, GoRouterState state) {
    try {
      final auth = Provider.of<AuthService>(context, listen: false);
      if (PlannerV2StagingSafety.authenticatedV2Mode) {
        debugPrint('GRADEFLOW_STAGING_REDIRECT uri=${state.uri} '
            'authenticated=${auth.isAuthenticated} '
            'initialized=${auth.isInitialized}');
      }
      final loggingIn = state.matchedLocation == AppRoutes.home;
      final previewing =
          kDebugMode && state.matchedLocation == AppRoutes.previewDashboard;
      if (kDebugMode) {
        debugPrint(
            'GoRouter.redirect from \'${state.matchedLocation}\' | isAuth=${auth.isAuthenticated} isInit=${auth.isInitialized} isLoading=${auth.isLoading}');
      }
      if (!auth.isAuthenticated && !loggingIn && !previewing) {
        return AppRouter.loginRedirectLocationFor(state);
      }
      if (!EquipmentSurface.routeAvailable &&
          state.matchedLocation == AppRoutes.osEquipment) {
        return AppRoutes.osHome;
      }
      final os = Provider.of<GradeFlowOSController?>(context, listen: false);
      final attSvc =
          Provider.of<AttendanceFollowUpService?>(context, listen: false);
      final classSvc = Provider.of<ClassService?>(context, listen: false);
      final uid = auth.currentUser?.userId;
      final grantResolved = attSvc == null || attSvc.isGrantResolvedFor(uid);
      final isOffice = grantResolved && attSvc?.canAccessOfficeView == true;

      if (auth.isAuthenticated && loggingIn) {
        // Hold on login until the active UID's office grant resolves so
        // Office-only staff never flash or land on Teacher Home.
        if (!grantResolved) return null;
        final dest = AppRouter.postAuthDestination(
          state.uri.queryParameters['from'],
          isOfficeUser: isOffice,
        );
        if (os?.presenterMode == true) {
          return PresenterModePolicy.presenterRedirectFor(Uri.parse(dest)) ??
              dest;
        }
        return dest;
      }
      // Office-only staff must never bypass /admin to Teacher Home via URL query.
      // Dual-role staff (who also own classes or class audiences) return false
      // from isOfficeOnlyUser and keep explicit workspace switching intact.
      if (auth.isAuthenticated &&
          grantResolved &&
          state.matchedLocation == AppRoutes.osHome &&
          AppRouter.isOfficeOnlyUser(
            attendanceService: attSvc,
            classService: classSvc,
          )) {
        return AppRoutes.admin;
      }
      if (auth.isAuthenticated && os != null && os.presenterMode) {
        final presenterTarget = PresenterModePolicy.presenterRedirectFor(
          state.uri,
        );
        if (presenterTarget != null &&
            presenterTarget != state.uri.toString()) {
          return presenterTarget;
        }
      }
    } catch (e) {
      debugPrint('GoRouter.redirect error: $e');
      return null; // fail open to avoid blank screen
    }
    return null;
  }

  static String loginRedirectLocationFor(GoRouterState state) {
    return Uri(
      path: AppRoutes.home,
      queryParameters: {'from': state.uri.toString()},
    ).toString();
  }

  static String postAuthDestination(
    String? rawLocation, {
    bool isOfficeUser = false,
  }) {
    final dest = _validatedInternalAppLocation(rawLocation);
    if (dest == null) return isOfficeUser ? AppRoutes.admin : AppRoutes.osHome;
    final parsed = Uri.tryParse(dest);
    if (!isOfficeUser && parsed?.path == AppRoutes.admin) {
      return AppRoutes.osHome;
    }
    if (isOfficeUser &&
        parsed?.path == AppRoutes.osHome &&
        parsed?.queryParameters['workspace'] != 'teacher') {
      return AppRoutes.admin;
    }
    if (!EquipmentSurface.routeAvailable &&
        parsed?.path == AppRoutes.osEquipment) {
      return isOfficeUser ? AppRoutes.admin : AppRoutes.osHome;
    }
    return dest;
  }

  static bool isOfficeOnlyUser({
    required AttendanceFollowUpService? attendanceService,
    required ClassService? classService,
  }) {
    if (attendanceService == null || !attendanceService.canAccessOfficeView) {
      return false;
    }
    final grant = attendanceService.grant;
    if (grant == null) return false;
    final hasClasses = classService != null && classService.classes.isNotEmpty;
    final hasClassAudience =
        grant.audienceIds.any((a) => a.startsWith('class-'));
    if (hasClasses || hasClassAudience) return false;
    return grant.role == NoticeStaffRole.admin ||
        grant.audienceIds.contains('attendance-office');
  }

  // The synthetic-only staging build must respect deep links on full page
  // reload. Flutter web can expose '/' as its platform default route even
  // when the browser address points to an authenticated class workspace.
  static String get _stagingInitialLocation {
    if (!kIsWeb || !PlannerV2StagingSafety.authenticatedV2Mode) {
      return AppRoutes.home;
    }
    final originalPath = browser_entry.capturedBrowserEntryPath();
    debugPrint('GRADEFLOW_STAGING_INIT uri=${Uri.base} originalPath='
        '$originalPath platformRoute='
        '${WidgetsBinding.instance.platformDispatcher.defaultRouteName}');
    // A staging browser deep link must survive an early engine URL rewrite.
    // Reject external/protocol-relative values and reuse normal route rules.
    return _validatedInternalAppLocation(originalPath) ?? AppRoutes.home;
  }

  static final GoRouter router = GoRouter(
    initialLocation: _stagingInitialLocation,
    refreshListenable: _routerRefresh,
    overridePlatformDefaultLocation:
        kIsWeb && PlannerV2StagingSafety.authenticatedV2Mode,
    redirect: resolveRedirect,
    routes: [
      GoRoute(
          path: AppRoutes.osClasses,
          name: 'osClasses',
          pageBuilder: (context, state) => _osPage(state,
              surface: OSSurface.classWorkspace,
              child: const ClassDirectorySurface())),
      GoRoute(
        path: AppRoutes.home,
        name: 'home',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: LoginScreen()),
      ),
      GoRoute(
        path: AppRoutes.dashboard,
        name: 'dashboard',
        redirect: (context, state) =>
            _redirectWithQuery(state, AppRoutes.osPlanner),
      ),
      GoRoute(
        path: AppRoutes.osHome,
        name: 'osHome',
        pageBuilder: (context, state) => _osPage(
          state,
          surface: OSSurface.home,
          child: HomeSurface(
            showClassicTools: state.uri.queryParameters['tools'] == 'classic',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.osPlanner,
        name: 'osPlanner',
        pageBuilder: (context, state) => _osPage(
          state,
          surface: OSSurface.planner,
          child: PlannerSurface(
              initialDate:
                  DateTime.tryParse(state.uri.queryParameters['date'] ?? '')),
        ),
      ),
      GoRoute(
        path: AppRoutes.osInbox,
        name: 'osInbox',
        pageBuilder: (context, state) => _osPage(
          state,
          surface: OSSurface.other,
          child: const SchoolDataInboxScreen(),
        ),
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId',
        name: 'osClass',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: ClassSurface(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/schedule',
        name: 'osClassSchedule',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: ClassDetailScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/students',
        name: 'osClassStudents',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: StudentListScreen(
              classId: classId,
              openAddOnLoad: state.uri.queryParameters['add'] == '1',
            ),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/students/trash',
        name: 'osClassStudentsTrash',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: DeletedStudentsScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/student/:studentId',
        name: 'osClassStudentDetail',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          final studentId = state.pathParameters['studentId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: StudentDetailScreen(classId: classId, studentId: studentId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/gradebook',
        name: 'osClassGradebook',
        onExit: (context, state) =>
            NativeGradebookScreen.canLeave(state.pathParameters['classId']!),
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: NativeGradebookScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/classroom',
        name: 'osClassroom',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: ClassroomSurface(
              classId: classId,
              startInSetup: state.uri.queryParameters['setup'] == '1',
              forcePresenterMode:
                  state.uri.queryParameters['presenter'] == '1',
              // The approved V2 Classroom is available only in guarded,
              // authenticated review modes (dedicated staging or the
              // existing project's Hosting preview channel). Normal live
              // builds retain their previous Classroom behaviour.
              cleanCanvas: PlannerV2StagingSafety.authenticatedV2Mode,
              plannerV2: PlannerV2StagingSafety.authenticatedV2Mode,
            ),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/seating',
        name: 'osClassSeating',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          final os =
              Provider.of<GradeFlowOSController?>(context, listen: false);
          if (os?.presenterMode == true) {
            return Uri(
              path: AppRoutes.osClassroom(classId),
              queryParameters: const {'presenter': '1'},
            ).toString();
          }
          return '${AppRoutes.osClassroom(classId)}?setup=1';
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/categories',
        name: 'osClassCategories',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: CategoryManagementScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/exams',
        name: 'osClassExams',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          final highlightStudentId =
              state.uri.queryParameters['highlightStudentId'];
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: ExamInputScreen(
              classId: classId,
              highlightStudentId: highlightStudentId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/export',
        name: 'osClassExport',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: ExportScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.osClass}/:classId/results',
        name: 'osClassResults',
        pageBuilder: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _osPage(
            state,
            surface: OSSurface.classWorkspace,
            classId: classId,
            child: FinalResultsScreen(classId: classId),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.osTeach,
        name: 'osTeach',
        pageBuilder: (context, state) => _osPage(
          state,
          surface: OSSurface.teach,
          child: TeachSurface(openActivities: state.uri.queryParameters['tool'] == 'activities'),
        ),
      ),
      GoRoute(
        path: AppRoutes.osSettings,
        name: 'osSettings',
        pageBuilder: (context, state) => _osPage(
          state,
          surface: OSSurface.other,
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                tooltip: 'Back to Home',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    context.go(AppRoutes.osHome);
                  }
                },
              ),
              title: const Text('Settings · Appearance'),
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: TeacherSettingsAppearancePanel(embedded: true),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.osEquipment,
        name: 'osEquipment',
        pageBuilder: (context, state) {
          final q = state.uri.queryParameters;
          return _osPage(
            state,
            surface: OSSurface.other,
            child: EquipmentSurface(
              initialDate: DateTime.tryParse(q['date'] ?? ''),
              initialPeriod: int.tryParse(q['period'] ?? ''),
              initialClassId: q['classId'],
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.whiteboard,
        name: 'whiteboard',
        pageBuilder: (context, state) {
          final os = Provider.of<GradeFlowOSController?>(context, listen: false);
          final requestedClassId = state.uri.queryParameters['classId']?.trim();
          final effectiveClassId =
              (requestedClassId != null && requestedClassId.isNotEmpty)
                  ? requestedClassId
                  : os?.activeClassId;
          return _osPage(
            state,
            surface: OSSurface.other,
            classId: effectiveClassId,
            child: TeacherWhiteboardScreen(
              classId: effectiveClassId,
              returnRoute:
                  _validatedInternalAppLocation(state.uri.queryParameters['from']),
              controller: state.extra is TeacherWhiteboardController
                  ? state.extra as TeacherWhiteboardController
                  : null,
            ),
          );
        },
      ),
      if (kDebugMode)
        GoRoute(
          path: AppRoutes.previewDashboard,
          name: 'previewDashboard',
          pageBuilder: (context, state) =>
              const NoTransitionPage(child: DemoDashboardPreviewScreen()),
        ),
      GoRoute(
        path: AppRoutes.communication,
        name: 'communication',
        pageBuilder: (context, state) => _shellPage(
          state,
          CommunicationHubScreen(
            initialTab: state.uri.queryParameters['tab'],
            initialNoticeId: state.uri.queryParameters['noticeId'],
            initialThreadId: state.uri.queryParameters['threadId'],
            initialClassId: state.uri.queryParameters['classId'],
          ),
          surface: OSSurface.communication,
        ),
      ),
      GoRoute(
        path: AppRoutes.admin,
        name: 'admin',
        pageBuilder: (context, state) => NoTransitionPage(
          child: AdminWorkspaceScreen(
            initialTab: state.uri.queryParameters['tab'],
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.classes,
        name: 'classes',
        pageBuilder: (context, state) =>
            _shellPage(state, const ClassListScreen()),
      ),
      GoRoute(
        path: AppRoutes.classTrash,
        name: 'classTrash',
        pageBuilder: (context, state) =>
            _shellPage(state, const DeletedClassesScreen()),
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId',
        name: 'classDetail',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(
            state,
            AppRoutes.osClassWorkspace(classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/students',
        name: 'students',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(state, AppRoutes.osClassStudents(classId));
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/students/trash',
        name: 'studentsTrash',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(
            state,
            AppRoutes.osClassStudentsTrash(classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/student/:studentId',
        name: 'studentDetail',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          final studentId = state.pathParameters['studentId']!;
          return _redirectWithQuery(
            state,
            AppRoutes.osClassStudent(classId, studentId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/gradebook',
        name: 'gradebook',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(
            state,
            AppRoutes.osClassGradebook(classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/seating',
        name: 'classSeating',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(state, AppRoutes.osClassSeating(classId));
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/categories',
        name: 'categories',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(
            state,
            AppRoutes.osClassCategories(classId),
          );
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/exams',
        name: 'exams',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(state, AppRoutes.osClassExams(classId));
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/export',
        name: 'export',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(state, AppRoutes.osClassExport(classId));
        },
      ),
      GoRoute(
        path: '${AppRoutes.cover}/:requestKey',
        name: 'coverHandover',
        pageBuilder: (context, state) {
          final key = Uri.decodeComponent(
            state.pathParameters['requestKey'] ?? '',
          );
          return _fadePage(CoverHandoverWorkspace(requestKey: key));
        },
      ),
      GoRoute(
        path: '${AppRoutes.classDetail}/:classId/results',
        name: 'results',
        redirect: (context, state) {
          final classId = state.pathParameters['classId']!;
          return _redirectWithQuery(state, AppRoutes.osClassResults(classId));
        },
      ),
    ],
  );
}

class AppRoutes {
  static const String home = '/';
  static const String dashboard = '/dashboard';
  static const String whiteboard = '/whiteboard';
  static const String previewDashboard = '/preview/dashboard';
  static const String communication = '/communication';
  static const String admin = '/admin';
  static const String cover = '/cover';
  static const String classes = '/classes';
  static const String classTrash = '/classes/trash';
  static const String classDetail = '/class';
  // GradeFlow OS surfaces
  static const String osHome = '/os/home';
  static const String osPlanner = '/os/planner';
  static const String osClasses = '/os/classes';
  static const String osInbox = '/os/inbox';
  static const String osClass = '/os/class';
  static const String osTeach = '/os/teach';
  static const String osSettings = '/os/settings';
  static const String osEquipment = '/os/equipment';

  static String osClassWorkspace(String classId) => '$osClass/$classId';
  static String osClassTool(String classId, String tool) =>
      '$osClass/$classId/$tool';
  static String osClassSchedule(String classId) =>
      osClassTool(classId, 'schedule');
  static String osClassStudents(String classId) =>
      osClassTool(classId, 'students');
  static String osClassStudent(String classId, String studentId) =>
      '$osClass/$classId/student/$studentId';
  static String osClassStudentsTrash(String classId) =>
      '$osClass/$classId/students/trash';
  static String osClassGradebook(String classId) =>
      osClassTool(classId, 'gradebook');
  static String osClassroom(String classId) =>
      osClassTool(classId, 'classroom');
  static String osClassSeating(String classId) =>
      osClassTool(classId, 'seating');
  static String osClassCategories(String classId) =>
      osClassTool(classId, 'categories');
  static String osClassExams(String classId) => osClassTool(classId, 'exams');
  static String osClassExport(String classId) => osClassTool(classId, 'export');
  static String osClassResults(String classId) =>
      osClassTool(classId, 'results');
}

String? _validatedInternalAppLocation(String? rawLocation) {
  if (rawLocation == null) return null;
  final trimmed = rawLocation.trim();
  if (trimmed.isEmpty || !trimmed.startsWith('/')) {
    return null;
  }

  final parsed = Uri.tryParse(trimmed);
  // Only allow app-internal relative locations, never absolute URLs.
  if (parsed == null || parsed.hasScheme || parsed.hasAuthority) {
    return null;
  }

  final normalized = parsed.toString();
  if (!normalized.startsWith('/') || normalized.startsWith('//')) {
    return null;
  }
  return normalized;
}

CustomTransitionPage<void> _fadePage(Widget child) {
  return CustomTransitionPage<void>(
    child: child,
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.02, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.988, end: 1.0).animate(curved),
            child: child,
          ),
        ),
      );
    },
  );
}

String _redirectWithQuery(GoRouterState state, String path) {
  final query = state.uri.queryParameters;
  if (query.isEmpty) return path;
  return Uri(path: path, queryParameters: query).toString();
}

NoTransitionPage<void> _shellPage(GoRouterState state, Widget child,
    {String? classId, OSSurface surface = OSSurface.other}) {
  return NoTransitionPage<void>(
    child: _OSRouteFrame(
      location: state.uri.path,
      surface: surface,
      classId: classId,
      child: GlobalSystemShellFrame(
        location: state.uri.path,
        showNavigationChrome: false,
        child: child,
      ),
    ),
  );
}

Page<void> _osPage(
  GoRouterState state, {
  required OSSurface surface,
  required Widget child,
  String? classId,
}) {
  return _fadePage(
    _OSRouteFrame(
      location: state.uri.path,
      surface: surface,
      classId: classId,
      child: child,
    ),
  );
}

class _OSRouteFrame extends StatefulWidget {
  const _OSRouteFrame({
    required this.location,
    required this.surface,
    required this.child,
    this.classId,
  });

  final String location;
  final OSSurface surface;
  final String? classId;
  final Widget child;

  @override
  State<_OSRouteFrame> createState() => _OSRouteFrameState();
}

class _OSRouteFrameState extends State<_OSRouteFrame> {
  @override
  void initState() {
    super.initState();
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant _OSRouteFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surface != widget.surface ||
        oldWidget.classId != widget.classId) {
      _scheduleSync();
    }
  }

  void _scheduleSync() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context
          .read<GlobalSystemShellController>()
          .updateLocation(widget.location);
      final auth = context.read<AuthService>();
      final controller = context.read<GradeFlowOSController>();
      if (auth.isInitialized) {
        controller.bindSelectionToUser(auth.currentUser?.userId);
      }
      controller.setSurface(
        widget.surface,
        classId: widget.classId,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final os = Provider.of<GradeFlowOSController?>(context);
    final presenterHydrating = os?.isPresenterHydrating ?? false;
    final presenterActive = os?.presenterMode ?? false;
    final parsedLocation = Uri.tryParse(widget.location);
    if (presenterHydrating) {
      return const GradeFlowOSShell(
        teachMode: true,
        child: Scaffold(
          backgroundColor: Color(0xFF0A0F18),
          body: SizedBox.expand(),
        ),
      );
    }
    final presenterRedirect = presenterActive && parsedLocation != null
        ? PresenterModePolicy.presenterRedirectFor(parsedLocation)
        : null;
    if (presenterActive &&
        parsedLocation != null &&
        !PresenterModePolicy.isPresenterSafeLocation(parsedLocation)) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        GoRouter.maybeOf(context)?.go(presenterRedirect ?? AppRoutes.osHome);
      });
      return const GradeFlowOSShell(
        teachMode: true,
        child: Scaffold(
          backgroundColor: Color(0xFF0A0F18),
          body: SizedBox.expand(),
        ),
      );
    }

    return GradeFlowOSShell(
      teachMode: widget.surface == OSSurface.teach || presenterActive,
      child: widget.child,
    );
  }
}
