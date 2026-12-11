import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/api_client.dart';
import '../../core/services/session_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/age_utils.dart';
import '../../core/widgets/animated_medical_logo.dart';
import '../../models/assessment_model.dart';
import '../../models/child_profile.dart';
import '../../providers/app_state_provider.dart';
import 'assessment_result_screen.dart';

/// Module 1 Developmental Assessment: strictly ONE question per screen with
/// a continuously animated compact medical logo, progress bar, backend-provided
/// options, server draft save & resume, follow-up clarifications, and EN/UR support.
class AssessmentScreen extends StatefulWidget {
  const AssessmentScreen({
    super.key,
    required this.child,
    this.state,
    this.session,
    this.overrideQuestions,
  });

  final ChildProfile child;
  final AppStateProvider? state;
  final SessionService? session;
  final List<AssessmentQuestion>? overrideQuestions;

  @override
  State<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends State<AssessmentScreen> {
  static const List<AssessmentOption> _fallbackOptions = [
    AssessmentOption(value: 'usually', label: 'Usually', sortOrder: 1),
    AssessmentOption(value: 'sometimes', label: 'Sometimes', sortOrder: 2),
    AssessmentOption(value: 'rarely', label: 'Rarely', sortOrder: 3),
    AssessmentOption(value: 'not_sure', label: 'Not Sure', sortOrder: 4),
  ];

  late final AppStateProvider _provider;

  List<AssessmentQuestion> _questions = [];
  List<AssessmentOption> _options = _fallbackOptions;
  Map<String, dynamic> _ageData = const {};
  bool _assessmentAvailable = true;
  String? _unavailableReason;
  Map<String, dynamic>? _unavailableGuidance;
  List<String> _warnings = const [];

  final Map<String, String> _answers = {};
  final Map<String, String> _confirmedAnswers = {};
  final Map<String, Map<String, dynamic>> _clarificationsByQuestion = {};

  String? _draftId;
  int _index = 0;
  bool _loading = true;
  bool _submitting = false;
  bool _savingDraft = false;
  String? _error;

  // Draft writes are serialized: only one request can be in flight, and any
  // answers that arrive meanwhile are saved by the loop in a second pass.
  bool _draftSyncRunning = false;
  bool _draftSyncDirty = false;
  bool _draftSyncFeedback = false;
  Future<void>? _draftSyncTask;

  // Prevents a double tap from firing the same submission twice.
  bool _submitInFlight = false;
  bool _nextInFlight = false;

  // Follow-up review state
  FollowUpReviewResponse? _followUpReview;
  String? _followUpSignature;
  bool _inFollowUpStep = false;

  @override
  void initState() {
    super.initState();
    _provider = widget.state ?? AppStateProvider.instance;
    _loadQuestionnaire(checkDraft: true);
  }

  Future<void> _loadQuestionnaire({
    bool checkDraft = false,
    String? preserveQuestionId,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (widget.overrideQuestions != null &&
          widget.overrideQuestions!.isNotEmpty) {
        final loaded = widget.overrideQuestions!;
        final savedDraft = _provider.assessmentDraftAnswers(widget.child.id);
        final savedIndex = _provider.assessmentDraftIndex(widget.child.id);
        if (!mounted) return;
        setState(() {
          _questions = loaded;
          _options = _fallbackOptions;
          _assessmentAvailable = true;
          _answers
            ..clear()
            ..addAll(savedDraft);
          _index = savedIndex.clamp(0, loaded.length - 1);
          _loading = false;
        });
        return;
      }

      final qResp = await _provider.fetchQuestionnaire(
        widget.child.id,
        language: NurtureLanguage.current,
      );

      if (!mounted) return;

      _ageData = qResp.age;
      _assessmentAvailable = qResp.assessmentAvailable;
      _unavailableReason = qResp.assessmentUnavailableReason;
      _unavailableGuidance = qResp.guidance;
      _warnings = qResp.warnings;
      _questions = qResp.questions;
      _options = qResp.answerOptions.isNotEmpty
          ? qResp.answerOptions
          : _fallbackOptions;

      if (checkDraft && _assessmentAvailable && _questions.isNotEmpty) {
        final resume = await _provider.fetchActiveDraft(widget.child.id);
        if (!mounted) return;
        if (resume != null) {
          if (resume.restartRequired || resume.needsReview) {
            final action = await _promptOutdatedDraft(resume);
            if (!mounted) return;
            if (action == 'discard') {
              await _provider.discardDraftOnServer(
                childId: widget.child.id,
                draftId: resume.draft.id,
              );
            } else {
              _restoreFromDraft(resume.draft);
              // The saved draft is tied to an outdated age group or
              // questionnaire, so the backend rejects further updates to it.
              // Keep the eligible answers but continue in a fresh draft.
              try {
                await _provider.discardDraftOnServer(
                  childId: widget.child.id,
                  draftId: resume.draft.id,
                );
              } on ApiException catch (err) {
                // Offline is fine: the eligible answers stay in memory; the
                // stale server draft can be discarded after reconnecting.
                if (!err.isNetworkError) rethrow;
              }
              if (!mounted) return;
              _draftId = null;
              final firstUnanswered = _questions.indexWhere(
                (q) => !_answers.containsKey(q.id),
              );
              _index = firstUnanswered >= 0 ? firstUnanswered : 0;
            }
          } else {
            _restoreFromDraft(resume.draft);
          }
        }
      }

      if (preserveQuestionId != null && _questions.isNotEmpty) {
        final idx = _questions.indexWhere((q) => q.id == preserveQuestionId);
        if (idx >= 0) _index = idx;
      } else if (_questions.isNotEmpty) {
        _index = _index.clamp(0, _questions.length - 1);
      } else {
        _index = 0;
      }

      setState(() => _loading = false);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load questionnaire: $err';
        _loading = false;
      });
    }
  }

  void _restoreFromDraft(AssessmentDraftModel draft) {
    _draftId = draft.id;
    final validIds = _questions.map((q) => q.id).toSet();
    _answers
      ..clear()
      ..addEntries(
        draft.originalAnswers.entries.where((e) => validIds.contains(e.key)),
      );
    _confirmedAnswers
      ..clear()
      ..addEntries(
        draft.confirmedAnswers.entries.where((e) => validIds.contains(e.key)),
      );
    _clarificationsByQuestion.clear();
    for (final c in draft.followUpResponses) {
      final qid = (c['question_id'] ?? '').toString();
      if (qid.isNotEmpty && validIds.contains(qid)) {
        _clarificationsByQuestion[qid] = Map<String, dynamic>.from(c);
      }
    }
    if (draft.currentQuestionId != null) {
      final idx = _questions.indexWhere((q) => q.id == draft.currentQuestionId);
      if (idx >= 0) _index = idx;
    }
  }

  Future<String?> _promptOutdatedDraft(DraftResumeResponse resume) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(
          NurtureLanguage.t(
            'Saved Draft Needs Attention',
            'محفوظ شدہ ڈرافٹ پر توجہ درکار ہے',
          ),
        ),
        content: Text(
          resume.message ??
              NurtureLanguage.t(
                'Your child’s age group or questionnaire has updated since this draft was saved. Would you like to discard the old draft and start fresh?',
                'اس ڈرافٹ کے بعد بچے کی عمر کا گروپ یا سوالنامہ اپ ڈیٹ ہو گیا ہے۔ کیا آپ پرانا ڈرافٹ حذف کر کے نیا شروع کرنا چاہیں گے؟',
              ),
        ),
        actions: [
          if (!resume.restartRequired)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'resume'),
              child: Text(
                NurtureLanguage.t('Keep Eligible Answers', 'جاری رکھیں'),
              ),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: Text(NurtureLanguage.t('Start Fresh', 'نیا شروع کریں')),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _buildClarificationsPayload() {
    return _clarificationsByQuestion.values.toList();
  }

  /// Saves the current answers without ever running two draft requests at
  /// once. Rapid answer taps only mark the session dirty; the active loop picks
  /// up the newest answers and writes them in the next pass, so an older
  /// payload can never overwrite a newer one.
  Future<void> _syncDraftProgress({bool showFeedback = false}) async {
    if (widget.overrideQuestions != null &&
        widget.overrideQuestions!.isNotEmpty) {
      await _provider.saveAssessmentDraft(
        childId: widget.child.id,
        answers: Map<String, String>.from(_answers),
        currentIndex: _index,
      );
      return;
    }
    if (_questions.isEmpty || _answers.isEmpty) return;

    _draftSyncDirty = true;
    _draftSyncFeedback = _draftSyncFeedback || showFeedback;
    if (_draftSyncRunning) return;

    _draftSyncRunning = true;
    if (_draftSyncFeedback && mounted) {
      setState(() => _savingDraft = true);
    }

    final task = () async {
      try {
        while (_draftSyncDirty) {
          _draftSyncDirty = false;
          final feedback = _draftSyncFeedback;
          _draftSyncFeedback = false;
          await _saveDraftOnce(showFeedback: feedback);
        }
      } finally {
        _draftSyncRunning = false;
        if (mounted) setState(() => _savingDraft = false);
      }
    }();
    _draftSyncTask = task;
    try {
      await task;
    } finally {
      if (identical(_draftSyncTask, task)) _draftSyncTask = null;
    }
  }

  Future<void> _saveDraftOnce({bool showFeedback = false}) async {
    if (_questions.isEmpty || _answers.isEmpty) return;

    final answersSnapshot = Map<String, String>.from(_answers);
    final confirmedSnapshot = _confirmedAnswers.isEmpty
        ? null
        : Map<String, String>.from(_confirmedAnswers);
    final clarificationsSnapshot = _buildClarificationsPayload();
    final currentQid = _questions[_index].id;

    Future<AssessmentDraftModel> save({String? draftId}) {
      return _provider.saveDraftToServer(
        childId: widget.child.id,
        draftId: draftId,
        answers: answersSnapshot,
        confirmedAnswers: confirmedSnapshot,
        clarifications: clarificationsSnapshot,
        currentQuestionId: currentQid,
      );
    }

    void showSaved() {
      if (!showFeedback || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Assessment draft saved.',
              'اسیسمنٹ ڈرافٹ محفوظ ہو گیا۔',
            ),
          ),
        ),
      );
    }

    try {
      final draft = await save(draftId: _draftId);
      _draftId = draft.id;
      showSaved();
    } on ApiException catch (err) {
      if (err.isConflict && _draftId == null) {
        // A draft already exists on the server (another request or another
        // screen created it). Adopt it and retry this payload once instead of
        // leaving the answer unsaved or creating another draft.
        try {
          final existing = await _provider.fetchActiveDraft(widget.child.id);
          if (existing != null) {
            _draftId = existing.draft.id;
            final retried = await save(draftId: _draftId);
            _draftId = retried.id;
            showSaved();
            return;
          }
        } catch (_) {}
      }
      if (showFeedback && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(err.message)));
      }
    } catch (_) {
      // The questionnaire stays usable; the next answer retries the save.
    }
  }

  /// Waits for in-flight draft writes, including answers queued while the
  /// current request was running, before submitting the assessment.
  Future<void> _flushDraftSync() async {
    for (var guard = 0; guard < 20; guard++) {
      final task = _draftSyncTask;
      if (task == null) return;
      await task;
      if (identical(_draftSyncTask, task)) return;
    }
  }

  Future<void> _discardDraft() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(NurtureLanguage.t('Discard Draft?', 'ڈرافٹ حذف کریں؟')),
        content: Text(
          NurtureLanguage.t(
            'This will discard your saved progress for this assessment.',
            'اس سے اس اسیسمنٹ کی محفوظ پیش رفت حذف ہو جائے گی۔',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(NurtureLanguage.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.highColor),
            child: Text(NurtureLanguage.t('Discard', 'حذف کریں')),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    if (_draftId != null) {
      try {
        await _provider.discardDraftOnServer(
          childId: widget.child.id,
          draftId: _draftId!,
        );
      } catch (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(err.toString())));
        return;
      }
    } else {
      await _provider.clearAssessmentDraft(widget.child.id);
    }
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _selectAnswer(String value) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final q = _questions[_index];
    setState(() {
      _answers[q.id] = value;
      if (value != 'not_sure') {
        _clarificationsByQuestion.remove(q.id);
        _confirmedAnswers.remove(q.id);
      }
    });
    await _syncDraftProgress();
  }

  void _previous() {
    if (_index <= 0) return;
    setState(() => _index--);
    _syncDraftProgress();
  }

  String _answersSignature() {
    final entries = _answers.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries.map((e) => '${e.key}=${e.value}').join('&');
  }

  /// Returns the follow-up review for the current answers. Identical answers
  /// reuse the cached response instead of hitting the endpoint again.
  Future<FollowUpReviewResponse> _requestFollowUpReview({
    bool force = false,
  }) async {
    final signature = _answersSignature();
    final cached = _followUpReview;
    if (!force && cached != null && _followUpSignature == signature) {
      return cached;
    }
    final review = await _provider.fetchFollowUpReview(
      childId: widget.child.id,
      answers: Map<String, String>.from(_answers),
      language: NurtureLanguage.current,
    );
    _followUpSignature = signature;
    return review;
  }

  Future<void> _nextOrReview() async {
    // Claim the tap synchronously so a double tap cannot navigate twice or
    // fire two follow-up/submission requests before the first one settles.
    if (_submitting || _nextInFlight) return;
    _nextInFlight = true;
    try {
      await _nextOrReviewStep();
    } finally {
      _nextInFlight = false;
    }
  }

  Future<void> _nextOrReviewStep() async {
    if (_submitting) return;
    final q = _questions[_index];
    if (_answers[q.id] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Please select an answer before continuing.',
              'جاری رکھنے سے پہلے براہ کرم ایک جواب منتخب کریں۔',
            ),
          ),
        ),
      );
      return;
    }
    if (_index < _questions.length - 1) {
      setState(() => _index++);
      await _syncDraftProgress();
      return;
    }

    // Validate all required questions are answered
    final unanswered = _questions
        .where((item) => _answers[item.id] == null)
        .toList();
    if (unanswered.isNotEmpty) {
      final firstMissing = _questions.indexOf(unanswered.first);
      setState(() => _index = firstMissing);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NurtureLanguage.t(
              'Please answer Question ${firstMissing + 1} before submitting.',
              'جمع کرانے سے پہلے براہ کرم سوال ${firstMissing + 1} کا جواب دیں۔',
            ),
          ),
        ),
      );
      return;
    }

    if (widget.overrideQuestions != null &&
        widget.overrideQuestions!.isNotEmpty) {
      await _submitFinal();
      return;
    }

    // Check backend follow-ups & proactive clarifications
    setState(() => _submitting = true);
    try {
      final review = await _requestFollowUpReview();
      if (!mounted) return;
      if (review.followUps.isNotEmpty ||
          review.proactiveClarifications.isNotEmpty ||
          review.requiresMoreInformation) {
        setState(() {
          _followUpReview = review;
          _inFollowUpStep = true;
          _submitting = false;
        });
        return;
      }
      await _submitFinal();
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    } catch (err) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.toString())));
    }
  }

  Future<void> _submitFinal() async {
    if (_submitInFlight) return;
    _submitInFlight = true;
    setState(() => _submitting = true);
    try {
      // Make sure the newest answers reached the draft before the final submit,
      // otherwise a late draft write could race the scored submission.
      await _flushDraftSync();
      if (!mounted) return;

      final Map<String, String>? confirmedPayload = _confirmedAnswers.isEmpty
          ? null
          : {..._answers, ..._confirmedAnswers};

      final result = await _provider.submitAssessment(
        child: widget.child,
        questions: _questions,
        answers: Map<String, String>.from(_answers),
        clarifications: _buildClarificationsPayload(),
        confirmedAnswers: confirmedPayload,
        draftId: _draftId,
        language: NurtureLanguage.current,
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => AssessmentResultScreen(
            child: widget.child,
            result: result,
            state: _provider,
          ),
        ),
      );
    } on ApiException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.toString())));
    } finally {
      _submitInFlight = false;
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _toggleLanguage() async {
    if (_submitting) return;
    final nextLang = NurtureLanguage.isUrdu ? 'en' : 'ur';
    final currentQid = _questions.isNotEmpty ? _questions[_index].id : null;
    await NurtureLanguage.setLanguage(nextLang);
    await _loadQuestionnaire(checkDraft: false, preserveQuestionId: currentQid);
    if (_inFollowUpStep && _answers.isNotEmpty) {
      try {
        final review = await _requestFollowUpReview(force: true);
        if (mounted) setState(() => _followUpReview = review);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          NurtureLanguage.t('Developmental Assessment', 'نشوونما کی اسیسمنٹ'),
        ),
        actions: [
          TextButton(
            key: const Key('assessment-lang-toggle'),
            onPressed: _loading || _submitting ? null : _toggleLanguage,
            child: Text(
              NurtureLanguage.isUrdu ? 'EN' : 'اردو',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (_draftId != null || _answers.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'save') _syncDraftProgress(showFeedback: true);
                if (value == 'discard') _discardDraft();
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'save',
                  child: Text(
                    NurtureLanguage.t('Save Draft', 'ڈرافٹ محفوظ کریں'),
                  ),
                ),
                PopupMenuItem(
                  value: 'discard',
                  child: Text(
                    NurtureLanguage.t('Discard Draft', 'ڈرافٹ حذف کریں'),
                  ),
                ),
              ],
            ),
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: AnimatedMedicalLogo(size: 34),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 48,
                        color: AppTheme.textMuted,
                      ),
                      const SizedBox(height: 12),
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => _loadQuestionnaire(checkDraft: true),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(NurtureLanguage.retry),
                      ),
                    ],
                  ),
                ),
              )
            : !_assessmentAvailable
            ? _buildNewbornGuidanceView()
            : _questions.isEmpty
            ? Center(
                child: Text(
                  NurtureLanguage.t(
                    'No questions available for this age.',
                    'اس عمر کے لیے کوئی سوالات دستیاب نہیں ہیں۔',
                  ),
                ),
              )
            : _inFollowUpStep && _followUpReview != null
            ? _buildFollowUpView()
            : _buildQuestionView(),
      ),
    );
  }

  Widget _buildNewbornGuidanceView() {
    final guidance = _unavailableGuidance ?? const {};
    final tips =
        (guidance['tips'] as List?) ??
        (guidance['guidance_points'] as List?) ??
        const [];
    final title =
        (guidance['title'] ??
                NurtureLanguage.t(
                  'Newborn Developmental Guidance (0–1 Month)',
                  'نوزائیدہ بچوں کے لیے رہنمائی (0–1 ماہ)',
                ))
            .toString();
    final summary =
        (guidance['summary'] ??
                _unavailableReason ??
                NurtureLanguage.t(
                  'Scored developmental assessment becomes available at 2 months of age.',
                  'اسکورڈ اسیسمنٹ 2 ماہ کی عمر سے دستیاب ہوتی ہے۔',
                ))
            .toString();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: AppTheme.mintSurface,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.child_friendly_rounded,
                          color: AppTheme.primaryTeal,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: AppTheme.deepTeal,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(summary, style: const TextStyle(height: 1.45)),
                  ],
                ),
              ),
            ),
            if (tips.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        NurtureLanguage.t(
                          'Care & Observation Tips',
                          'نگہداشت اور مشاہدے کے نکات',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      for (final tip in tips)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.check_circle_outline_rounded,
                                size: 18,
                                color: AppTheme.primaryTeal,
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: Text(tip.toString())),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: Text(NurtureLanguage.back),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuestionView() {
    final question = _questions[_index];
    final selected = _answers[question.id];
    final total = _questions.length;
    final progress = (_index + 1) / total;
    final ageMonths =
        (_ageData['total_months'] as num?)?.toInt() ??
        AgeUtils.calculateAgeInMonths(widget.child.dateOfBirth);
    final ageBand =
        (_ageData['age_group_label'] ??
                _ageData['age_group'] ??
                AgeUtils.ageBandForMonths(ageMonths))
            .toString();

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Progress Header
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${widget.child.childName} • $ageBand',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.deepTeal,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.mintSurface,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  NurtureLanguage.t(
                                    'Question ${_index + 1} of $total',
                                    'سوال ${_index + 1} از $total',
                                  ),
                                  key: const Key('assessment-progress-label'),
                                  style: const TextStyle(
                                    color: AppTheme.primaryTeal,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              color: AppTheme.primaryTeal,
                              backgroundColor: AppTheme.mintSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_warnings.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final w in _warnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          w,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.moderateColor,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 14),

                  // Single Question Card. Rendered directly instead of inside
                  // an AnimatedSwitcher: a retained outgoing card keeps its
                  // option tiles hit-testable, so a tap during the transition
                  // could answer the previous question.
                  Card(
                    key: ValueKey('${question.id}_${NurtureLanguage.current}'),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              Chip(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: AppTheme.mintSurface,
                                label: Text(
                                  _localizedDomain(question.domain),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primaryTeal,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            question.text,
                            key: const Key('assessment-question-text'),
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                              height: 1.4,
                            ),
                          ),
                          if (question.clarificationTip.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              '${NurtureLanguage.t('Observation tip', 'مشاہدے کا نکتہ')}: ${question.clarificationTip}',
                              style: const TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          for (final opt in _options)
                            _OptionTile(
                              option: opt,
                              selected: selected == opt.value,
                              onTap: () => _selectAnswer(opt.value),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _buildBottomNav(),
      ],
    );
  }

  Widget _buildFollowUpView() {
    final review = _followUpReview!;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    color: AppTheme.mintSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            NurtureLanguage.t(
                              'Follow-Up Clarification',
                              'مزید وضاحت',
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: AppTheme.deepTeal,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            NurtureLanguage.t(
                              'Response coverage: ${review.responseCoveragePercentage.toStringAsFixed(0)}% (${review.countedAnswers}/${review.eligibleDevelopmentalQuestions} scored). Clarifications are optional and never alter scores automatically.',
                              'جوابات کی کوریج: ${review.responseCoveragePercentage.toStringAsFixed(0)}%۔ وضاحتی سوالات اختیاری ہیں۔',
                            ),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final pc in review.proactiveClarifications) ...[
                    const SizedBox(height: 10),
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.info_outline_rounded,
                          color: AppTheme.moderateColor,
                        ),
                        title: Text(
                          (pc['title'] ??
                                  pc['rule'] ??
                                  NurtureLanguage.t('Notice', 'اطلاع'))
                              .toString(),
                        ),
                        subtitle: Text((pc['message'] ?? '').toString()),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  for (final fu in review.followUps)
                    _FollowUpCard(
                      item: fu,
                      selectedClarification:
                          _clarificationsByQuestion[fu.questionId],
                      confirmedAnswer: _confirmedAnswers[fu.questionId],
                      options: _options,
                      onClarify: (responseValue, skipped) {
                        setState(() {
                          _clarificationsByQuestion[fu.questionId] = {
                            'question_id': fu.questionId,
                            'follow_up_id': fu.followUpId,
                            'response': skipped ? null : responseValue,
                            'skipped': skipped,
                          };
                        });
                      },
                      onConfirmAnswer: (ansValue) {
                        setState(() {
                          if (ansValue == null) {
                            _confirmedAnswers.remove(fu.questionId);
                          } else {
                            _confirmedAnswers[fu.questionId] = ansValue;
                          }
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppTheme.borderLight)),
          ),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => setState(() => _inFollowUpStep = false),
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(NurtureLanguage.back),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('followup-submit'),
                  onPressed: _submitting ? null : _submitFinal,
                  icon: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded),
                  label: Text(
                    NurtureLanguage.t(
                      'Submit Assessment',
                      'اسیسمنٹ جمع کرائیں',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomNav() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.borderLight)),
      ),
      child: Row(
        children: [
          if (_index > 0)
            OutlinedButton.icon(
              key: const Key('assessment-previous'),
              onPressed: _submitting || _savingDraft ? null : _previous,
              icon: const Icon(Icons.arrow_back_rounded),
              label: Text(NurtureLanguage.t('Previous', 'پچھلا')),
            ),
          if (_index > 0) const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              key: const Key('assessment-next'),
              onPressed: _submitting || _savingDraft ? null : _nextOrReview,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      _index == _questions.length - 1
                          ? Icons.check_circle_outline_rounded
                          : Icons.arrow_forward_rounded,
                    ),
              label: Text(
                _index == _questions.length - 1
                    ? NurtureLanguage.t(
                        'Review & Submit',
                        'جائزہ لیں اور جمع کرائیں',
                      )
                    : NurtureLanguage.next,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _localizedDomain(String domain) {
  switch (domain.toLowerCase()) {
    case 'communication':
      return NurtureLanguage.t('COMMUNICATION', 'ابلاغ');
    case 'social':
      return NurtureLanguage.t('SOCIAL', 'سماجی میل جول');
    case 'cognitive':
      return NurtureLanguage.t('COGNITIVE', 'ذہنی نشوونما');
    case 'motor':
      return NurtureLanguage.t('MOTOR', 'جسمانی حرکات');
    case 'behavioral':
      return NurtureLanguage.t('BEHAVIORAL', 'رویے');
    default:
      return domain.toUpperCase();
  }
}

String _localizedOption(AssessmentOption option) {
  switch (option.value) {
    case 'usually':
      return NurtureLanguage.t('Usually', 'اکثر');
    case 'sometimes':
      return NurtureLanguage.t('Sometimes', 'کبھی کبھی');
    case 'rarely':
      return NurtureLanguage.t('Rarely', 'شاذ و نادر');
    case 'not_sure':
      return NurtureLanguage.t('Not Sure', 'یقین نہیں');
    default:
      return option.label;
  }
}

class _FollowUpCard extends StatelessWidget {
  const _FollowUpCard({
    required this.item,
    required this.selectedClarification,
    required this.confirmedAnswer,
    required this.options,
    required this.onClarify,
    required this.onConfirmAnswer,
  });

  final FollowUpQuestionItem item;
  final Map<String, dynamic>? selectedClarification;
  final String? confirmedAnswer;
  final List<AssessmentOption> options;
  final void Function(String? responseValue, bool skipped) onClarify;
  final void Function(String? answerValue) onConfirmAnswer;

  @override
  Widget build(BuildContext context) {
    final isSkipped = selectedClarification?['skipped'] == true;
    final selectedResponse = selectedClarification?['response']?.toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.questionText != null)
              Text(
                item.questionText!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 6),
            Text(
              item.prompt,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final opt in item.responseOptions)
                  ChoiceChip(
                    label: Text(
                      (opt['label'] ?? opt['value'] ?? '').toString(),
                    ),
                    selected:
                        !isSkipped &&
                        selectedResponse == opt['value']?.toString(),
                    onSelected: (_) =>
                        onClarify(opt['value']?.toString(), false),
                  ),
                if (item.allowsSkip)
                  ChoiceChip(
                    label: Text(NurtureLanguage.t('Skip', 'چھوڑ دیں')),
                    selected: isSkipped,
                    onSelected: (_) => onClarify(null, true),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              NurtureLanguage.t(
                'Optional: Confirm or update final answer',
                'اختیاری: حتمی جواب کی تصدیق یا تبدیلی کریں',
              ),
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final opt in options)
                  ChoiceChip(
                    label: Text(_localizedOption(opt)),
                    selected: confirmedAnswer == opt.value,
                    onSelected: (sel) =>
                        onConfirmAnswer(sel ? opt.value : null),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AssessmentOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        key: Key('assessment-option-${option.value}'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: selected ? AppTheme.mintSurface : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppTheme.primaryTeal : AppTheme.borderLight,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AppTheme.primaryTeal : AppTheme.textMuted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _localizedOption(option),
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 15,
                    color: selected ? AppTheme.deepTeal : AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
