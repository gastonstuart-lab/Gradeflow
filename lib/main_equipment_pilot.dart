import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/main.dart' show MyApp;
import 'package:gradeflow/os/surfaces/shared_equipment_pilot.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!localEquipmentPilot || !GradeFlowExistingProjectPreview.enabled ||
      GradeFlowExistingProjectPreview.channelId != 'classroom-experience-review') {
    runApp(const MaterialApp(home: Scaffold(body: Text('Local equipment pilot disabled'))));
    return;
  }
  usePathUrlStrategy();
  RendererBinding.instance.ensureSemantics();
  runApp(const MyApp());
}
