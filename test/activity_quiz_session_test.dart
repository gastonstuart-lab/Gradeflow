import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/os/activities/quiz_session.dart';

void main(){
  test('quiz uses real deadline, reveal is idempotent, team award once per question',(){
    var now=DateTime(2026);
    final q=QuizSession(now:()=>now);
    q.replaceQuestions([
      QuizQuestion(prompt:'Water freezes into?',answers:['Ice','Steam','Sand','Air'],correct:0),
      QuizQuestion(prompt:'Ice is a solid.',answers:['True','False'],correct:0),
    ]);
    q.start(duration:10,teamGeneration:4);
    expect(q.remaining,10);
    expect(q.choose(0),isTrue);
    now=now.add(const Duration(seconds:11));
    expect(q.remaining,0);
    expect(q.choose(1),isFalse);
    expect(q.reveal(),isTrue);
    expect(q.reveal(),isFalse);
    expect(q.correctCount,1);
    var points=0;
    expect(q.award(0,4,()=>points++),isTrue);
    expect(q.award(0,4,()=>points++),isFalse);
    expect(q.award(1,5,()=>points++),isFalse);
    expect(points,1);
    q.next();
    expect(q.index,1);
    expect(q.remaining,10);
    expect(q.choose(1),isTrue);
    q.reveal();q.next();
    expect(q.phase,QuizPhase.finished);
    expect(q.correctCount,1);
    q.reset();
    expect(q.questions.length,2);
    expect(q.phase,QuizPhase.setup);
    q.dispose();
  });
  test('question validation rejects duplicate options and invalid correct index',(){
    expect(()=>QuizQuestion(prompt:'A?',answers:['Same','Same'],correct:0),throwsFormatException);
    expect(()=>QuizQuestion(prompt:'A?',answers:['Yes','No'],correct:2),throwsFormatException);
  });
}
