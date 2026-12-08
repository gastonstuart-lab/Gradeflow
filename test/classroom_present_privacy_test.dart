import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClassroomPrivacyAuth extends AuthService {
  final User _user = User(
    userId: 'pres-teacher',
    email: 'pres@school.edu.tw',
    fullName: 'Present Teacher',
    createdAt: DateTime(2026, 12, 8),
    updatedAt: DateTime(2026, 12, 8),
  );

  @override
  bool get isInitialized => true;

  @override
  bool get isAuthenticated => true;

  @override
  User? get currentUser => _user;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'ClassroomPresentationView blocks private seat menu/notes/grading on tap, touch and keyboard while Pick, Timer and Exit stay functional',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = _FakeClassroomPrivacyAuth();
    final classService = ClassService();
    final now = DateTime(2026, 9, 1);
    await classService.addClass(
      Class(
        classId: 'cls-pres',
        className: 'J2A Science',
        subject: 'Science',
        schoolYear: '2026',
        term: 'Cycle 1',
        teacherId: 'pres-teacher',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final studentService = StudentService();
    await studentService.addStudent(
      Student(
        studentId: 'stu-alice',
        chineseName: '陳愛麗',
        englishFirstName: 'Alice',
        englishLastName: 'Tan',
        seatNo: '01',
        classId: 'cls-pres',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final seatingService = SeatingService();
    await seatingService.loadLayouts('cls-pres', studentCount: 4);
    await seatingService.addTable('cls-pres', SeatingTableType.round, seatCount: 4);
    final activeLayout = seatingService.activeLayout('cls-pres')!;
    final firstSeat = activeLayout.seats.first;
    await seatingService.assignStudentToSeat(
      'cls-pres',
      firstSeat.seatId,
      'stu-alice',
    );
    await seatingService.updateSeatNote(
      'cls-pres',
      firstSeat.seatId,
      note: 'Needs extra support — CONFIDENTIAL',
      reminder: true,
    );
    await seatingService.setSeatStatus(
      'cls-pres',
      firstSeat.seatId,
      SeatStatusColor.yellow,
    );

    bool exited = false;
    addTearDown(() {
      auth.dispose();
      classService.dispose();
      studentService.dispose();
      seatingService.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: ClassroomPresentationView(
            classId: 'cls-pres',
            className: 'J2A Science',
            subject: 'Science',
            plannerV2: true,
            onExitPresenter: () => exited = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Private notes / reminder icons are hidden in projector view.
    expect(find.byIcon(Icons.notifications_active_outlined), findsNothing);
    expect(find.byIcon(Icons.sticky_note_2_outlined), findsNothing);
    expect(find.textContaining('CONFIDENTIAL'), findsNothing);

    // Tap the occupied seat: only safe student highlight pill appears; NO private action sheet!
    final aliceSeat = find.text('Alice Tan');
    expect(aliceSeat, findsOneWidget);
    await tester.tap(aliceSeat);
    await tester.pumpAndSettle();

    // Verify private menu items are NEVER shown!
    expect(find.text('Add score / Gradebook'), findsNothing);
    expect(find.textContaining('CONFIDENTIAL'), findsNothing);
    expect(find.text('Seat actions'), findsNothing);
    expect(find.text('Seat note'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);

    // Keyboard activation (Space/Enter) also never opens private menu.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Add score / Gradebook'), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);

    // Pick student, Pick table, Timer and Exit remain operational.
    expect(find.text('Pick student'), findsOneWidget);
    expect(find.text('Pick table'), findsOneWidget);
    expect(find.byType(ClassroomTimer), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('classroom-presentation-exit-btn')));
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  });

  testWidgets(
      'Regular ClassroomSurface Tools drawer provides Random groups & Quick poll for the active class',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = _FakeClassroomPrivacyAuth();
    final classService = ClassService();
    final now = DateTime(2026, 9, 1);
    await classService.addClass(
      Class(
        classId: 'cls-reg',
        className: 'J2A Science',
        subject: 'Science',
        schoolYear: '2026',
        term: 'Cycle 1',
        teacherId: 'pres-teacher',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final studentService = StudentService();
    for (int i = 1; i <= 4; i++) {
      await studentService.addStudent(
        Student(
          studentId: 'stu-$i',
          chineseName: '學生$i',
          englishFirstName: 'Student',
          englishLastName: '$i',
          seatNo: '0$i',
          classId: 'cls-reg',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final seatingService = SeatingService();
    await seatingService.loadLayouts('cls-reg', studentCount: 4);

    addTearDown(() {
      auth.dispose();
      classService.dispose();
      studentService.dispose();
      seatingService.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: const ClassroomSurface(classId: 'cls-reg', plannerV2: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Show tools'));
    await tester.pumpAndSettle();

    expect(find.text('Random groups'), findsOneWidget);
    expect(find.text('Quick poll'), findsOneWidget);

    await tester.tap(find.text('Random groups'));
    await tester.pumpAndSettle();
    expect(find.text('Group 1'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Quick poll'));
    await tester.pumpAndSettle();
    expect(find.text('A / B / C / D'), findsOneWidget);
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });
}
