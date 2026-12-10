import 'dart:async';
import 'dart:convert';
import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_work_item_card.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../../../../core/services/active_company_session.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_ai_voice_button.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../jobs/presentation/widgets/ai_voice_flow_dialog.dart';
import '../../../jobs/services/voice_job_extraction_service.dart';
import '../../../jobs/services/voice_recorder_service.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_summary_card.dart';
import '../../../quotes/domain/quote_review_models.dart' show quoteMoney, quotePercentText, QuoteReviewWorkItem;
import '../../data/demo_document_repository.dart';
import '../../data/remote_addendum_repository.dart';
import '../../data/remote_document_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../domain/addendum_draft.dart';
import '../../domain/addendum_signature_request.dart';
import '../../domain/document_record.dart';
import '../../services/addendum_voice_extraction_service.dart';
import 'document_details_screen.dart';
import '../../../quotes/presentation/screens/document_signed_success_screen.dart';

/// Flutter-only addendum editing. Neither "Create" nor AI asserts server approval.
class CreateAddendumScreen extends StatefulWidget {
  const CreateAddendumScreen({
    super.key,
    this.linkedDocument,
    this.repository,
    this.draftId,
    this.voiceRecorderFactory,
    this.voiceExtractionService,
    this.requestTemporaryApiKey,
    this.requestAddendumSignature,
    this.jobId,
  });

  final DocumentRecord? linkedDocument;
  final DocumentRepository? repository;
  final String? draftId;
  /// Job-scoped Addenda must never link a signed document from another job.
  final String? jobId;
  final VoiceRecorderService Function()? voiceRecorderFactory;
  final AddendumVoiceExtractionService? voiceExtractionService;
  final Future<String?> Function(BuildContext)? requestTemporaryApiKey;
  final AddendumSignatureRequestService? requestAddendumSignature;

  @override
  State<CreateAddendumScreen> createState() => _CreateAddendumScreenState();
}

class _CreateAddendumScreenState extends State<CreateAddendumScreen> {
  final _number = TextEditingController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final List<QuoteReviewWorkItem> _items = [];
  int _vatBasisPoints = -1;
  bool _loadingVat = false;
  bool _dateExplicit = false;
  String? _nextNumber;
  int _itemSerial = 0;
  int _itemGeneration = 0;
  late final DocumentRepository _repository;
  late final String _id;
  DocumentRecord? _linked;
  DateTime? _effectiveDate;
  PlatformFile? _logo;
  List<String> get _photos => _items.expand((item) => item.photos).toList();
  bool _detailsExpanded = true;
  bool _workExpanded = true;
  bool _voiceOpen = false;
  bool _creating = false;
  bool _loadingExisting = false;
  AddendumDraft? _serverDraft;

  bool get _editMode =>
      RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(widget.draftId ?? '');

