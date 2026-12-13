import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:gradeflow/os/activities/activity_session.dart';
import 'package:gradeflow/os/activities/presentation_audio.dart';
import 'package:gradeflow/os/activities/quiz_session.dart';
import 'package:gradeflow/os/activities/team_badge.dart';

/// Option B Broadcast Quiz Arena: studio setup lobby, circular countdown ring,
/// frosted question banner, and colour + shape + letter answer tiles.
class QuizArena extends StatefulWidget {
  const QuizArena({
    super.key,
    required this.session,
    required this.audio,
    required this.stage,
  });

  final ActivitySession session;
  final PresentationAudio audio;
  final bool stage;

  @override
  State<QuizArena> createState() => _QuizArenaState();
}

class _QuizArenaState extends State<QuizArena> {
  QuizSession get q => widget.session.quiz;
  ActivitySession get s => widget.session;

  Timer? _ticker;
  int _duration = 20;
  int _lastRemaining = -1;

  static const _tileColors = [
    Color(0xff2358b8),
    Color(0xff137d72),
    Color(0xffb2661e),
    Color(0xff7240ac),
  ];

  static const _tileShapes = [
    Icons.change_history_rounded, // △ A
    Icons.diamond_outlined, // ◇ B
    Icons.circle_outlined, // ○ C
    Icons.crop_square_rounded, // □ D
  ];

