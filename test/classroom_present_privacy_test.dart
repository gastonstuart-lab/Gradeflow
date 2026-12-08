import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/classroom/classroom_materials.dart';
import 'package:gradeflow/components/seating/seating_canvas.dart';
import 'package:gradeflow/models/class.dart';
import 'package:gradeflow/models/seating_layout.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/models/user.dart';
import 'package:gradeflow/os/os_palette.dart';
import 'package:gradeflow/os/surfaces/classroom_presentation_view.dart';
import 'package:gradeflow/os/surfaces/classroom_surface.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/class_service.dart';
import 'package:gradeflow/services/seating_service.dart';
import 'package:gradeflow/services/student_service.dart';
import 'package:gradeflow/services/teacher_appearance_controller.dart';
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

  testWidgets(
      'Dark mode Classroom pairs floor/labels without pale slab or offset gutter and preserves Fit to screen centering',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime(2026, 9, 1);
    final auth = _FakeClassroomPrivacyAuth();
    final classService = ClassService();
    await classService.addClass(
      Class(
        classId: 'cls-dark',
        className: 'J2 Science',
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
          englishFirstName: 'Pupil',
          englishLastName: '$i',
          seatNo: '0$i',
          classId: 'cls-dark',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    final seatingService = SeatingService();
    await seatingService.loadLayouts('cls-dark', studentCount: 4);
    await seatingService.addTable('cls-dark', SeatingTableType.round,
        seatCount: 4);
    final activeDark = seatingService.activeLayout('cls-dark')!;
    await seatingService.assignStudentToSeat(
      'cls-dark',
      activeDark.seats.first.seatId,
      'stu-1',
    );

    addTearDown(() {
      auth.dispose();
      classService.dispose();
      studentService.dispose();
      seatingService.dispose();
    });

    Widget buildClassroom(ThemeData theme) => MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthService>.value(value: auth),
            ChangeNotifierProvider<ClassService>.value(value: classService),
            ChangeNotifierProvider<StudentService>.value(value: studentService),
            ChangeNotifierProvider<SeatingService>.value(value: seatingService),
          ],
          child: MaterialApp(
            theme: theme,
            home: const ClassroomSurface(
              classId: 'cls-dark',
              plannerV2: true,
              cleanCanvas: true,
            ),
          ),
        );

    await tester.pumpWidget(buildClassroom(darkTheme));
    await tester.pumpAndSettle();

    // Must NEVER paint pale sage ColoredBox(0xffe7eee9) over Dark Mode Classroom.
    final paleBoxes = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((box) => box.color == const Color(0xffe7eee9));
    expect(paleBoxes, isEmpty);

    // Must paint dark architectural ClassroomFloorPainter & dark backdrop.
    final painters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ClassroomFloorPainter>()
        .toList();
    expect(painters, isNotEmpty);
    expect(painters.first.dark, isTrue);

    // Pupil label on the room floor uses crisp light mint-white, never low contrast.
    final pupilLabel = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(SeatingCanvas),
            matching: find.textContaining('Pupil'),
          )
          .first,
    );
    expect(pupilLabel.style?.color, const Color(0xffeaf4ef));

    // Room floor sits centered cleanly inside InteractiveViewer.
    final viewer =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first);
    final initialMatrix = Matrix4.copy(viewer.transformationController!.value);
    expect(initialMatrix.getMaxScaleOnAxis(), greaterThan(0.1));

    // Toggling Light <-> Dark keeps centering and updates floor theme cleanly.
    await tester.pumpWidget(buildClassroom(lightTheme));
    await tester.pumpAndSettle();
    final lightPainters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ClassroomFloorPainter>()
        .toList();
    expect(lightPainters.first.dark, isFalse);

    await tester.pumpWidget(buildClassroom(darkTheme));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fit to screen'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
          .transformationController!
          .value,
      initialMatrix,
    );

    // No outer full-width painted panel outside roomBounds in SeatingDesignerView.
    final designerContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(InteractiveViewer).first,
            matching: find.byType(Container),
          )
          .first,
    );
    expect(designerContainer.decoration, isNull);

    // With ambient wallpaper active, Classroom Scaffold is transparent outside the room.
    final appearance = TeacherAppearanceController()
      ..setBackground('aurora')
      ..setEnabled(true);
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
          ChangeNotifierProvider<TeacherAppearanceController>.value(
              value: appearance),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: const ClassroomSurface(
            classId: 'cls-dark',
            plannerV2: true,
            cleanCanvas: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      Colors.transparent,
    );

    // Wide Present view keeps neutral plain OSColors.teachBg outside the room without boxed teachSurface.
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>.value(value: auth),
          ChangeNotifierProvider<ClassService>.value(value: classService),
          ChangeNotifierProvider<StudentService>.value(value: studentService),
          ChangeNotifierProvider<SeatingService>.value(value: seatingService),
          ChangeNotifierProvider<TeacherAppearanceController>.value(
              value: appearance),
        ],
        child: MaterialApp(
          theme: darkTheme,
          home: const ClassroomPresentationView(
            classId: 'cls-dark',
            className: 'J2 Science',
            subject: 'Science',
            cleanCanvas: true,
            plannerV2: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      OSColors.teachBg,
    );
    final presentDesignerContainer = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(InteractiveViewer).first,
            matching: find.byType(Container),
          )
          .first,
    );
    expect(presentDesignerContainer.decoration, isNull);
  });
}
