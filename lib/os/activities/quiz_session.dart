import 'dart:math' as math;
import 'package:flutter/foundation.dart';

enum QuizPhase { setup, question, revealed, finished }

/// Teacher-authored classroom questions, not assessment or grading records.
class QuizQuestion {
  QuizQuestion({required String prompt,required Iterable<String> answers,required this.correct})
    : prompt=prompt.trim(),answers=List.unmodifiable(answers.map((a)=>a.trim())) {
    if(this.prompt.isEmpty||this.prompt.length>180||
        (this.answers.length!=2&&this.answers.length!=4)||
        this.answers.any((a)=>a.isEmpty||a.length>80)||
        this.answers.toSet().length!=this.answers.length||
        correct<0||correct>=this.answers.length) {
      throw const FormatException('Enter a question and 2 or 4 distinct answers, with one correct answer.');
    }
  }
  final String prompt;
  final List<String> answers;
  final int correct;
}

/// Lesson-local quiz state. Deadline rather than frame count keeps time when
/// the teacher moves between workspace and projector, or switches tools.
class QuizSession extends ChangeNotifier {
  QuizSession({DateTime Function()? now}):_now=now??DateTime.now;
  final DateTime Function() _now;
  List<QuizQuestion> _questions=[];
  List<QuizQuestion> get questions=>List.unmodifiable(_questions);
  QuizPhase phase=QuizPhase.setup;
  int index=0;
  int seconds=20;
  int? selected;
  DateTime? _deadline;
  int correctCount=0;
  int _teamGeneration=-1;
  final Set<int> _awarded={};
  QuizQuestion? get current=>index>=0&&index<_questions.length?_questions[index]:null;
  int get remaining=>_deadline==null?seconds:math.max(0,(_deadline!.difference(_now()).inMilliseconds/1000).ceil());
  bool get canAnswer=>phase==QuizPhase.question&&remaining>0;
  bool hasAwarded(int team)=>_awarded.contains(team);
  bool canAward(int team,int generation)=>phase==QuizPhase.revealed&&
    generation==_teamGeneration&&!_awarded.contains(team)&&team>=0;

  void replaceQuestions(Iterable<QuizQuestion> value) {
    if(phase!=QuizPhase.setup)return;
    final next=value.toList();
    if(next.length>30)throw const FormatException('Use at most 30 questions.');
    _questions=next;
    notifyListeners();
  }
  void start({required int duration,required int teamGeneration}) {
    if(phase!=QuizPhase.setup||_questions.isEmpty)return;
    seconds=duration.clamp(5,120).toInt();
    index=0;correctCount=0;_teamGeneration=teamGeneration;
    _begin();
  }
  void _begin(){
    selected=null;_awarded.clear();
    _deadline=_now().add(Duration(seconds:seconds));
    phase=QuizPhase.question;notifyListeners();
  }
  bool choose(int answer){
    if(!canAnswer||answer<0||answer>=current!.answers.length)return false;
    selected=answer;notifyListeners();return true;
  }
  bool reveal(){
    if(phase!=QuizPhase.question)return false;
    if(selected==current!.correct)correctCount++;
    phase=QuizPhase.revealed;_deadline=null;notifyListeners();return true;
  }
  bool award(int team,int generation,void Function() apply){
    if(!canAward(team,generation))return false;
    _awarded.add(team);
    apply();notifyListeners();return true;
  }
  void next(){
    if(phase!=QuizPhase.revealed)return;
    if(index+1>=_questions.length){
      phase=QuizPhase.finished;notifyListeners();return;
    }
    index++;_begin();
  }
  void reset(){
    phase=QuizPhase.setup;index=0;selected=null;_deadline=null;
    correctCount=0;_awarded.clear();notifyListeners();
  }
}
