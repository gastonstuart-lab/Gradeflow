import 'dart:async';
import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/quiz_session.dart';
import 'package:gradeflow/os/activities/presentation_audio.dart';

/// The same quiz state is rendered in teacher controls and projector view.
/// Students answer aloud; the teacher records their answer or awards a team point.
class QuizArena extends StatefulWidget {
  const QuizArena({super.key,required this.session,required this.audio,required this.stage});
  final ActivitySession session;
  final PresentationAudio audio;
  final bool stage;
  @override State<QuizArena> createState()=>_QuizArenaState();
}
class _QuizArenaState extends State<QuizArena> {
  QuizSession get q=>widget.session.quiz;
  ActivitySession get s=>widget.session;
  Timer? _ticker;
  int _duration=20;
  int _lastRemaining=-1;
  @override void initState(){
    super.initState();
    _duration=q.seconds;
    _ticker=Timer.periodic(const Duration(milliseconds:250),(_){
      if(mounted&&q.phase==QuizPhase.question&&q.remaining>0)setState((){});
      else if(mounted&&q.phase==QuizPhase.question&&q.remaining==0&&_lastRemaining!=0){
        _lastRemaining=0;setState((){});
      }
    });
  }
  @override void dispose(){_ticker?.cancel();super.dispose();}
  Future<void> _edit([int? index]) async {
    final old=index==null?null:q.questions[index];
    final result=await showDialog<QuizQuestion>(context:context,
      builder:(_)=>_QuestionEditor(question:old));
    if(!mounted||result==null||q.phase!=QuizPhase.setup)return;
    final items=q.questions.toList();
    if(index==null){if(items.length<30)items.add(result);}else{items[index]=result;}
    q.replaceQuestions(items);
  }
  Future<void> _reset() async {
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('End this quiz?'),
      content:const Text('Quiz progress will reset. Questions and points already awarded to teams will remain.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('End quiz'))]));
    if(mounted&&ok==true)q.reset();
  }
  void _sound(){
    widget.audio.begin(enabled:s.soundEnabled,volume:s.soundVolume);
  }
  @override Widget build(BuildContext context)=>ListenableBuilder(
    listenable:Listenable.merge([q,s]),builder:(context,_)=>Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Quiz Arena',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w900)),
        const SizedBox(height:6),
        Text('Teacher-led questions · lesson-local points · no grade changes',style:Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height:16),
        if(q.phase==QuizPhase.setup)_setup(context)
        else if(q.phase==QuizPhase.finished)_finished(context)
        else _round(context),
      ]));
  Widget _setup(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    if(widget.stage)const Text('Return to teacher controls to prepare questions.')
    else ...[
      Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        FilledButton.icon(onPressed:q.questions.length>=30?null:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Add question')),
        OutlinedButton.icon(onPressed:q.questions.isNotEmpty?null:(){
          q.replaceQuestions([
            QuizQuestion(prompt:'Which state of matter is ice?',answers:['Solid','Liquid','Gas','Plasma'],correct:0),
            QuizQuestion(prompt:'Plants need light for photosynthesis.',answers:['True','False'],correct:0),
            QuizQuestion(prompt:'Which word is an adjective?',answers:['Quickly','Beautiful','Run','Yesterday'],correct:1),
          ]);
        },icon:const Icon(Icons.auto_awesome),label:const Text('Try sample quiz')),
        DropdownButton<int>(value:_duration,onChanged:(v)=>setState(()=>_duration=v??20),
          items:[10,15,20,30,45,60,90,120].map((v)=>DropdownMenuItem(value:v,child:Text('${v}s per question'))).toList()),
      ]),
      const SizedBox(height:12),
      if(q.questions.isEmpty)const Text('Create your own multiple-choice or true/false questions to begin.'),
      for(var i=0;i<q.questions.length;i++) Card(child:ListTile(
        leading:CircleAvatar(child:Text('${i+1}')),
        title:Text(q.questions[i].prompt),
        subtitle:Text('${q.questions[i].answers.length} options'),
        trailing:Wrap(children:[
          IconButton(tooltip:'Edit question ${i+1}',onPressed:()=>_edit(i),icon:const Icon(Icons.edit_outlined)),
          IconButton(tooltip:'Remove question ${i+1}',onPressed:(){
            final items=q.questions.toList()..removeAt(i);q.replaceQuestions(items);
          },icon:const Icon(Icons.delete_outline)),
        ]))),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:q.questions.isEmpty?null:(){
        _lastRemaining=-1;_sound();q.start(duration:_duration,teamGeneration:s.teamGeneration);
      },icon:const Icon(Icons.play_arrow),label:const Text('Start quiz')),
    ],
  ]);
  Widget _round(BuildContext context){
    final question=q.current!;
    final revealed=q.phase==QuizPhase.revealed;
    final scheme=Theme.of(context).colorScheme;
    final motion=MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds:180);
    final colors=[const Color(0xff2755aa),const Color(0xff16776c),const Color(0xff975326),const Color(0xff7344a1)];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text('Question ${q.index+1} of ${q.questions.length}',style:Theme.of(context).textTheme.titleMedium)),
        if(!revealed)Text(q.remaining==0?'Time up':'${q.remaining}s',style:TextStyle(fontSize:28,fontWeight:FontWeight.bold,
          color:q.remaining<=5?scheme.error:scheme.primary)),
      ]),
      LinearProgressIndicator(value:revealed?1:q.remaining/q.seconds),
      const SizedBox(height:14),
      Container(
        padding:EdgeInsets.all(widget.stage?22:18),
        decoration:BoxDecoration(
          color:scheme.surface,
          border:Border.all(color:scheme.primary.withValues(alpha:.42)),
          borderRadius:BorderRadius.circular(22),
        ),
        child:Column(children:[
          Text('QUESTION ${q.index+1}',style:TextStyle(color:scheme.primary,fontSize:12,
            fontWeight:FontWeight.w800,letterSpacing:1.4)),
          const SizedBox(height:8),
          Text(question.prompt,textAlign:TextAlign.center,
            style:TextStyle(color:scheme.onSurface,fontSize:widget.stage?36:28,fontWeight:FontWeight.w800)),
        ]),
      ),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,box){
        final cols=box.maxWidth<520?1:2;
        final width=(box.maxWidth-(cols-1)*12)/cols;
        return Wrap(spacing:12,runSpacing:12,children:[
          for(var i=0;i<question.answers.length;i++)SizedBox(width:width,
            child:Semantics(button:true,enabled:q.canAnswer,selected:q.selected==i,
              label:'Answer ${String.fromCharCode(65+i)}: ${question.answers[i]}',
              excludeSemantics:true,onTap:q.canAnswer?()=>q.choose(i):null,
              child:Material(color:Colors.transparent,
                borderRadius:BorderRadius.circular(18),child:InkWell(
                  key:ValueKey('quiz-answer-$i'),borderRadius:BorderRadius.circular(18),
                  onTap:q.canAnswer?()=>q.choose(i):null,
                  child:AnimatedContainer(duration:motion,
                    constraints:const BoxConstraints(minHeight:86),padding:const EdgeInsets.all(16),
                    decoration:BoxDecoration(
                      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[
                        revealed&&i==question.correct?const Color(0xff20825a):colors[i],
                        revealed&&i==question.correct?const Color(0xff13533a):
                          Color.lerp(colors[i],const Color(0xff101d32),revealed?.55:.24)!,
                      ]),
                      borderRadius:BorderRadius.circular(18),
                      border:Border.all(color:revealed&&i==question.correct?const Color(0xff8de7af):
                        q.selected==i?const Color(0xffffdf84):const Color(0x45ffffff),width:3)),
                    child:Row(children:[
                      Text(String.fromCharCode(65+i),style:const TextStyle(color:Colors.white70,fontSize:24,fontWeight:FontWeight.bold)),
                      const SizedBox(width:12),
                      Expanded(child:Text(question.answers[i],style:TextStyle(color:Colors.white,fontSize:widget.stage?27:21,fontWeight:FontWeight.bold))),
                      if(revealed&&i==question.correct)const Icon(Icons.check_circle,color:Colors.white,size:28),
                    ])))))),
        ]);
      }),
      const SizedBox(height:16),
      if(revealed) ...[
        AnimatedContainer(duration:motion,padding:const EdgeInsets.all(14),
          decoration:BoxDecoration(color:const Color(0xff176b45),borderRadius:BorderRadius.circular(16),
            border:Border.all(color:const Color(0xff8de7af))),
          child:Row(children:[
            const Icon(Icons.check_circle_rounded,color:Colors.white,size:28),
            const SizedBox(width:12),
            Expanded(child:Text('Correct answer: ${question.answers[question.correct]}',
              key:const ValueKey('quiz-correct-answer'),
              style:const TextStyle(color:Colors.white,fontSize:24,fontWeight:FontWeight.bold))),
          ])),
        if(s.teams.isNotEmpty)...[
          const SizedBox(height:12),
          const Text('Teacher controls · award a point to each team that answered correctly.'),
          Wrap(spacing:8,runSpacing:8,children:[
            for(var i=0;i<s.teams.length;i++)OutlinedButton(
              onPressed:q.canAward(i,s.teamGeneration)?()=>q.award(i,s.teamGeneration,()=>s.score(i,1)):null,
              child:Text(q.hasAwarded(i)?'${s.teamName(i)} · awarded':'${s.teamName(i)} +1')),
          ]),
        ],
      ],
      const SizedBox(height:14),
      Wrap(spacing:10,runSpacing:8,children:[
        if(!revealed)FilledButton.icon(onPressed:(){_sound();if(q.reveal())widget.audio.finish();},
          icon:const Icon(Icons.visibility),label:const Text('Reveal answer'))
        else FilledButton.icon(onPressed:(){_lastRemaining=-1;_sound();q.next();},icon:const Icon(Icons.arrow_forward),
          label:Text(q.index+1==q.questions.length?'Finish quiz':'Next question')),
        if(!widget.stage)TextButton(onPressed:_reset,child:const Text('End quiz')),
      ]),
    ]);
  }
  Widget _finished(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(24),child:Column(children:[
    const Icon(Icons.emoji_events_rounded,size:64,color:Color(0xffd9a534)),
    Text('Quiz complete!',style:Theme.of(context).textTheme.headlineMedium),
    const SizedBox(height:12),
    Text('${q.correctCount} / ${q.questions.length} recorded answers correct'),
    const SizedBox(height:8),
    const Text('Team points are available in the shared scoreboard.'),
    if(!widget.stage)FilledButton(onPressed:q.reset,child:const Text('Prepare another round')),
  ])));
}

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor({this.question});
  final QuizQuestion? question;
  @override State<_QuestionEditor> createState()=>_QuestionEditorState();
}
class _QuestionEditorState extends State<_QuestionEditor> {
  final _form=GlobalKey<FormState>();
  late String prompt=widget.question?.prompt??'';
  late List<String> answers=List.of(widget.question?.answers??['','','','']);
  late int correct=widget.question?.correct??0;
  int revision=0;
  String? error;
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(widget.question==null?'Add question':'Edit question'),
    content:SizedBox(width:560,child:SingleChildScrollView(child:Form(key:_form,child:Column(
      mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        DropdownButton<int>(value:answers.length,items:const [
          DropdownMenuItem(value:4,child:Text('Multiple choice')),
          DropdownMenuItem(value:2,child:Text('True / false')),
        ],onChanged:(n){if(n!=null&&n!=answers.length)setState((){
          answers=n==2?['True','False']:['','','',''];correct=0;revision++;error=null;
        });}),
        TextFormField(initialValue:prompt,maxLength:180,maxLines:3,decoration:const InputDecoration(labelText:'Question'),
          onChanged:(v)=>prompt=v,validator:(v)=>v==null||v.trim().isEmpty?'Enter a question':null),
        for(var i=0;i<answers.length;i++)TextFormField(
          key:ValueKey('quiz-option-$revision-$i'),initialValue:answers[i],maxLength:80,
          decoration:InputDecoration(labelText:'Answer ${String.fromCharCode(65+i)}'),
          onChanged:(v)=>answers[i]=v,validator:(v)=>v==null||v.trim().isEmpty?'Enter an answer':null),
        DropdownButtonFormField<int>(key:ValueKey('quiz-correct-$revision'),initialValue:correct,
          decoration:const InputDecoration(labelText:'Correct answer'),
          items:List.generate(answers.length,(i)=>DropdownMenuItem(value:i,child:Text(String.fromCharCode(65+i)))),
          onChanged:(v)=>correct=v??0),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ])))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:(){
        if(!_form.currentState!.validate())return;
        try{Navigator.pop(context,QuizQuestion(prompt:prompt,answers:answers,correct:correct));}
        on FormatException catch(e){setState(()=>error=e.message.toString());}
      },child:const Text('Save question'))],
  );
}
