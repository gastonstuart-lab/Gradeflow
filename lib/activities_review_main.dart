// Isolated fictional preview: no Firebase, authentication, storage or real records.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gradeflow/theme.dart' show appFontFamily;
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/activities_centre.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  RendererBinding.instance.ensureSemantics();
  runApp(const _ActivitiesReview());
}
class _ActivitiesReview extends StatefulWidget {
  const _ActivitiesReview();
  @override
  State<_ActivitiesReview> createState() => _ActivitiesReviewState();
}
class _ActivitiesReviewState extends State<_ActivitiesReview> {
  static const _names = ['Alex','Bella','Chloe','Daniel','Emma','Finn','Grace','Henry',
    'Isla','Jack','Katie','Leo','Mia','Noah','Olivia'];
  late final ActivitySession _session = ActivitySession(List.generate(_names.length, (i) =>
    Student(studentId: 'fictional-$i', chineseName: '測試${i+1}',
      englishFirstName: _names[i], englishLastName: '', seatNo: '${i+1}', classId: 'fictional',
      createdAt: DateTime(2026), updatedAt: DateTime(2026))));
  @override
  void dispose() { _session.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'InstructOS Activities · fictional preview',
    theme: ThemeData(brightness: Brightness.light, useMaterial3: true, fontFamily: appFontFamily),
    darkTheme: ThemeData(brightness: Brightness.dark, useMaterial3: true, fontFamily: appFontFamily),
    themeMode: ThemeMode.system,
    home: Scaffold(
      appBar: AppBar(
        toolbarHeight: 38,
        centerTitle: true,
        title: const Text(
          'Presenter · Activities preview',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (MediaQuery.sizeOf(context).width >= 600)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  '15 fictional students · local-only',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
        ],
      ),
      body: ActivitiesCentre(session: _session),
    ),
  );
}
