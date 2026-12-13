import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/presentation_stage.dart';
import 'package:gradeflow/os/activities/presentation_audio.dart';
import 'package:gradeflow/os/activities/activity_audio_stub.dart';
import 'package:gradeflow/os/activities/presentation_result.dart';
import 'package:gradeflow/os/activities/activity_library.dart';
import 'package:gradeflow/services/local_activity_library_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/models/student.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/activities_centre.dart';

class _RecordingAudio extends ActivityAudio {
  final cues = <String>[];
  @override void countdown() => cues.add('count');
  @override void go() => cues.add('go');
  @override void tick() => cues.add('tick');
  @override void finish() => cues.add('finish');
}

void main() {
  testWidgets('hub opens teams and wheel, preserves teams, shows English labels', (tester) async {
    tester.view.physicalSize = const Size(1440,900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession(List.generate(8, (i) => Student(
      studentId: 'fictional-$i', chineseName: '測試$i',
      englishFirstName: 'Sample$i', englishLastName: '', classId: 'demo',
      createdAt: DateTime(2026), updatedAt: DateTime(2026))));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ActivitiesCentre(session: s))));
    await tester.tap(find.byKey(const ValueKey('activity-teams')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-generate-teams')));
    await tester.pumpAndSettle();
    expect(find.text('Sample0'), findsOneWidget);
    expect(s.teams.length, 2);
    await tester.tap(find.text('Activities'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-wheel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-start-selection')));
    await tester.pumpAndSettle();
    expect(s.picked.length, 1);
    expect(s.teams.length, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });
  testWidgets('phone supports all tools and shared lesson state without overflow', (tester) async {
    tester.view.physicalSize = const Size(390,844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession(List.generate(15, (i) => Student(
      studentId: 'fictional-$i', chineseName: '測試$i',
      englishFirstName: 'Sample$i', englishLastName: '', classId: 'demo',
      seatNo: '${i+1}', createdAt: DateTime(2026), updatedAt: DateTime(2026))));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsWidgets);
      await tester.tap(target.hitTestable().first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    Future<void> open(String name) => tap(find.byKey(ValueKey('activity-$name')));
    Future<void> hub() => tap(find.text('Activities'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ActivitiesCentre(session: s))));
    await open('pairs');
    await tap(find.byKey(const ValueKey('activity-generate-teams')));
    expect(s.teams.map((t) => t.length), [3,2,2,2,2,2,2]);
    await hub();
    await open('scores');
    await tap(find.text('+1'));
    expect(s.scores.first, 1);
    await hub();
    await open('order');
    await tap(find.text('Generate order'));
    expect(s.order.length, 15);
    final first = s.order.first;
    await tap(find.text('Next speaker'));
    expect(s.order.last, first);
    await hub();
    await open('race');
    await tap(find.byKey(const ValueKey('activity-start-selection')));
    expect(s.picked.length, 1);
    await hub();
    await open('draw');
    await tap(find.byKey(const ValueKey('activity-start-selection')));
    expect(s.picked.length, 2);
    await hub();
    await open('mystery');
    await tap(find.text('Box 1'));
    expect(find.text('Describe something in three sentences.'), findsOneWidget);
    await hub();
    await open('chance');
    await tap(find.text('Roll dice'));
    await tap(find.text('Flip coin'));
    expect(find.text('Heads').evaluate().isNotEmpty || find.text('Tails').evaluate().isNotEmpty, isTrue);
    expect(s.scores.first, 1);
    expect(s.teams.length, 7);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('appearance follows application, switches independently and preserves scores', (tester) async {
    final s = ActivitySession([Student(studentId:'sample', chineseName:'測試',
      englishFirstName:'Sample', englishLastName:'', classId:'fictional',
      createdAt:DateTime(2026), updatedAt:DateTime(2026))]);
    s.makeTeams(1);
    s.score(0, 5);
    final background = find.byKey(const ValueKey('activities-background'));
    final toggle = find.byKey(const ValueKey('activity-appearance-toggle'));
    Color colour() => tester.widget<ColoredBox>(background).color;
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: Scaffold(body: ActivitiesCentre(session:s))));
    expect(colour(), const Color(0xff0a1422));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.appearance, ActivityAppearance.light);
    expect(colour(), const Color(0xffedf3f8));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.appearance, ActivityAppearance.dark);
    expect(colour(), const Color(0xff0a1422));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(s.appearance, ActivityAppearance.followApp);
    await tester.pumpWidget(MaterialApp(theme: ThemeData.light(),
      home: Scaffold(body: ActivitiesCentre(session:s))));
    await tester.pumpAndSettle();
    expect(colour(), const Color(0xffedf3f8));
    expect(s.scores.single, 5);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('root immersive stage hides app chrome and preserves session on exit', (tester) async {
    tester.view.physicalSize = const Size(1440,900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession([Student(studentId:'demo', chineseName:'測試',
      englishFirstName:'Demo', englishLastName:'', classId:'fictional',
      createdAt:DateTime(2026), updatedAt:DateTime(2026))]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(appBar: AppBar(title: const Text('App toolbar')),
      body: ActivitiesCentre(session:s))));
    await tester.tap(find.byKey(const ValueKey('activity-race')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projector view'));
    await tester.pumpAndSettle();
    expect(find.text('Exit stage').hitTestable(), findsOneWidget);
    expect(find.text('App toolbar').hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('race-track')).hitTestable(), findsOneWidget);
    await tester.tap(find.text('Lane view'));
    await tester.pumpAndSettle();
    expect(find.text('Arena view'), findsOneWidget);
    await tester.tap(find.text('Arena view'));
    await tester.pumpAndSettle();
    expect(find.text('Lane view'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('activity-start-selection')));
    await tester.pumpAndSettle();
    expect(s.picked.length, 1);
    await tester.tap(find.text('Exit stage'));
    await tester.pumpAndSettle();
    expect(find.text('App toolbar').hitTestable(), findsOneWidget);
    expect(s.picked.length, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('custom wheel preset draws without using student turns', (tester) async {
    tester.view.physicalSize = const Size(1440,900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession([Student(studentId:'demo', chineseName:'測試',
      englishFirstName:'Demo', englishLastName:'', classId:'fictional',
      createdAt:DateTime(2026), updatedAt:DateTime(2026))]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ActivitiesCentre(session:s))));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target.first);
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }
    await tap(find.byKey(const ValueKey('activity-wheel')));
    await tap(find.text('Custom entries'));
    await tap(find.text('Edit entries'));
    await tap(find.text('Speaking prompts'));
    await tap(find.text('Save entries'));
    expect(s.customEntries.length,6);
    await tap(find.byKey(const ValueKey('activity-start-selection')));
    expect(s.customPicked.length,1);
    expect(s.picked,isEmpty);
    await tap(find.text('Student names'));
    await tap(find.byKey(const ValueKey('activity-start-selection')));
    expect(s.picked.length,1);
    expect(s.customPicked.length,1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('switching tools restores completed activity but cancels an unfinished pick', (tester) async {
    tester.view.physicalSize = const Size(1440,900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession(List.generate(4,(i)=>Student(
      studentId:'demo-$i',chineseName:'測試$i',englishFirstName:'Demo$i',
      englishLastName:'',classId:'fictional',createdAt:DateTime(2026),updatedAt:DateTime(2026))));
    Widget activity() => MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s)));
    Future<void> leave() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(activity());
    await tester.tap(find.byKey(const ValueKey('activity-wheel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-start-selection')));
    await tester.pumpAndSettle();
    expect(s.picked.length,1);
    final chosen=s.lastPick!;
    await leave();
    await tester.pumpWidget(activity());
    await tester.pumpAndSettle();
    expect(find.text(s.label(chosen)),findsWidgets);
    expect(find.byKey(const ValueKey('activity-start-selection')),findsOneWidget);
    expect(s.picked.length,1);
    await tester.tap(find.byKey(const ValueKey('activity-start-selection')));
    await tester.pump(const Duration(milliseconds:200));
    await leave();
    expect(s.picked.length,1);
    await tester.pumpWidget(activity());
    await tester.pumpAndSettle();
    expect(find.text('SELECTED'),findsNothing);
    expect(s.picked.length,1);
    expect(tester.takeException(),isNull);
    await leave();
    s.dispose();
  });

  test('shared stage releases late fullscreen success after closing', () async {
    final pending = Completer<bool>();
    final calls = <bool>[];
    final stage = PresentationStageController(
      fullscreenAvailable:()=>true, fullscreenActive:()=>false,
      setFullscreen:(enable) {calls.add(enable); return enable ? pending.future : Future.value(true);},
    );
    stage.enter();
    expect(stage.visible,isTrue);
    stage.leave();
    expect(stage.visible,isFalse);
    expect(calls,[true]);
    pending.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls,[true,false]);
    stage.dispose();
  });

  test('shared stage preserves fullscreen that existed before entry', () async {
    final calls = <bool>[];
    final stage = PresentationStageController(
      fullscreenAvailable:()=>true, fullscreenActive:()=>true,
      setFullscreen:(enable) async {calls.add(enable);return true;},
    );
    stage.enter();
    stage.leave();
    stage.dispose();
    expect(calls,isEmpty);
  });

  test('shared audio deduplicates frame cues, resets between games and honours mute', () {
    final output = _RecordingAudio();
    final audio = PresentationAudio(output: output);
    audio.begin(enabled:true,volume:.5);
    audio.countdownFrame(3);
    audio.countdownFrame(3);
    audio.countdownFrame(2);
    audio.countdownFrame(0);
    audio.countdownFrame(0);
    audio.wheelFrame(angle:0,entrants:4,elapsed:0);
    audio.wheelFrame(angle:2,entrants:4,elapsed:.02);
    audio.wheelFrame(angle:2,entrants:4,elapsed:.10);
    audio.finish();
    expect(output.cues,['count','count','go','tick','tick','finish']);
    audio.setEnabled(false);
    audio.finish();
    audio.countdownFrame(1);
    audio.preview();
    expect(output.cues.length,6);
    audio.begin(enabled:true,volume:.2);
    audio.countdownFrame(3);
    expect(output.cues.last,'count');
    expect(output.cues.length,7);
    audio.dispose();
  });

  test('sound test restores enabled audio on a fresh teaching tool without autoplay', () {
    final output = _RecordingAudio();
    final audio = PresentationAudio(output: output);
    expect(output.cues,isEmpty);
    audio.previewFromGesture(enabled:true,volume:.3);
    expect(output.cues,['go']);
    audio.previewFromGesture(enabled:false,volume:.3);
    expect(output.cues,['go']);
    audio.dispose();
  });

  testWidgets('result displays full prompt and suppresses decorative animation on reduced motion', (tester) async {
    const prompt = 'Describe your favourite place and explain why you would recommend it to a friend.';
    await tester.pumpWidget(const MaterialApp(home:MediaQuery(
      data:MediaQueryData(size:Size(390,844),disableAnimations:true),
      child:Scaffold(body:PresentationResult(name:prompt,narrow:true)))));
    final text = tester.widget<Text>(find.text(prompt));
    expect(text.maxLines,isNull);
    expect(find.byType(TweenAnimationBuilder<double>),findsNothing);
    expect(tester.takeException(),isNull);
  });

  test('activity library retains saved sets, validates edits and preserves data after invalid changes', () async {
    final store=MemoryActivityLibraryStore();
    final first=ActivityLibrary(store:store);
    await first.save(title:'Science',source:'Water\nIce\nSteam\nWater');
    final second=ActivityLibrary(store:store);
    await second.load();
    expect(second.items.single.entries,['Water','Ice','Steam']);
    final id=second.items.single.id;
    await expectLater(second.save(id:id,title:'Invalid',source:'Only one'),throwsFormatException);
    expect(second.items.single.title,'Science');
    await second.save(id:id,title:'States of matter',source:'Solid\nLiquid\nGas');
    final third=ActivityLibrary(store:store);
    await third.load();
    expect(third.items.single.title,'States of matter');
    await third.remove(id);
    final fourth=ActivityLibrary(store:store);
    await fourth.load();
    expect(fourth.items,isEmpty);
  });

  testWidgets('saved content can be opened as a wheel and mystery challenges', (tester) async {
    tester.view.physicalSize=const Size(1280,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final library=ActivityLibrary();
    await library.save(title:'Vocabulary',source:'Apple\nBanana\nCherry');
    final s=ActivitySession([],library:library);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s))));
    await tester.tap(find.text('Activity library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use in wheel'));
    await tester.pumpAndSettle();
    expect(s.customEntries,['Apple','Banana','Cherry']);
    expect(s.customWheel,isTrue);
    await tester.tap(find.text('Saved activities'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use as mystery boxes'));
    await tester.pumpAndSettle();
    expect(s.mysteryEntries,['Apple','Banana','Cherry']);
    await tester.tap(find.text('Box 1'));
    await tester.pumpAndSettle();
    expect(find.text('Apple'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('Quiz Arena reveals an answer and awards shared team points only once', (tester) async {
    tester.view.physicalSize=const Size(1440,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession(List.generate(4,(i)=>Student(studentId:'quiz-$i',
      chineseName:'測試$i',englishFirstName:'Demo$i',englishLastName:'',classId:'fictional',
      createdAt:DateTime(2026),updatedAt:DateTime(2026))));
    s.makeTeams(2);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s))));
    Future<void> tap(Finder f) async {await tester.ensureVisible(f.first);await tester.tap(f.first);await tester.pumpAndSettle();}
    await tap(find.byKey(const ValueKey('activity-quiz')));
    await tap(find.text('Try sample quiz'));
    await tap(find.text('Start quiz'));
    await tap(find.byKey(const ValueKey('quiz-answer-0')));
    await tap(find.text('Reveal answer'));
    expect(find.text('Correct answer: Solid'),findsOneWidget);
    await tap(find.text('Team 1 +1'));
    expect(s.scores.first,1);
    expect(find.text('Team 1 · awarded'),findsOneWidget);
    await tap(find.text('Activities'));
    await tap(find.byKey(const ValueKey('activity-scores')));
    expect(s.scores.first,1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  test('device activity library isolates fictional teacher accounts and reloads content', () async {
    SharedPreferences.setMockInitialValues({});
    ActivityLibrary forOwner(String owner) =>
      ActivityLibrary(store:LocalActivityLibraryStore(owner));
    final teacherA=forOwner('fictional-a');
    final teacherB=forOwner('fictional-b');
    await teacherA.save(title:'Science words',source:'Ice\nSteam');
    await teacherB.load();
    expect(teacherB.items,isEmpty);
    await teacherB.save(title:'English words',source:'Run\nWalk');
    final restoredA=forOwner('fictional-a');
    final restoredB=forOwner('fictional-b');
    await restoredA.load();
    await restoredB.load();
    expect(restoredA.items.single.title,'Science words');
    expect(restoredA.items.single.entries,['Ice','Steam']);
    expect(restoredB.items.single.title,'English words');
    await restoredA.remove(restoredA.items.single.id);
    final stillB=forOwner('fictional-b');
    await stillB.load();
    expect(stillB.items.single.title,'English words');
  });

  test('corrupted local library is not silently overwritten', () async {
    const key='activities.library.v1.fictional-corrupt';
    SharedPreferences.setMockInitialValues({key:'invalid JSON'});
    final library=ActivityLibrary(store:LocalActivityLibraryStore('fictional-corrupt'));
    await expectLater(library.load(),throwsFormatException);
    await expectLater(library.save(title:'New',source:'A\nB'),throwsFormatException);
    expect((await SharedPreferences.getInstance()).getString(key),'invalid JSON');
  });

  testWidgets('team rename and projector ranking preserve shared scores', (tester) async {
    tester.view.physicalSize=const Size(1280,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession(List.generate(6,(i)=>Student(
      studentId:'rank-$i',chineseName:'測試$i',englishFirstName:'Demo$i',
      englishLastName:'',classId:'fictional',createdAt:DateTime(2026),updatedAt:DateTime(2026))));
    s.makeTeams(3,byCount:true);
    s.score(0,2);s.score(1,5);s.score(2,5);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s))));
    Future<void> tap(Finder f) async {await tester.ensureVisible(f.first);await tester.tap(f.first);await tester.pumpAndSettle();}
    await tap(find.byKey(const ValueKey('activity-scores')));
    await tap(find.text('Edit team').at(1));
    await tester.enterText(find.byType(TextFormField),'Rockets');
    await tap(find.text('Save team'));
    expect(s.teamName(1),'Rockets');
    expect(s.scores,[2,5,5]);
    await tap(find.text('Projector view'));
    expect(find.byKey(const ValueKey('competition-leaderboard')),findsOneWidget);
    expect(find.text('Classroom Championship'),findsOneWidget);
    expect(find.text('#1 · Rockets'),findsOneWidget);
    expect(find.text('#1 · Team 3'),findsOneWidget);
    expect(find.text('#3 · Team 1'),findsOneWidget);
    await tap(find.text('Exit stage'));
    expect(s.scores,[2,5,5]);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('projector quiz can award a team before advancing and cancel destructive score reset', (tester) async {
    tester.view.physicalSize=const Size(1280,720);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession(List.generate(4,(i)=>Student(studentId:'stage-$i',
      chineseName:'測試$i',englishFirstName:'Demo$i',englishLastName:'',classId:'fictional',
      createdAt:DateTime(2026),updatedAt:DateTime(2026))));
    s.makeTeams(2);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s))));
    Future<void> tap(Finder f) async {await tester.ensureVisible(f.first);await tester.tap(f.first);await tester.pumpAndSettle();}
    await tap(find.byKey(const ValueKey('activity-quiz')));
    await tap(find.text('Try sample quiz'));
    await tap(find.text('Start quiz'));
    await tap(find.text('Projector view'));
    await tap(find.text('Reveal answer'));
    await tap(find.text('Team 1 +1'));
    expect(s.scores.first,1);
    await tap(find.text('Next question'));
    expect(s.quiz.index,1);
    await tap(find.text('Exit stage'));
    await tap(find.text('Activities'));
    await tap(find.byKey(const ValueKey('activity-scores')));
    await tap(find.text('Reset scores'));
    await tap(find.text('Cancel'));
    expect(s.scores.first,1);
    await tap(find.text('Activities'));
    await tap(find.byKey(const ValueKey('activity-teams')));
    await tap(find.byKey(const ValueKey('activity-generate-teams')));
    await tap(find.text('Cancel'));
    expect(s.scores.first,1);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('compact desktop displays entire activity catalogue at 1280 by 720', (tester) async {
    tester.view.physicalSize=const Size(1280,720);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession([]);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Column(children:[
      const SizedBox(height:96),
      Expanded(child:ActivitiesCentre(session:s)),
    ]))));
    await tester.pumpAndSettle();
    final last=find.byKey(const ValueKey('activity-quiz'));
    expect(last,findsOneWidget);
    expect(tester.getBottomRight(last).dy,lessThanOrEqualTo(720));
    expect(last.hitTestable(),findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('Start quiz'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('phone scroll reaches and opens the final activity', (tester) async {
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession([]);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ActivitiesCentre(session:s))));
    final last=find.byKey(const ValueKey('activity-quiz'));
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    expect(last.hitTestable(),findsOneWidget);
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(find.text('Start quiz'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('900px desktop catalogue fits without scrolling after Presenter chrome', (tester) async {
    tester.view.physicalSize=const Size(1440,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s=ActivitySession([]);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Column(children:[
      const SizedBox(height:80),
      Expanded(child:ActivitiesCentre(session:s)),
    ]))));
    await tester.pumpAndSettle();
    for(final kind in ['wheel','race','draw','teams','pairs','order','scores','mystery','chance','quiz']){
      final tile=find.byKey(ValueKey('activity-$kind'));
      expect(tile.hitTestable(),findsOneWidget);
      expect(tester.getBottomRight(tile).dy,lessThanOrEqualTo(900));
    }
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

  testWidgets('workspaceWallpaper uses frosted translucency and Quiz Arena renders shape icons on answer tiles', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = ActivitySession([]);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: ActivitiesCentre(session: s, workspaceWallpaper: true)),
    ));
    await tester.pumpAndSettle();
    final bg = tester.widget<ColoredBox>(find.byKey(const ValueKey('activities-background')));
    expect(bg.color.a, lessThan(0.5));
    expect(find.byType(BackdropFilter), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('activity-quiz')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try sample quiz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start quiz'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.change_history_rounded), findsOneWidget);
    expect(find.byIcon(Icons.diamond_outlined), findsOneWidget);
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
    expect(find.byIcon(Icons.crop_square_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    s.dispose();
  });

}
