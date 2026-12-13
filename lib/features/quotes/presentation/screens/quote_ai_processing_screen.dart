import '../../../../core/navigation/sign2digital_navigation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../../../core/services/active_company_session.dart';

import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../profile/data/app_settings_repository.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../jobs/presentation/widgets/sign2digital_job_progress_indicator.dart';
import '../../domain/quote_draft_input.dart';
import '../../domain/quote_extraction_models.dart';
import '../../domain/quote_preparation_service.dart';
import '../../domain/quote_review_models.dart';
import '../widgets/sign2digital_extracted_information_card.dart';
import 'review_quote_screen.dart';

/// Dedicated full-page quote preparation UI, distinct from the voice popup.
/// It never invents a percentage or marks AI guesses verified.
class QuoteAiProcessingScreen extends StatefulWidget {
  const QuoteAiProcessingScreen({
    super.key,
    this.input,
    this.service,
    this.initialSnapshot,
    this.demoReviewDraft,
    this.onReview,
    this.onStageChanged,
    this.onReviewStarted,
    this.onQuoteApproved,
    this.returnDraft = false,
    this.embedded = false,
    this.onDraftReady,
    this.directPhoto = false,
    this.sourcePhotoBytes,
  });

  /// The real source gathered on Create Quote.
  final QuoteDraftInput? input;
  final QuotePreparationService? service;

  /// Explicitly supplied state; use figmaPreview for design/testing only.
  final QuotePreparationSnapshot? initialSnapshot;
  /// Keeps the manual UI tour on the same quote; not an AI result.
  final QuoteReviewDraft? demoReviewDraft;
  final ValueChanged<QuotePreparationSnapshot>? onReview;
  /// Optional progress feedback to a source note without changing quote flow.
  final ValueChanged<QuotePreparationStage>? onStageChanged;
  final VoidCallback? onReviewStarted;
  final ValueChanged<QuoteReviewDraft>? onQuoteApproved;
  final bool returnDraft;
  final bool embedded;
  final bool directPhoto;
  final Uint8List? sourcePhotoBytes;
  final ValueChanged<QuoteReviewDraft>? onDraftReady;

  @override
  State<QuoteAiProcessingScreen> createState() => _QuoteAiProcessingScreenState();
}