  bool get _live => MobileAuthRepository.shared.isSignedIn &&
      (widget.repository == null ||
          widget.repository is RemoteDocumentRepository);

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ??
        (_live ? RemoteDocumentRepository.shared
            : const DemoDocumentRepository());
    _id = widget.draftId ?? 'local-addendum-${DateTime.now().microsecondsSinceEpoch}';
    final existing = AddendumDraftSession.load(_id);
    _serverDraft = existing?.serverId != null ? existing : null;
    if (existing == null && _editMode && _live) {
      _loadingExisting = true;
      _restoreServerDraft(int.parse(_id.substring('addendum-'.length)));
    }
    _number.text = existing?.number ?? '';
    _title.text = existing?.title ?? '';
    _description.text = existing?.description ?? '';
    _vatBasisPoints = existing?.vatBasisPoints ?? (_live ? -1 : 0);
    _effectiveDate = existing?.effectiveDate ?? DateTime.now();
    _dateExplicit = existing?.effectiveDate != null;
    _logo = existing?.logo;
    if (existing != null) _restoreItems(existing);
    if (_live && existing == null && !_editMode) _loadDefaults();
    _linked = widget.linkedDocument;
    if ((existing?.linkedDocumentId ?? '').isNotEmpty &&
        existing!.linkedDocumentId != _linked?.id) {
      _restoreLink(existing.linkedDocumentId!);
    }
  }

  String _newItemId() => 'addendum-work-${_itemSerial++}';

  void _restoreItems(AddendumDraft draft) {
    _items.clear();
    if (draft.items != null) {
      for (final item in draft.items!) {
        _items.add(QuoteReviewWorkItem(id: _newItemId(), title: item.title,
          description: item.description, quantity: item.quantity, unitPrice: item.unitPrice,
          photos: item.photos));
      }
    } else if (draft.hasPricedWork || draft.photos.isNotEmpty || draft.title.isNotEmpty) {
      _items.add(QuoteReviewWorkItem(id: _newItemId(),
        title: draft.additionalWork.isNotEmpty ? draft.additionalWork : draft.title,
        description: draft.description, quantity: draft.hasPricedWork ? draft.quantity : '1',
        unitPrice: draft.hasPricedWork ? draft.unitPrice : '0', photos: draft.photos));
    }
    _itemGeneration++;
  }

  Future<void> _loadDefaults() async {
    if (_loadingVat) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _loadingVat = true);
    try {
      final prefs = await DocumentPreferencesRepository.shared.load();
      if (mounted && company == ActiveCompanySession.companyId && _serverDraft == null) {
        setState(() => _vatBasisPoints = prefs.vatBasisPoints ?? -1);
      }
    } catch (_) {
      // Never silently replace an unknown company rate with zero.
    } finally {
      if (mounted) setState(() => _loadingVat = false);
    }
    try {
      final number = await RemoteAddendumRepository.shared.nextNumberPreview();
      if (mounted && company == ActiveCompanySession.companyId && _serverDraft == null) {
        setState(() => _nextNumber = number);
      }
    } catch (_) {}
  }

  Future<void> _restoreServerDraft(int id) async {
    try {
      final remote = await RemoteAddendumRepository.shared.get(id);
      if (!mounted) return;
      setState(() {
        _serverDraft = remote;
        _number.text = remote.number;
        _title.text = remote.title;
        _description.text = remote.description;
        _vatBasisPoints = remote.vatBasisPoints;
        _effectiveDate = remote.effectiveDate;
        _dateExplicit = true;
        _restoreItems(remote);
      });
      if (remote.linkedDocumentId != null) {
        await _restoreLink(remote.linkedDocumentId!);
      }
    } catch (_) {
      _notice('Saved addendum could not be loaded.');
    } finally {
      if (mounted) setState(() => _loadingExisting = false);
    }
  }

  Future<void> _restoreLink(String id) async {
    try {
      final records = await _repository.listDocuments();
      if (!mounted) return;
      for (final doc in records) {
        if (doc.id == id && (widget.jobId == null ||
            doc.jobId == widget.jobId ||
            doc.quote?.jobId == widget.jobId)) {
          setState(() => _linked = doc);
          return;
        }
      }
    } catch (_) { _notice('Saved document link could not be restored.'); }
  }

  void _notice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: LocalizedUiText(message)));
  }

  String get _currency => _serverDraft?.currency ?? _linked?.quote?.currency ?? 'CHF';

  AddendumDraft _draft() => AddendumDraft(
    id: _serverDraft?.id ?? _id, number: _number.text.trim(),
    serverId: _serverDraft?.serverId,
    serverRevision: _serverDraft?.serverRevision,
    serverStatus: _serverDraft?.serverStatus ?? 'draft',
    currency: _currency,
    quoteServerId: _serverDraft?.quoteServerId,
    title: _title.text.trim().isNotEmpty ? _title.text.trim() : (_items.isEmpty ? '' : _items.first.title.trim()),
    description: _description.text.trim().isNotEmpty ? _description.text.trim() : (_items.isEmpty ? '' : (_items.first.description.trim().isNotEmpty ? _items.first.description.trim() : _items.first.title.trim())),
    effectiveDate: _effectiveDate,
    linkedDocumentId: _linked?.id, logo: _logo,
    photos: List<String>.unmodifiable(_photos),
    items: _items.map((item) => item.copy()).toList(growable: false),
    additionalWork: _items.length == 1 ? _items.first.title.trim() : '',
    quantity: _items.length == 1 ? _items.first.quantity : '',
    unitPrice: _items.length == 1 ? _items.first.unitPrice : '',
    vatBasisPoints: _vatBasisPoints,
    linkedDocumentNumber: _linked?.number,
    linkedJobId: _linked?.jobId ?? _linked?.quote?.jobId,
    linkedClientId: _serverDraft?.linkedClientId ??
        _linked?.quote?.clientId,
  );

  void _reviewAddendum() {
    final draft = _draft();
    final source = _linked;
    if (source == null || source.id != draft.linkedDocumentId) {
      _notice('Select the original document before reviewing.');
      return;
    }
    showSign2DigitalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const LocalizedUiText('Review Addendum', style: TextStyle(
            fontSize: 18, fontWeight: FontWeight.w600,
            fontFamily: 'Inter', color: AppColors.dark)),
          const SizedBox(height: 12),
          Text('Original: ${source.number}'),
          Text(draft.number.isEmpty
            ? 'Addendum: Assigned automatically on save'
            : 'Addendum: ${draft.number}'),
          Text(draft.title),
          const SizedBox(height: 10),
          Text(draft.description),
          if (draft.effectiveDate != null) Text(_dateText(draft.effectiveDate)),
          if (draft.photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final photo in draft.photos) Image.memory(base64Decode(photo),
                width: 85, height: 65, fit: BoxFit.contain),
            ]),
          ],
          for (final item in draft.items ?? const <QuoteReviewWorkItem>[]) ...[
            const Divider(),
            Text(item.title), Text(item.description),
            Text('${item.quantity} × ${item.unitPrice} ${draft.currency}'),
            Text(quoteMoney(item.totalMinor, draft.currency)),
          ],
          const SizedBox(height: 10),
          Text('Subtotal: ${quoteMoney(draft.subtotalMinor, draft.currency)}'),
          Text(draft.vatBasisPoints < 0 ? AppStrings.of(context).tr('Set default VAT in App Settings') :
            'VAT (${quotePercentText(draft.vatBasisPoints)}%): ${quoteMoney(draft.vatMinor, draft.currency)}'),
          Text('Total: ${quoteMoney(draft.totalMinor, draft.currency)}'),
          const SizedBox(height: 10),
          const LocalizedUiText('Unsigned draft — customer approval has not been requested.'),
          const SizedBox(height: 14),
          Sign2DigitalPrimaryButton(
            key: const Key('addendum-review-close'),
            label: 'Continue Editing',
            onPressed: () => Navigator.pop(sheet),
          ),
        ]),
      ))),
    );
  }

  @override
  void dispose() {
    _number.dispose();
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _chooseDocument({String? reference}) async {
    try {
      final all = await _repository.listDocuments();
      if (!mounted) return;
      final candidates = all.where((record) {
        final sameJob = widget.jobId == null ||
            record.jobId == widget.jobId ||
            record.quote?.jobId == widget.jobId;
        if (!sameJob) return false;
        return _live
          ? record.id.startsWith('signed-') &&
              record.status.toLowerCase() == 'signed' &&
              record.verifiedSignedPdfAvailable
          : record.category != DocumentCategory.addends;
      }).toList();
      if (candidates.isEmpty) {
        _notice('No eligible documents are available to link.');
        return;
      }
      final matching = reference == null ? <DocumentRecord>[] : candidates
          .where((doc) =>
              doc.number.toLowerCase() == reference.trim().toLowerCase() ||
              doc.id.toLowerCase() == reference.trim().toLowerCase())
          .toList();
      // Even an exact AI match requires the user's explicit confirmation.
      final selection = await showSign2DigitalBottomSheet<DocumentRecord>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: ListView(
              shrinkWrap: true,
              children: [
                const ListTile(title: LocalizedUiText('Select an existing document')),
                if (reference != null)
                  ListTile(subtitle: Text(matching.length == 1
                      ? 'AI mentioned $reference. Select the matching record to confirm.'
                      : 'No unique match for "$reference". Select manually.')),
                for (final doc in candidates)
                  ListTile(
                    key: Key('addendum-document-choice-${doc.id}'),
                    title: Text(doc.title, style:
                      doc.category == DocumentCategory.quotes ||
                      doc.category == DocumentCategory.invoices
                        ? const TextStyle(fontWeight: FontWeight.w600) : null),
                    subtitle: Text(doc.project),
                    trailing: matching.contains(doc)
                        ? const Icon(Icons.check, color: AppColors.primary) : null,
                    onTap: () => Navigator.of(sheet).pop(doc),
                  ),
              ],
            ),
          ),
        ),
      );
      if (selection != null && mounted) setState(() => _linked = selection);
    } catch (_) {
      _notice('Unable to load existing documents.');
    }
  }

  Future<void> _chooseDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _effectiveDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setState(() { _effectiveDate = picked; _dateExplicit = true; });
  }

  String _dateText(DateTime? value) {
    if (value == null) return AppStrings.of(context).tr('Not set');
    const months = ['January','February','March','April','May','June',
      'July','August','September','October','November','December'];
    return '${months[value.month-1]} ${value.day}, ${value.year}';
  }

  Future<void> _applySuggestions(AddendumVoiceSuggestion result) async {
    if (!mounted) return;
    var applied = 0;
    setState(() {
      if (result.title != null || result.description != null || result.additionalWork != null) {
        final target = _items.isEmpty
          ? QuoteReviewWorkItem(id: _newItemId(), title: '', description: '')
          : _items.first;
        if (_items.isEmpty) _items.add(target);
        if (target.title.trim().isEmpty) {
          target.title = result.additionalWork ?? result.title ?? ''; applied++;
        }
        if (target.description.trim().isEmpty && result.description != null) {
          target.description = result.description!; applied++;
        }
        if (target.quantity.trim().isEmpty && result.quantity != null) {
          target.quantity = result.quantity!; applied++;
        }
        if (target.unitPrice.trim().isEmpty && result.unitPrice != null) {
          target.unitPrice = result.unitPrice!; applied++;
        }
        _itemGeneration++;
      }
      if (!_dateExplicit && result.effectiveDate != null) {
        _effectiveDate = result.effectiveDate; applied++;
      }
    });
    if (_linked == null && result.documentReference != null) {
      await _chooseDocument(reference: result.documentReference);
    }
    _notice('AI suggested $applied fields. Review before saving or creating.');
  }

  Future<void> _voice() async {
    if (_voiceOpen) return;
    _voiceOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: const Color(0x80000000),
        useSafeArea: true,
        builder: (_) => AiVoiceFlowDialog(
          recorder: widget.voiceRecorderFactory?.call() ??
              LocalVoiceRecorderService(),
          // Not used in addendum mode; explicit processing callback below.
          extraction: OpenAiVoiceJobExtractionService(),
          recordingTitle: 'Record Addendum Details',
          onAudioProcessed: (path) async {
            if (_live) {
              // Authenticated Laravel proxy; no API key exposed to mobile.
              final fields = await RemoteAddendumRepository.shared
                  .prepareVoice(path);
              await _applySuggestions(fields);
              return;
            }
            // Explicitly injected isolated testing service only.
            final key = await widget.requestTemporaryApiKey?.call(context);
            final extractor = widget.voiceExtractionService;
            if (key == null || extractor == null) {
              throw StateError('Sign in to use Addendum AI voice.');
            }
            await _applySuggestions(await extractor.extract(path, key));
          },
        ),
      );
    } finally {
      _voiceOpen = false;
    }
  }

  Future<void> _saveDraft() async {
    if (_creating || _loadingExisting || _loadingVat) return;
    if (_live && _vatBasisPoints < 0) { _notice('Set default VAT in App Settings'); return; }
    if (_editMode && _live && _serverDraft?.serverId == null) {
      _notice('Existing addendum must load before saving.');
      return;
    }
    if (!_live) {
      AddendumDraftSession.save(_draft());
      _notice('Addendum draft saved locally on this device for this session.');
      return;
    }
    final draft = _draft();
    if (draft.validationIssues.isNotEmpty) {
      _notice(draft.validationIssues.first);
      return;
    }
    setState(() => _creating = true);
    try {
      final saved = await RemoteAddendumRepository.shared.save(draft);
      if (!mounted) return;
      setState(() {
        _serverDraft = saved;
        _number.text = saved.number;
      });
      _notice('Addendum draft saved securely to your company.');
    } catch (_) {
      _notice('Unable to save addendum draft. No approval was recorded.');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _create() async {
    if (_creating || _loadingExisting || _loadingVat) return;
    if (_live && _vatBasisPoints < 0) { _notice('Set default VAT in App Settings'); return; }
    if (_editMode && _live && _serverDraft?.serverId == null) {
      _notice('Existing addendum must load before editing.');
      return;
    }
    final draft = _draft();
    if (draft.validationIssues.isNotEmpty) {
      _notice(draft.validationIssues.first);
      return;
    }
    setState(() => _creating = true);
    try {
      final eligible = await _repository.listDocuments();
      final linked = eligible.where((doc) =>
          doc.id == draft.linkedDocumentId &&
          doc.category != DocumentCategory.addends).toList();
      if (linked.length != 1) {
        _notice('The selected document is no longer available.');
        return;
      }
      final original = linked.single;
      final snapshot = draft.copyWith(
        number: _live ? draft.number
          : (draft.number.isEmpty
              ? AddendumDraftSession.nextLocalNumber() : draft.number),
        linkedDocumentNumber: original.number,
        linkedJobId: original.jobId ?? original.quote?.jobId,
        linkedClientId: original.quote?.clientId ??
            _serverDraft?.linkedClientId,
      );
      if (_live) {
        if (!RegExp(r'^signed-[1-9][0-9]*$').hasMatch(original.id) ||
            !original.verifiedSignedPdfAvailable ||
            original.status.toLowerCase() != 'signed') {
          _notice('A verified signed original is required to create an addendum.');
          return;
        }
        // M10 persists the distinct draft. Approval and customer consent are
        // separate explicit steps; neither is fabricated by this action.
        final saved = await RemoteAddendumRepository.shared.save(snapshot);
        if (!mounted) return;
        // Remember the backend ID before loading document details: if that
        // read fails, retrying must PATCH this record, never POST a duplicate.
        setState(() {
          _serverDraft = saved;
          _number.text = saved.number;
        });
        final details = await RemoteDocumentRepository.shared
            .details(saved.id);
        if (!mounted) return;
        if (!_editMode) {
          await Navigator.of(context).push<void>(MaterialPageRoute<void>(
            builder: (_) => DocumentSignedSuccessScreen.created(
              title: 'Addendum Created!', documentLabel: 'Addendum',
              number: saved.number, projectName: original.project,
            ),
          ));
          if (!mounted) return;
        } else {
          _notice('Addendum saved to your company. Review before approving.');
        }
        unawaited(Navigator.of(context).pushReplacement<void, void>(
          MaterialPageRoute(builder: (_) => DocumentDetailsScreen(
            documentId: details.id,
            document: details,
            loadDocument: RemoteDocumentRepository.shared.details,
            loadSignedPdf: RemoteDocumentRepository.shared.downloadPdf,
            requestAddendumSignature:
                RemoteAddendumRepository.shared.requestSignature,
            onApproveAddendum: (record) async {
              final serverId = int.parse(
                record.id.substring('addendum-'.length));
              final draft = await RemoteAddendumRepository.shared.get(serverId);
              await RemoteAddendumRepository.shared.approve(draft);
              return RemoteDocumentRepository.shared.details(record.id);
            },
          )),
        ));
        return;
      }
      AddendumDraftSession.create(snapshot);
      if (!mounted) return;
      final record = DocumentRecord(
        id: draft.id,
        category: DocumentCategory.addends,
        number: snapshot.number, title: 'Addendum ${snapshot.number}',
        project: original.project,
        customer: original.customer,
        timestamp: DateTime.now(),
        status: 'Draft',
        demoOnly: original.demoOnly,
        addendumDraftId: draft.id,
        createdAt: DateTime.now(),
        validUntil: draft.effectiveDate,
        related: [original],
      );
      _notice('Addendum created locally for UI testing; not sent or signed.');
      // Navigation completes only when the details route is later popped;
      // creating the addendum must not await that future.
      unawaited(Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute(builder: (_) => DocumentDetailsScreen(
          documentId: record.id, document: record,
          requestAddendumSignature: widget.requestAddendumSignature)),
      ));
    } catch (error) {
      _notice('Unable to create addendum: $error');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _addItem() {
    if (_items.length >= 50) { _notice('Maximum 50 work items.'); return; }
    setState(() => _items.add(QuoteReviewWorkItem(id: _newItemId(),
      title: '', description: '', quantity: '1')));
  }

  Future<void> _editDetails() async {
    final title = TextEditingController(text: _title.text);
    final description = TextEditingController(text: _description.text);
    try {
      final accepted = await showDialog<bool>(context: context, builder: (dialog) =>
        Sign2DigitalFormDialog(
          title: const LocalizedUiText('Edit Addendum Details'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: InputDecoration(labelText: AppStrings.of(dialog).tr('Title'))),
            TextField(controller: description, maxLines: 3,
              decoration: InputDecoration(labelText: AppStrings.of(dialog).tr('Description'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Cancel')),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: const LocalizedUiText('Save Changes')),
          ],
        ));
      if (mounted && accepted == true) setState(() {
        _title.text = title.text; _description.text = description.text;
      });
    } finally { title.dispose(); description.dispose(); }
  }

  Widget _sectionTitle(String title, bool expanded, VoidCallback toggle, {Widget? action}) => Row(children: [
    Expanded(child: Row(children: [
      Flexible(child: InkWell(onTap: toggle, borderRadius: BorderRadius.circular(10),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: LocalizedUiText(title, style: const TextStyle(fontFamily: 'Inter',
            fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark))))),
      if (action != null) ...[const SizedBox(width: 4), action],
    ])),
    IconButton(onPressed: toggle, visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
      icon: AnimatedRotation(turns: expanded ? .5 : 0, duration: const Duration(milliseconds: 180),
        child: const Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: AppColors.secondaryText))),
  ]);

  Widget _detailRow(String label, String value, {VoidCallback? onTap, bool divider = true, bool provisional = false, Key? key}) =>
    Column(children: [
      InkWell(key: key, onTap: onTap, borderRadius: BorderRadius.circular(10),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Row(children: [
          Expanded(flex: 4, child: LocalizedUiText(label, style: const TextStyle(fontFamily: 'Inter',
            fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.placeholder))),
          const SizedBox(width: 10),
          Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: TextStyle(fontFamily: 'Inter', fontSize: 14,
              fontWeight: FontWeight.w500, color: onTap == null ? AppColors.dark : AppColors.primary)),
            if (provisional) const LocalizedUiText('Provisional', style: TextStyle(fontSize: 11, color: AppColors.placeholder)),
          ])),
          if (onTap != null) const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.primary),
        ]))),
      if (divider) const Divider(height: 1, thickness: 1, color: AppColors.lightBorder),
    ]);

  Widget _amountRow(String label, String value, {bool total = false}) => Container(
    color: total ? const Color(0xFFEAF4FF) : null,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    child: Row(children: [
      Expanded(child: LocalizedUiText(label, style: TextStyle(fontFamily: 'Inter',
        fontSize: total ? 18 : 16, fontWeight: total ? FontWeight.w600 : FontWeight.w500,
        color: total ? AppColors.dark : AppColors.placeholder))),
      Expanded(child: Text(value, textAlign: TextAlign.right,
        style: TextStyle(fontFamily: 'Inter', fontSize: total ? 18 : 14,
          fontWeight: total ? FontWeight.w600 : FontWeight.w500, color: AppColors.dark))),
    ]),
  );

  Widget _footer() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(child: Sign2DigitalOutlinedButton(
          key: const Key('addendum-save-draft'), label: 'Save Draft', onPressed: _saveDraft,
          enabled: !_creating && !_loadingExisting && !_loadingVat, primaryOutline: true, compactLabel: true)),
        const SizedBox(width: 10),
        Expanded(child: Sign2DigitalOutlinedButton(
          key: const Key('addendum-review'), label: 'Preview', onPressed: _reviewAddendum,
          enabled: !_creating && !_loadingExisting && !_loadingVat, primaryOutline: true, compactLabel: true)),
      ]),
      const SizedBox(height: 10),
      Sign2DigitalPrimaryButton(key: const Key('addendum-create'),
        label: _editMode ? 'Save Addendum' : 'Create Addendum', labelWeight: FontWeight.w600,
        loading: _creating, enabled: !_loadingExisting && !_loadingVat, onPressed: _create),
    ]),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'Addendum',
        onBack: () => Navigator.of(context).maybePop()),
      Expanded(child: SingleChildScrollView(
        key: const Key('create-addendum-scroll'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        // Stretch to the available landscape/tablet width with the same
        // established 20px horizontal padding, no centered fixed-width panel.
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Sign2DigitalAiVoiceButton(onPressed: _voice),
              const SizedBox(height: 20),
              const LocalizedUiText('Link to Existing Documents', style: TextStyle(
                fontFamily: 'Inter', fontSize: 18,
                fontWeight: FontWeight.w600, color: AppColors.dark,
                letterSpacing: -0.3,
              )),
              const SizedBox(height: 10),
              if (_linked != null)
                Sign2DigitalQuoteSummaryCard(
                  key: const Key('addendum-linked-document'),
                  quoteNumber: _linked!.number,
                  titleOverride: _linked!.title,
                  projectName: _linked!.project,
                  linkedStyle: true,
                  onRemoveLink: () => setState(() => _linked = null),
                )
              else
                OutlinedButton.icon(
                  key: const Key('addendum-select-document'),
                  onPressed: _chooseDocument,
                  icon: const Icon(Icons.add),
                  label: const LocalizedUiText('Select an existing document'),
                ),
              const SizedBox(height: 22),
              Sign2DigitalQuoteShadowPanel(padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _sectionTitle('Addendum Details', _detailsExpanded,
                    () => setState(() => _detailsExpanded = !_detailsExpanded),
                    action: IconButton(key: const Key('addendum-edit-details'),
                      tooltip: AppStrings.of(context).tr('Edit Addendum Details'),
                      onPressed: _creating ? null : _editDetails, visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
                      icon: const Icon(Icons.edit_outlined, color: AppColors.primary, size: 18))),
                  if (_detailsExpanded) ...[
                    const Divider(height: 16, thickness: 1, color: AppColors.lightBorder),
                    _detailRow('Client', _linked?.customer ?? AppStrings.of(context).tr('Not Specified')),
                    _detailRow('Addendum Number', _number.text.isNotEmpty ? _number.text :
                      _nextNumber ?? AppStrings.of(context).tr('Not yet assigned'),
                      key: const Key('addendum-auto-number-label'),
                      provisional: _number.text.isEmpty && _nextNumber != null),
                    _detailRow('Date', _dateText(_effectiveDate), divider: false,
                      key: const Key('addendum-effective-date'), onTap: _chooseDate),
                  ],
                ])),
              const SizedBox(height: 20),
              Sign2DigitalQuoteShadowPanel(padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _sectionTitle('Work Items', _workExpanded,
                    () { FocusManager.instance.primaryFocus?.unfocus(); setState(() => _workExpanded = !_workExpanded); }),
                  if (!_workExpanded) Text('${_items.length} ${AppStrings.of(context).tr('Work Items')}',
                    style: const TextStyle(fontSize: 13, color: AppColors.secondaryText)),
                  Offstage(offstage: !_workExpanded, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Divider(height: 16, thickness: 1, color: AppColors.lightBorder),
                    if (_items.isEmpty) const LocalizedUiText('No work items yet. Add an item to continue.',
                      style: TextStyle(color: AppColors.placeholder)),
                    for (var i = 0; i < _items.length; i++) ...[
                      if (i > 0) const SizedBox(height: 20),
                      Sign2DigitalQuoteWorkItemCard(
                        key: ValueKey('${_items[i].id}-$_itemGeneration'),
                        item: _items[i], number: i + 1, currency: _currency,
                        onChanged: () { if (mounted) setState(() {}); },
                        remainingPhotoCount: 12 - _photos.length,
                        remainingPhotoBytes: 1500000 - _photos.fold<int>(0, (sum, encoded) => sum + base64Decode(encoded).length)),
                      Align(alignment: Alignment.centerRight, child: IconButton(
                        tooltip: AppStrings.of(context).tr('Delete'),
                        onPressed: _creating ? null : () => setState(() => _items.removeAt(i)),
                        icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.secondaryText))),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(height: 48, width: double.infinity, child: OutlinedButton.icon(
                      key: const Key('addendum-add-item'), onPressed: _creating ? null : _addItem,
                      icon: const Icon(Icons.add, size: 22, color: AppColors.primary),
                      label: const LocalizedUiText('Add Item', style: TextStyle(fontFamily: 'Inter',
                        fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.primary)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))))),
                  ])),
                ])),
              const SizedBox(height: 20),
              _amountRow('Subtotal', quoteMoney(_draft().subtotalMinor, _currency)),
              _amountRow(_vatBasisPoints < 0 ? 'VAT' : AppStrings.of(context).format(
                'VAT ({rate}%)', {'rate': quotePercentText(_vatBasisPoints)}), quoteMoney(_draft().vatMinor, _currency)),
              if (_vatBasisPoints < 0) TextButton(onPressed: _loadingVat ? null : _loadDefaults,
                child: LocalizedUiText(_loadingVat ? 'Loading...' : 'Set default VAT in App Settings')),
              KeyedSubtree(key: const Key('addendum-total'),
                child: _amountRow('Total', quoteMoney(_draft().totalMinor, _currency), total: true)),
            ],
          ),
      )),
      if (MediaQuery.viewInsetsOf(context).bottom == 0) _footer(),
    ])),
  );
}