  @override
  void initState() {
    super.initState();
    _duration = q.seconds;
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      if (q.phase == QuizPhase.question && q.remaining > 0) {
        setState(() {});
      } else if (q.phase == QuizPhase.question &&
          q.remaining == 0 &&
          _lastRemaining != 0) {
        _lastRemaining = 0;
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _edit([int? index]) async {
    final old = index == null ? null : q.questions[index];
    final result = await showDialog<QuizQuestion>(
      context: context,
      builder: (_) => _QuestionEditor(question: old),
    );
    if (!mounted || result == null || q.phase != QuizPhase.setup) return;
    final items = q.questions.toList();
    if (index == null) {
      if (items.length < 30) items.add(result);
    } else {
      items[index] = result;
    }
    q.replaceQuestions(items);
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End this quiz?'),
        content: const Text(
          'Quiz progress will reset. Questions and points already awarded to teams will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('End quiz'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) q.reset();
  }

  void _sound() {
    widget.audio.begin(enabled: s.soundEnabled, volume: s.soundVolume);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([q, s]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 2,
            children: [
              Text(
                'Quiz Arena',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                      fontSize: 21,
                    ),
              ),
              Text(
                'Teacher-led questions · lesson-local points · no grade changes',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (q.phase == QuizPhase.setup)
            _setup(context)
          else if (q.phase == QuizPhase.finished)
            _finished(context)
          else
            _round(context),
        ],
      ),
    );
  }

  Widget _setup(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final compact = MediaQuery.sizeOf(context).width < 520;
    return Container(
      padding: EdgeInsets.all(compact ? 14 : 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xee152942), Color(0xee0f1d31)]
              : [
                  scheme.surface.withValues(alpha: 0.96),
                  scheme.surface.withValues(alpha: 0.88),
                ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dark
              ? const Color(0x445ec7e6)
              : scheme.outline.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.stage)
            const Text('Return to teacher controls to prepare questions.')
          else ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: q.questions.length >= 30 ? null : () => _edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add question'),
                ),
                OutlinedButton.icon(
                  onPressed: q.questions.isNotEmpty
                      ? null
                      : () {
                          q.replaceQuestions([
                            QuizQuestion(
                              prompt: 'Which state of matter is ice?',
                              answers: const [
                                'Solid',
                                'Liquid',
                                'Gas',
                                'Plasma',
                              ],
                              correct: 0,
                            ),
                            QuizQuestion(
                              prompt: 'Plants need light for photosynthesis.',
                              answers: const ['True', 'False'],
                              correct: 0,
                            ),
                            QuizQuestion(
                              prompt: 'Which word is an adjective?',
                              answers: const [
                                'Quickly',
                                'Beautiful',
                                'Run',
                                'Yesterday',
                              ],
                              correct: 1,
                            ),
                          ]);
                        },
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Try sample quiz'),
                ),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: scheme.outline.withValues(alpha: 0.35),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _duration,
                      onChanged: (v) => setState(() => _duration = v ?? 20),
                      items: [10, 15, 20, 30, 45, 60, 90, 120]
                          .map(
                            (v) => DropdownMenuItem(
                              value: v,
                              child: Text('${v}s per question'),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (q.questions.isEmpty)
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(compact ? 14 : 20),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outline.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.quiz_outlined, size: 32, color: scheme.primary),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Text(
                        'Create your own multiple-choice or true/false questions to begin, or load the 3-question sample deck.',
                      ),
                    ),
                  ],
                ),
              ),
            for (var i = 0; i < q.questions.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xcc1a314d)
                      : scheme.surface.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: scheme.outline.withValues(alpha: 0.32),
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: scheme.primary.withValues(alpha: 0.18),
                      foregroundColor: scheme.primary,
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            q.questions[i].prompt,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${q.questions[i].answers.length} options',
                                style: TextStyle(
                                  color: scheme.onSurface.withValues(alpha: 0.7),
                                  fontSize: 12,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x2234d399),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: const Color(0x6634d399),
                                  ),
                                ),
                                child: Text(
                                  'Answer: ${q.questions[i].answers[q.questions[i].correct]}',
                                  style: const TextStyle(
                                    color: Color(0xff5eead4),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Edit question ${i + 1}',
                      onPressed: () => _edit(i),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                    IconButton(
                      tooltip: 'Remove question ${i + 1}',
                      onPressed: () {
                        final items = q.questions.toList()..removeAt(i);
                        q.replaceQuestions(items);
                      },
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: q.questions.isEmpty
                  ? null
                  : () {
                      _lastRemaining = -1;
                      _sound();
                      q.start(
                        duration: _duration,
                        teamGeneration: s.teamGeneration,
                      );
                    },
              icon: const Icon(Icons.play_arrow),
              label: const Text('Start quiz'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _round(BuildContext context) {
    final question = q.current!;
    final revealed = q.phase == QuizPhase.revealed;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final fraction = revealed
        ? 1.0
        : (q.seconds <= 0 ? 0.0 : (q.remaining / q.seconds).clamp(0.0, 1.0));
    final ringColor = q.remaining <= 5
        ? const Color(0xffef6868)
        : q.remaining <= (q.seconds * 0.4).ceil()
            ? const Color(0xfff4b45f)
            : const Color(0xff5ec7e6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Question ${q.index + 1} of ${q.questions.length}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (q.index + 1) / math.max(1, q.questions.length),
                      minHeight: 5,
                      backgroundColor: scheme.outline.withValues(alpha: 0.25),
                    ),
                  ),
                ],
              ),
            ),
            if (!revealed) ...[
              const SizedBox(width: 16),
              SizedBox(
                width: widget.stage ? 68 : 56,
                height: widget.stage ? 68 : 56,
                child: CustomPaint(
                  painter: _CountdownRingPainter(
                    fraction: fraction,
                    color: ringColor,
                    trackColor: scheme.outline.withValues(alpha: 0.28),
                  ),
                  child: Center(
                    child: Text(
                      q.remaining == 0 ? 'Time up' : '${q.remaining}s',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: q.remaining == 0
                            ? 11
                            : (widget.stage ? 20 : 16),
                        fontWeight: FontWeight.w900,
                        color: q.remaining <= 5 ? ringColor : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: EdgeInsets.all(widget.stage ? 24 : 18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [Color(0xdd182d47), Color(0xdd111f34)]
                  : [
                      scheme.surface.withValues(alpha: 0.94),
                      scheme.surface.withValues(alpha: 0.84),
                    ],
            ),
            border: Border.all(
              color: dark
                  ? const Color(0x555ec7e6)
                  : scheme.primary.withValues(alpha: 0.35),
              width: 1.4,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [
              BoxShadow(
                color: Color(0x28061224),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              Text(
                'QUESTION ${q.index + 1}',
                style: TextStyle(
                  color: scheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                question.prompt,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: scheme.onSurface,
                  fontSize: widget.stage ? 36 : 26,
                  fontWeight: FontWeight.w800,
                  height: 1.18,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final cols = box.maxWidth < 520 ? 1 : 2;
            final width = (box.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var i = 0; i < question.answers.length; i++)
                  SizedBox(
                    width: width,
                    child: Semantics(
                      button: true,
                      enabled: q.canAnswer,
                      selected: q.selected == i,
                      label:
                          'Answer ${String.fromCharCode(65 + i)}: ${question.answers[i]}',
                      excludeSemantics: true,
                      onTap: q.canAnswer ? () => q.choose(i) : null,
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          key: ValueKey('quiz-answer-$i'),
                          borderRadius: BorderRadius.circular(18),
                          onTap: q.canAnswer ? () => q.choose(i) : null,
                          child: AnimatedOpacity(
                            duration: motion,
                            opacity:
                                revealed && i != question.correct ? 0.54 : 1.0,
                            child: AnimatedContainer(
                              duration: motion,
                              constraints: const BoxConstraints(minHeight: 86),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    revealed && i == question.correct
                                        ? const Color(0xff209869)
                                        : _tileColors[i],
                                    revealed && i == question.correct
                                        ? const Color(0xff125c40)
                                        : Color.lerp(
                                            _tileColors[i],
                                            const Color(0xff0b1628),
                                            revealed ? 0.55 : 0.24,
                                          )!,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: revealed && i == question.correct
                                      ? const Color(0xff7ff2b4)
                                      : q.selected == i
                                          ? const Color(0xffffdf84)
                                          : const Color(0x4dffffff),
                                  width: revealed && i == question.correct
                                      ? 3
                                      : q.selected == i
                                          ? 3
                                          : 1.5,
                                ),
                                boxShadow: revealed && i == question.correct
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x5534d399),
                                          blurRadius: 18,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _tileShapes[i % _tileShapes.length],
                                    color: Colors.white.withValues(alpha: 0.92),
                                    size: widget.stage ? 28 : 24,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    String.fromCharCode(65 + i),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      question.answers[i],
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: widget.stage ? 27 : 21,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  if (revealed && i == question.correct)
                                    const Icon(
                                      Icons.check_circle,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        if (revealed) ...[
          AnimatedContainer(
            duration: motion,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xff187a4f), Color(0xff11593a)],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xff8de7af), width: 1.4),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Correct answer: ${question.answers[question.correct]}',
                    key: const ValueKey('quiz-correct-answer'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (s.teams.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Teacher controls · award a point to each team that answered correctly.',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < s.teams.length; i++)
                  OutlinedButton(
                    onPressed: q.canAward(i, s.teamGeneration)
                        ? () => q.award(
                              i,
                              s.teamGeneration,
                              () => s.score(i, 1),
                            )
                        : null,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ExcludeSemantics(
                          child: TeamBadge(
                            identity: s.teamIdentity(i),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          q.hasAwarded(i)
                              ? '${s.teamName(i)} · awarded'
                              : '${s.teamName(i)} +1',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (!revealed)
              FilledButton.icon(
                onPressed: () {
                  _sound();
                  if (q.reveal()) widget.audio.finish();
                },
                icon: const Icon(Icons.visibility),
                label: const Text('Reveal answer'),
              )
            else
              FilledButton.icon(
                onPressed: () {
                  _lastRemaining = -1;
                  _sound();
                  q.next();
                },
                icon: const Icon(Icons.arrow_forward),
                label: Text(
                  q.index + 1 == q.questions.length
                      ? 'Finish quiz'
                      : 'Next question',
                ),
              ),
            if (!widget.stage)
              TextButton(
                onPressed: _reset,
                child: const Text('End quiz'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _finished(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x88ffd86b), width: 1.4),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.emoji_events_rounded,
            size: 64,
            color: Color(0xffd9a534),
          ),
          const SizedBox(height: 8),
          Text(
            'Quiz complete!',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            '${q.correctCount} / ${q.questions.length} recorded answers correct',
          ),
          const SizedBox(height: 8),
          const Text('Team points are available in the shared scoreboard.'),
          if (!widget.stage) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: q.reset,
              child: const Text('Prepare another round'),
            ),
          ],
        ],
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  const _CountdownRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 4;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5,
    );
    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8.5
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

class _QuestionEditor extends StatefulWidget {
  const _QuestionEditor({this.question});

  final QuizQuestion? question;

  @override
  State<_QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<_QuestionEditor> {
  final _form = GlobalKey<FormState>();
  late String prompt = widget.question?.prompt ?? '';
  late List<String> answers =
      List.of(widget.question?.answers ?? ['', '', '', '']);
  late int correct = widget.question?.correct ?? 0;
  int revision = 0;
  String? error;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.question == null ? 'Add question' : 'Edit question'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButton<int>(
                  value: answers.length,
                  items: const [
                    DropdownMenuItem(value: 4, child: Text('Multiple choice')),
                    DropdownMenuItem(value: 2, child: Text('True / false')),
                  ],
                  onChanged: (n) {
                    if (n != null && n != answers.length) {
                      setState(() {
                        answers = n == 2 ? ['True', 'False'] : ['', '', '', ''];
                        correct = 0;
                        revision++;
                        error = null;
                      });
                    }
                  },
                ),
                TextFormField(
                  initialValue: prompt,
                  maxLength: 180,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Question'),
                  onChanged: (v) => prompt = v,
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Enter a question' : null,
                ),
                for (var i = 0; i < answers.length; i++)
                  TextFormField(
                    key: ValueKey('quiz-option-$revision-$i'),
                    initialValue: answers[i],
                    maxLength: 80,
                    decoration: InputDecoration(
                      labelText: 'Answer ${String.fromCharCode(65 + i)}',
                    ),
                    onChanged: (v) => answers[i] = v,
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Enter an answer'
                        : null,
                  ),
                DropdownButtonFormField<int>(
                  key: ValueKey('quiz-correct-$revision'),
                  initialValue: correct,
                  decoration:
                      const InputDecoration(labelText: 'Correct answer'),
                  items: List.generate(
                    answers.length,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(String.fromCharCode(65 + i)),
                    ),
                  ),
                  onChanged: (v) => correct = v ?? 0,
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            try {
              Navigator.pop(
                context,
                QuizQuestion(prompt: prompt, answers: answers, correct: correct),
              );
            } on FormatException catch (e) {
              setState(() => error = e.message.toString());
            }
          },
          child: const Text('Save question'),
        ),
      ],
    );
  }
}
