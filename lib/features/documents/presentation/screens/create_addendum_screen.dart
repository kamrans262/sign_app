import 'dart:async';
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_item_field.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_source_card.dart';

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
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../jobs/presentation/widgets/ai_voice_flow_dialog.dart';
import '../../../jobs/services/voice_job_extraction_service.dart';
import '../../../jobs/services/voice_recorder_service.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_summary_card.dart';
import '../../../quotes/domain/quote_review_models.dart' show quoteMoney;
import '../../data/demo_document_repository.dart';
import '../../data/remote_addendum_repository.dart';
import '../../data/remote_document_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../domain/addendum_draft.dart';
import '../../domain/addendum_signature_request.dart';
import '../../domain/document_record.dart';
import '../../services/addendum_voice_extraction_service.dart';
import 'document_details_screen.dart';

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
  final _additionalWork = TextEditingController();
  final _quantity = TextEditingController();
  final _unitPrice = TextEditingController();
  final _vat = TextEditingController(text: '0');
  late final DocumentRepository _repository;
  late final String _id;
  DocumentRecord? _linked;
  DateTime? _effectiveDate;
  PlatformFile? _logo;
  List<String> _photos = [];
  bool _pickingPhotos = false;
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
    _additionalWork.text = existing?.additionalWork ?? '';
    _quantity.text = existing?.quantity ?? '';
    _unitPrice.text = existing?.unitPrice ?? '';
    _vat.text = existing == null
        ? '0' : (existing.vatBasisPoints / 100).toStringAsFixed(2);
    _effectiveDate = existing?.effectiveDate;
    _logo = existing?.logo;
    _photos = List.of(existing?.photos ?? const <String>[]);
    _linked = widget.linkedDocument;
    if ((existing?.linkedDocumentId ?? '').isNotEmpty &&
        existing!.linkedDocumentId != _linked?.id) {
      _restoreLink(existing.linkedDocumentId!);
    }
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
        _additionalWork.text = remote.additionalWork;
        _quantity.text = remote.quantity;
        _unitPrice.text = remote.unitPrice;
        _vat.text = (remote.vatBasisPoints / 100).toStringAsFixed(2);
        _effectiveDate = remote.effectiveDate;
        _photos = List.of(remote.photos);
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

  AddendumDraft _draft() => AddendumDraft(
    id: _serverDraft?.id ?? _id, number: _number.text.trim(),
    serverId: _serverDraft?.serverId,
    serverRevision: _serverDraft?.serverRevision,
    serverStatus: _serverDraft?.serverStatus ?? 'draft',
    currency: _serverDraft?.currency ?? _linked?.quote?.currency ?? 'CHF',
    quoteServerId: _serverDraft?.quoteServerId,
    title: _title.text.trim(), description: _description.text.trim(),
    effectiveDate: _effectiveDate,
    linkedDocumentId: _linked?.id, logo: _logo,
    photos: List<String>.unmodifiable(_photos),
    additionalWork: _additionalWork.text.trim(),
    quantity: _quantity.text.trim(),
    unitPrice: _unitPrice.text.trim(),
    vatBasisPoints: _vatBasisPoints,
    linkedDocumentNumber: _linked?.number,
    linkedJobId: _linked?.jobId ?? _linked?.quote?.jobId,
    linkedClientId: _serverDraft?.linkedClientId ??
        _linked?.quote?.clientId,
  );

  int get _vatBasisPoints {
    final raw = double.tryParse(_vat.text.trim());
    if (raw == null || !raw.isFinite || raw < 0 || raw > 100 ||
        (raw * 100 - (raw * 100).round()).abs() > 0.00001) {
      return -1;
    }
    return (raw * 100).round();
  }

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
          if (draft.hasPricedWork) ...[
            const SizedBox(height: 10),
            Text('Additional work: ${draft.additionalWork}'),
            Text('Quantity: ${draft.quantity}'),
            Text('Unit price: ${draft.unitPrice} ${draft.currency}'),
          ],
          const SizedBox(height: 10),
          Text('Subtotal: ${quoteMoney(draft.subtotalMinor, draft.currency)}'),
          Text('VAT (${(draft.vatBasisPoints / 100).toStringAsFixed(2)}%): '
            '${quoteMoney(draft.vatMinor, draft.currency)}'),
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
    _additionalWork.dispose();
    _quantity.dispose();
    _unitPrice.dispose();
    _vat.dispose();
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
                    title: Text(doc.title),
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
    if (picked != null && mounted) setState(() => _effectiveDate = picked);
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
      if (_title.text.trim().isEmpty && result.title != null) {
        _title.text = result.title!; applied++;
      }
      if (_description.text.trim().isEmpty && result.description != null) {
        _description.text = result.description!; applied++;
      }
      if (_additionalWork.text.trim().isEmpty &&
          result.additionalWork != null) {
        _additionalWork.text = result.additionalWork!; applied++;
      }
      if (_quantity.text.trim().isEmpty && result.quantity != null &&
          RegExp(r'^[1-9][0-9]{0,5}$').hasMatch(result.quantity!) &&
          int.parse(result.quantity!) <= 100000) {
        _quantity.text = result.quantity!; applied++;
      }
      if (_unitPrice.text.trim().isEmpty && result.unitPrice != null &&
          RegExp(r'^\d{1,10}(\.\d{1,2})?$')
              .hasMatch(result.unitPrice!)) {
        _unitPrice.text = result.unitPrice!; applied++;
      }
      if (_vat.text.trim() == '0' && result.vatPercent != null) {
        final bps = double.tryParse(result.vatPercent!);
        if (bps != null && bps.isFinite && bps >= 0 && bps <= 100 &&
            (bps * 100 - (bps * 100).round()).abs() < .00001) {
          _vat.text = result.vatPercent!; applied++;
        }
      }
      if (_effectiveDate == null && result.effectiveDate != null) {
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
    if (_creating || _loadingExisting) return;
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
    if (_creating || _loadingExisting) return;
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
        _notice(_editMode
            ? 'Addendum saved to your company. Review before approving.'
            : 'Addendum draft saved to the company; review before approving.');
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

  Future<void> _pickPhotos({required bool camera}) async {
    if (_pickingPhotos || _creating || _loadingExisting) return;
    if (_photos.length >= 12) {
      _notice('An addendum supports up to 12 photos and 1.5 MB of images.');
      return;
    }
    setState(() => _pickingPhotos = true);
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (camera) {
        final photo = await picker.pickImage(source: ImageSource.camera,
          maxWidth: 900, maxHeight: 900, imageQuality: 55);
        files = photo == null ? [] : [photo];
      } else {
        files = await picker.pickMultiImage(maxWidth: 900, maxHeight: 900, imageQuality: 55);
      }
      if (!mounted) return;
      final added = <String>[];
      var bytesTotal = _photos.fold<int>(0, (sum, photo) => sum + base64Decode(photo).length);
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        final jpeg = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
        final png = bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71;
        if ((!jpeg && !png) || bytes.length > 256000) {
          _notice('Use JPEG or PNG photos under 250 KB.');
          continue;
        }
        if (_photos.length + added.length >= 12 || bytesTotal + bytes.length > 1500000) {
          _notice('An addendum supports up to 12 photos and 1.5 MB of images.');
          break;
        }
        added.add(base64Encode(bytes));
        bytesTotal += bytes.length;
      }
      if (mounted) setState(() => _photos.addAll(added));
    } catch (_) {
      _notice(camera ? 'Unable to open the camera. Check camera permission.' : 'Unable to select images. Please try again.');
    } finally {
      if (mounted) setState(() => _pickingPhotos = false);
    }
  }

  Future<void> _viewPhoto(int index) async {
    final photo = _photos[index];
    final remove = await showDialog<bool>(context: context, builder: (dialog) =>
      Sign2DigitalFormDialog(title: const LocalizedUiText('Attached Photos'),
        content: InteractiveViewer(child: Image.memory(base64Decode(photo))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const LocalizedUiText('Delete photo')),
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Close')),
        ]));
    if (mounted && remove == true && index < _photos.length && _photos[index] == photo) {
      setState(() => _photos.removeAt(index));
    }
  }

  Widget _sectionTitle(String title, bool expanded, VoidCallback toggle) => InkWell(
    onTap: toggle, borderRadius: BorderRadius.circular(10),
    child: Row(children: [
      Expanded(child: LocalizedUiText(title, style: const TextStyle(
        fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark))),
      Icon(expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
        size: 24, color: AppColors.secondaryText),
    ]),
  );

  Widget _textField(String label, TextEditingController controller, {int lines = 1}) =>
    TextFormField(controller: controller, minLines: lines, maxLines: null,
      style: TextStyle(fontFamily: 'Inter', fontSize: lines == 1 ? 16 : 14,
        fontWeight: lines == 1 ? FontWeight.w600 : FontWeight.w500, color: AppColors.dark),
      decoration: InputDecoration(hintText: AppStrings.of(context).tr(label),
        isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 6),
        border: InputBorder.none, enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none));

  Widget _priceField(String label, TextEditingController controller) =>
    Sign2DigitalQuoteItemField(label: AppStrings.of(context).tr(label),
      value: controller.text, controller: controller, onChanged: (_) {},
      numeric: true, hint: '0');

  Widget _photoControls() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (var start = 0; start < _photos.length; start += 3) ...[
      Row(children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: start + i < _photos.length
            ? InkWell(onTap: () => _viewPhoto(start + i),
              child: ClipRRect(borderRadius: BorderRadius.circular(10),
                child: Image.memory(base64Decode(_photos[start + i]), height: 80, fit: BoxFit.contain)))
            : const SizedBox.shrink()),
        ],
      ]),
      const SizedBox(height: 10),
    ],
    IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: Sign2DigitalPhotoSourceCard(key: const Key('addendum-photo-upload'),
        title: 'Upload', description: 'Choose existing photos', iconAsset: 'assets/icons/cloud-upload-outlined.svg',
        decoration: Sign2DigitalQuoteShadowPanel.decoration,
        enabled: !_pickingPhotos && !_creating, onTap: () => _pickPhotos(camera: false))),
      const SizedBox(width: 16),
      Expanded(child: Sign2DigitalPhotoSourceCard(key: const Key('addendum-photo-camera'),
        title: 'Camera', description: 'Take a photo', iconAsset: 'assets/icons/camera-outlined.svg',
        decoration: Sign2DigitalQuoteShadowPanel.decoration,
        enabled: !_pickingPhotos && !_creating, onTap: () => _pickPhotos(camera: true))),
    ])),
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
          enabled: !_creating && !_loadingExisting && !_pickingPhotos, primaryOutline: true, compactLabel: true)),
        const SizedBox(width: 10),
        Expanded(child: Sign2DigitalOutlinedButton(
          key: const Key('addendum-review'), label: 'View Draft', onPressed: _reviewAddendum,
          enabled: !_creating && !_loadingExisting && !_pickingPhotos, primaryOutline: true, compactLabel: true)),
      ]),
      const SizedBox(height: 10),
      Sign2DigitalPrimaryButton(key: const Key('addendum-create'),
        label: _editMode ? 'Save Addendum' : 'Create Addendum', labelWeight: FontWeight.w600,
        loading: _creating, enabled: !_loadingExisting && !_pickingPhotos, onPressed: _create),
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
                    () => setState(() => _detailsExpanded = !_detailsExpanded)),
                  Offstage(offstage: !_detailsExpanded, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Divider(height: 24, color: AppColors.lightBorder),
                  Text(_number.text.trim().isEmpty
                    ? AppStrings.of(context).tr('Addendum Number: Assigned automatically on save')
                    : '${AppStrings.of(context).tr('Addendum Number')}: ${_number.text}',
                    key: const Key('addendum-auto-number-label'),
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.secondaryText)),
                  const SizedBox(height: 16),
                  _textField('Title', _title),
                  const SizedBox(height: 14),
                  _textField('Description', _description, lines: 2),
                  const SizedBox(height: 16),
                  Sign2DigitalSelectionField(
                    key: const Key('addendum-effective-date'),
                    label: 'Effective Dates', iconAsset: 'assets/icons/calendar-outlined.svg',
                    hintText: 'Select effective date',
                    value: _effectiveDate == null ? null : _dateText(_effectiveDate), onTap: _chooseDate),
                  ])),
                ])),
              const SizedBox(height: 20),
              Sign2DigitalQuoteShadowPanel(padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _sectionTitle('Work Items', _workExpanded,
                    () => setState(() => _workExpanded = !_workExpanded)),
                  Offstage(offstage: !_workExpanded, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Divider(height: 24, color: AppColors.lightBorder),
                  _textField('Additional work (optional)', _additionalWork),
                  const SizedBox(height: 15),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _priceField('Quantity', _quantity)),
                    const SizedBox(width: 10),
                    Expanded(child: _priceField('Unit Price', _unitPrice)),
                  ]),
                  const SizedBox(height: 15),
                  _priceField('VAT (%)', _vat),
                  const SizedBox(height: 20),
                  _photoControls(),
                  ])),
                ])),
              const SizedBox(height: 20),
              ListenableBuilder(listenable: Listenable.merge([_additionalWork, _quantity, _unitPrice, _vat]),
                builder: (context, child) {
                  final draft = _draft();
                  return Column(children: [
                    _amountRow('Subtotal', quoteMoney(draft.subtotalMinor, draft.currency)),
                    _amountRow('VAT', quoteMoney(draft.vatMinor, draft.currency)),
                    KeyedSubtree(key: const Key('addendum-total'),
                      child: _amountRow('Total', quoteMoney(draft.totalMinor, draft.currency), total: true)),
                  ]);
                }),
            ],
          ),
      )),
      if (MediaQuery.viewInsetsOf(context).bottom == 0) _footer(),
    ])),
  );
}