class _QuoteAiProcessingScreenState extends State<QuoteAiProcessingScreen> {
  late QuotePreparationSnapshot _snapshot;
  StreamSubscription<QuotePreparationSnapshot>? _subscription;
  bool _showingDemo = false;
  int _generation = 0;
  bool _autoOpening = false;
  late final int? _companyAtStart;
  QuoteReviewDraft? _reviewDraft;
  QuoteDraftInput? _currentInput;
  final TextEditingController _clarification = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Bind before asynchronous analysis or any company switch.
    _companyAtStart = ActiveCompanySession.companyId;
    _snapshot = widget.initialSnapshot ??
        ((widget.service != null && widget.input != null)
            ? const QuotePreparationSnapshot(stage: QuotePreparationStage.preparing)
            : QuotePreparationSnapshot.unavailable);
    _showingDemo = _snapshot.isDemo;
    _currentInput = widget.input;
    if (widget.service != null && widget.input != null) {
      _runService();
    }
  }

  void _runService() {
    final service = widget.service;
    final input = _currentInput;
    if (service == null || input == null) {
      return;
    }
    _subscription?.cancel();
    final generation = ++_generation;
    _autoOpening = false;
    // The caller marks preparation active before pushing this route.
    // Do not notify the previous route during this widget's initState/build.
    setState(() {
      _showingDemo = false;
      _reviewDraft = null;
      _snapshot = const QuotePreparationSnapshot(
        stage: QuotePreparationStage.preparing,
      );
    });
    try {
      _subscription = service.prepare(input).listen(
        (snapshot) {
          if (!mounted || generation != _generation) {
            return;
          }
          // Explicit demo snapshots cannot be passed off as a service response.
          if (snapshot.isDemo) {
            setState(() => _snapshot = const QuotePreparationSnapshot(
              stage: QuotePreparationStage.failed,
              message: 'The extraction service returned preview data rather than a real result.',
            ));
            _subscription?.cancel();
            return;
          }
          setState(() => _snapshot = snapshot);
          widget.onStageChanged?.call(snapshot.stage);
          if (widget.directPhoto && !_autoOpening && ((snapshot.stage == QuotePreparationStage.completed && snapshot.items.isNotEmpty) || snapshot.stage == QuotePreparationStage.needsClarification)) {
            _autoOpening = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && generation == _generation && ModalRoute.of(context)?.isCurrent == true && ActiveCompanySession.companyId == _companyAtStart) _openReview();
            });
          }
        },
        onError: (Object error, StackTrace trace) {
          if (!mounted || generation != _generation) {
            return;
          }
          widget.onStageChanged?.call(QuotePreparationStage.failed);
          setState(() => _snapshot = QuotePreparationSnapshot(
            stage: QuotePreparationStage.failed,
            message: 'Quote extraction failed. Please try again.',
            fields: _snapshot.fields,
            items: _snapshot.items,
            currency: _snapshot.currency,
            progressPercentage: _snapshot.progressPercentage,
          ));
        },
        onDone: () {
          if (!mounted || generation != _generation) {
            return;
          }
          if (_snapshot.stage == QuotePreparationStage.preparing ||
              _snapshot.stage == QuotePreparationStage.extracting ||
              _snapshot.stage == QuotePreparationStage.partial) {
            setState(() => _snapshot = QuotePreparationSnapshot(
              stage: QuotePreparationStage.failed,
              message: 'Quote extraction ended without a completed result.',
              fields: _snapshot.fields,
              items: _snapshot.items,
              currency: _snapshot.currency,
              progressPercentage: _snapshot.progressPercentage,
            ));
          }
        },
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _snapshot = QuotePreparationSnapshot(
        stage: QuotePreparationStage.failed,
        message: 'Could not start quote extraction.',
      ));
    }
  }

  void _submitClarification() {
    final input = _currentInput;
    final work = _clarification.text.trim();
    if (input == null || widget.service == null || work.isEmpty) return;
    final previous = input.clarification?.trim() ?? '';
    final appended = previous.isEmpty ? work : '$previous\n$work';
    if (appended.length > 4000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Please shorten the additional details to 4,000 characters.')));
      return;
    }
    _currentInput = QuoteDraftInput(
      method: input.method,
      createdAt: input.createdAt,
      companyId: input.companyId,
      clientId: input.clientId,
      jobId: input.jobId,
      clientName: input.clientName,
      clientEmail: input.clientEmail,
      clientPhone: input.clientPhone,
      clientAddress: input.clientAddress,
      sourceNoteId: input.sourceNoteId,
      description: input.description,
      audioPath: input.audioPath,
      photoPath: input.photoPath,
      photoEstimate: input.photoEstimate,
      photoCurrency: input.photoCurrency,
      clarification: appended,
    );
    _clarification.clear();
    _runService();
  }

  void _previewExample() {
    _generation++;
    _subscription?.cancel();
    setState(() {
      _showingDemo = true;
      _snapshot = QuotePreparationSnapshot.figmaPreview;
    });
  }

  void _back() {
    _generation++;
    _subscription?.cancel();
    Navigator.of(context).maybePop();
  }

  void _openReview() {
    if (widget.directPhoto && ActiveCompanySession.companyId != _companyAtStart) return;
    final photoOnlyFallback = widget.directPhoto && _snapshot.stage == QuotePreparationStage.needsClarification;
    if (!_showingDemo && !photoOnlyFallback &&
        _snapshot.stage != QuotePreparationStage.completed) {
      return;
    }
    if (!_showingDemo && !photoOnlyFallback && _snapshot.items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('No work items were extracted. Please try again.'),
      ));
      return;
    }
    if (!_showingDemo && widget.onReview != null) {
      widget.onReview!(_snapshot);
      return;
    }
    if (photoOnlyFallback) {
      final input = _currentInput;
      _reviewDraft ??= QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}', date: DateTime.now(),
        clientId: input?.clientId, jobId: input?.jobId, companyId: input?.companyId,
        sourceNoteId: input?.sourceNoteId, clientName: input?.clientName ?? '',
        clientEmail: input?.clientEmail ?? '', clientPhone: input?.clientPhone ?? '',
        billingAddress: input?.clientAddress ?? '',
        currency: input?.photoCurrency ?? AppSettingsSession.current.value.currencyCode,
        sourceMethod: 'manual', items: [],
      );
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(
        _snapshot.clarificationQuestion ?? 'The photo could not be interpreted reliably. Add work items manually.',
      )));
    } else {
      _reviewDraft ??= _showingDemo
          ? (widget.demoReviewDraft?.copy() ?? QuoteReviewDraft.figmaDemo())
          : QuoteReviewDraft.fromExtraction(_snapshot, _currentInput);
    }
    if (widget.directPhoto && widget.sourcePhotoBytes?.isNotEmpty == true && _reviewDraft!.attachedPhotos.isEmpty) {
      _reviewDraft!.addAttachedPhotos([base64Encode(widget.sourcePhotoBytes!)]);
    }
    // A selected default applies only to new quotes, unless the source
    // explicitly specified its currency. Do not convert existing amounts.
    if (!_showingDemo && !photoOnlyFallback && _snapshot.currency == null) {
      _reviewDraft!.currency = AppSettingsSession.current.value.currencyCode;
    }
    if (!mounted) {
      return;
    }
    if (widget.returnDraft && !_showingDemo) {
      if (_snapshot.validityDays == null) _reviewDraft!.validUntil = null;
      if (widget.embedded) {
        widget.onDraftReady?.call(_reviewDraft!);
      } else {
        Navigator.of(context).pop(_reviewDraft!);
      }
      return;
    }
    if (!_showingDemo && _reviewDraft!.serverId == null && _reviewDraft!.terms.trim().isEmpty) {
      _reviewDraft!.terms = AppStrings.of(context).tr('This quotation is valid until the stated date. Work begins upon acceptance and receipt of the agreed deposit, where applicable. Additional work requires customer approval and may incur extra charges. Estimated schedules may change due to unforeseen circumstances or material availability. Payment follows the agreed terms. Applicable taxes are shown in the quotation.');
    }
    widget.onReviewStarted?.call();
    if (widget.directPhoto) {
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ReviewQuoteScreen(initialDraft: _reviewDraft!, onApproved: widget.onQuoteApproved)));
      return;
    }
    Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
      builder: (_) => ReviewQuoteScreen(
        initialDraft: _reviewDraft!, onApproved: widget.onQuoteApproved),
    ));
  }

  @override
  void dispose() {
    _generation++;
    _subscription?.cancel();
    _clarification.dispose();
    super.dispose();
  }

  bool get _working => switch (_snapshot.stage) {
    QuotePreparationStage.preparing ||
    QuotePreparationStage.extracting ||
    QuotePreparationStage.partial => !_showingDemo,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    final completed = !_showingDemo &&
        _snapshot.stage == QuotePreparationStage.completed;
    // Completion of the extraction is measurable even when the API provides
    // no intermediate percentage. Do not imply the draft is approved.
    final progress = completed ? 100.0 : _snapshot.safeProgress;
    final showProgress = _working || _showingDemo || progress != null;
    final canReview = !_showingDemo &&
        _snapshot.stage == QuotePreparationStage.completed;

    final content = Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  Center(child: Image.asset(
                    'assets/create_quote.png',
                    key: const Key('create-quote-illustration'),
                    width: 223, height: 168,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox(width: 223, height: 168,
                          child: Center(child: LocalizedUiText('Quote illustration unavailable'))),
                  )),
                  const SizedBox(height: 25),
                  LocalizedUiText(_snapshot.stage == QuotePreparationStage.failed
                        ? 'Could Not Prepare Quote'
                        : _snapshot.stage == QuotePreparationStage.needsClarification
                            ? 'More Details Needed'
                        : completed
                            ? 'Quote Draft Ready'
                            : 'Preparing Your Quote...',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.heading),
                  const SizedBox(height: 10),
                  Text(
                    AppStrings.of(context).format(
                    !_showingDemo && _snapshot.stage == QuotePreparationStage.unavailable
                        ? 'Quote extraction is not available yet. You can preview the design with clearly marked sample information.'
                        : !_showingDemo && _snapshot.stage == QuotePreparationStage.failed
                            ? 'We could not complete quote extraction. Your source input has not been turned into a quote.'
                            : _snapshot.stage == QuotePreparationStage.needsClarification
                                ? 'Your original instructions are saved. Add a little more detail to continue.'
                            : completed
                                ? 'AI extracted {count} work items. Confirm the details and enter missing prices in Review Quote.'
                                : 'Our AI is analysing your input and extracting the key details. This only takes a few seconds',
                    {'count': _snapshot.items.length}),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                      fontWeight: FontWeight.w500, height: 1.35,
                      color: AppColors.secondaryText),
                  ),
                  const SizedBox(height: 25),
                  if (showProgress) ...[
                    if (progress != null)
                      Sign2DigitalJobProgressIndicator(
                        key: const Key('quote-processing-progress'),
                        percentage: progress,
                        barHeight: 6,
                        labelGap: 16,
                      )
                    else
                      Semantics(
                        label: AppStrings.of(context).tr('Preparing quote, progress is not measurable'),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          color: AppColors.primary,
                          backgroundColor: Color(0xFFE9EDF0),
                        ),
                      ),
                    const SizedBox(height: 25),
                  ],
                  if (_showingDemo)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _StatusMessage(
                        key: const Key('quote-demo-label'),
                        text: 'UI DEMO — These are example values, not AI-extracted results. 60% is a sample progress value.',
                      ),
                    ),
                  if (!_showingDemo &&
                      (_snapshot.stage == QuotePreparationStage.unavailable ||
                       _snapshot.stage == QuotePreparationStage.failed)) ...[
                    _StatusMessage(
                      key: const Key('quote-service-status'),
                      text: _snapshot.message ?? 'AI quote generation is unavailable.',
                    ),
                    const SizedBox(height: 16),
                    if (widget.service != null && widget.input != null)
                      OutlinedButton.icon(
                        key: const Key('quote-processing-retry'),
                        onPressed: _runService,
                        icon: const Icon(Icons.refresh),
                        label: const LocalizedUiText('Retry'),
                      )
                    else
                      OutlinedButton(
                        key: const Key('quote-preview-example'),
                        onPressed: _previewExample,
                        child: const LocalizedUiText('Preview Figma example'),
                      ),
                    const SizedBox(height: 25),
                  ],
                  if (_snapshot.stage == QuotePreparationStage.needsClarification && !widget.directPhoto) ...[
                    _StatusMessage(
                      key: const Key('quote-clarification-question'),
                      text: _snapshot.clarificationQuestion ??
                          'What work should be included in the quotation?',
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const Key('quote-clarification-input'),
                      controller: _clarification,
                      minLines: 3,
                      maxLines: 5,
                      maxLength: 4000,
                      keyboardType: TextInputType.multiline,
                      decoration: InputDecoration(
                        labelText: AppStrings.of(context).tr('Additional Work Details'),
                        hintText: AppStrings.of(context).tr('e.g. Replace the bathroom sink and repair the tiles'),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: AppColors.primary),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: AppColors.primary),
                        ),
                      ),
                      style: const TextStyle(
                        fontFamily: 'Inter', fontSize: 14, color: AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('quote-clarification-submit'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _submitClarification,
                      child: const LocalizedUiText('Continue Quote'),
                    ),
                  ],
                  if (completed && !widget.directPhoto) ...[
                    const Padding(
                      padding: EdgeInsets.only(bottom: 14),
                      child: Row(children: [
                        Icon(Icons.check_circle_outline, size: 20,
                          color: AppColors.primary),
                        SizedBox(width: 8),
                        Expanded(child: LocalizedUiText(
                          'Extraction complete · AI suggestions need review',
                          key: Key('quote-processing-complete-label'),
                          style: TextStyle(fontFamily: 'Inter', fontSize: 13,
                            fontWeight: FontWeight.w500, color: AppColors.dark),
                        )),
                      ]),
                    ),
                  ],
                  if (!widget.directPhoto && (_showingDemo ||
                      _snapshot.fields.isNotEmpty ||
                      completed ||
                      _snapshot.stage == QuotePreparationStage.partial))
                    Sign2DigitalExtractedInformationCard(
                      fields: _snapshot.fields,
                    ),
                  if (canReview && !widget.directPhoto && (_currentInput?.photoEstimate ?? false)) ...[
                    const SizedBox(height: 16),
                    const LocalizedUiText('Written prices are retained. Suggested CHF prices are indicative.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Inter', fontSize: 14)),
                  ],
                  if (canReview && !widget.directPhoto) ...[
                    const SizedBox(height: 25),
                    FilledButton(
                      key: const Key('quote-processing-review'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: _openReview,
                      child: const LocalizedUiText('Review Quote Draft'),
                    ),
                  ],
                  if (_showingDemo) ...[
                    const SizedBox(height: 25),
                    FilledButton(
                      key: const Key('quote-demo-review'),
                      onPressed: _openReview,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const LocalizedUiText('Preview Review Quote (demo)'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _showingDemo = false;
                          _snapshot = QuotePreparationSnapshot.unavailable;
                        });
                      },
                      child: const LocalizedUiText('Return to service status'),
                    ),
                  ],
                ],
              );
    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(child: Column(children: [
        Sign2DigitalHeader(translateTitle: true, title: 'Create Quote', onBack: _back),
        Expanded(child: SingleChildScrollView(
          key: const Key('quote-preparation-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 36),
          child: LayoutBuilder(builder: (context, constraints) {
            return Center(child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth > 1024
                  ? 960 : constraints.maxWidth),
              child: content,
            ));
          }),
        )),
      ])),
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.placeholder.withAlpha(26),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(AppStrings.of(context).tr(text), style: const TextStyle(
        fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500,
        height: 1.3, color: AppColors.dark,
      )),
    );
  }
}
