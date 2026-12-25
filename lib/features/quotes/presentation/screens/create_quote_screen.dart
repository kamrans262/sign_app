import '../../../support/presentation/widgets/support_ai_prompt_hint.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import 'dart:typed_data';
import '../../../../core/services/active_company_session.dart';
import '../../../company/presentation/widgets/missing_company_logo_upload.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../clients/data/client_repository.dart';
import '../../../clients/data/device_phone_contact_source.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/data/demo_client_repository.dart';
import '../../../clients/domain/client_profile.dart';
import '../../../clients/domain/client_draft.dart';
import '../../../clients/presentation/screens/add_client_screen.dart';

import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../jobs/presentation/widgets/ai_voice_flow_dialog.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_source_card.dart';
import '../../../jobs/services/voice_job_extraction_service.dart';
import '../../../jobs/services/voice_recorder_service.dart';
import '../../domain/quote_draft_input.dart';
import '../../domain/quote_preparation_service.dart';
import '../../services/openai_quote_preparation_service.dart';
import '../../services/remote_quote_preparation_service.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import 'quote_ai_processing_screen.dart';
import 'review_quote_screen.dart';
import '../../domain/quote_review_models.dart';
import '../../../profile/data/app_settings_repository.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../widgets/sign2digital_quote_input_method_card.dart';
import '../widgets/sign2digital_temporary_ai_key_dialog.dart';

typedef QuoteSourcePhoto = ({String path, Uint8List bytes});

/// New, frontend-only Create Quote entry screen. No fabricated AI draft.
/// The voice dialog is the SAME dialog that Create Job uses.
class CreateQuoteScreen extends StatefulWidget {
  const CreateQuoteScreen({
    super.key,
    this.clientId,
    this.jobId,
    this.companyId,
    this.clientName,
    this.clientEmail,
    this.clientPhone,
    this.clientAddress,
    this.voiceRecorderFactory,
    this.pickImage,
    this.onInputPrepared,
    this.quotePreparationService,
    this.returnToReview = false,
    this.embedded = false,
    this.onDraftReady,
    this.onLogoUploadingChanged,
    this.photoEstimateCurrency,
    this.photoOnly = false,
    this.initialPhoto,
  });

  final String? clientId;
  final String? jobId;
  final String? companyId;
  final String? clientName;
  final String? clientEmail;
  final String? clientPhone;
  final String? clientAddress;
  final VoiceRecorderService Function()? voiceRecorderFactory;
  final Future<XFile?> Function(ImageSource source)? pickImage;
  final ValueChanged<QuoteDraftInput>? onInputPrepared;
  final QuotePreparationService? quotePreparationService;
  final bool returnToReview;
  final bool embedded;
  final String? photoEstimateCurrency;
  /// Reuse the existing Photo AI flow for adding work to an open quotation.
  final bool photoOnly;
  final QuoteSourcePhoto? initialPhoto;
  final ValueChanged<QuoteReviewDraft>? onDraftReady;
  final ValueChanged<bool>? onLogoUploadingChanged;

  /// Shared source chooser used by the normal Photo AI card and Work Items.
  static Future<ImageSource?> choosePhotoSource(BuildContext context) {
    return showSign2DigitalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.primary,
              ),
              title: const LocalizedUiText('Take a Photo'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.primary,
              ),
              title: const LocalizedUiText('Choose from Gallery'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  static Future<QuoteSourcePhoto?> readSourcePhoto(ImageSource source, {
    Future<XFile?> Function(ImageSource source)? pickImage,
  }) async {
      final selected = pickImage == null
          ? await ImagePicker().pickImage(source: source, imageQuality: 85)
          : await pickImage!(source);
      if (selected == null) {
        return null;
      }
      final lowerName = selected.name.toLowerCase();
      if (!(lowerName.endsWith('.jpg') ||
          lowerName.endsWith('.jpeg') ||
          lowerName.endsWith('.png'))) {
        throw const FormatException('Choose a JPG or PNG image.');
      }
      final bytes = await selected.readAsBytes();
      if (bytes.isEmpty) {
        throw const FormatException('The selected image is empty.');
      }
      if (bytes.length > 15 * 1024 * 1024) {
        throw const FormatException('Select an image smaller than 15 MB.');
      }
    return (path: selected.path, bytes: bytes);
  }

  /// Production entry: choose a client before editing the existing quote.
  static Future<void> openReview(BuildContext context, {
    String? clientId, String? jobId, String? companyId,
    String? clientName, String? clientEmail, String? clientPhone, String? clientAddress,
    ClientRepository? repository,
    PhoneContactSource? contactSource,
  }) async {
    await Sign2DigitalNavigation.runOnce<void>(context, 'create-quote-entry', () async {
      final company = ActiveCompanySession.companyId;
      final remote = MobileAuthRepository.shared.isSignedIn;
      final repo = repository ?? (remote ? RemoteClientRepository.shared : DemoClientRepository());
      bool valid() => context.mounted && ActiveCompanySession.companyId == company;
      if (!valid() || !ActiveCompanySession.canWrite('quotes')) return;
      try {
        ClientProfile? selected;
        if (clientId == null || clientId!.isEmpty) {
          final clients = await repo.listClients();
          if (!valid()) return;
          final result = await Sign2DigitalSelectionSheet.showCustom<Object>(
            context: context, title: 'Select Client', icon: Icons.person_outline,
            subtitle: 'Choose the client for this quote',
            builder: (sheet) => ListView(shrinkWrap: true, children: [
              if (ActiveCompanySession.canWrite('clients'))
                ListTile(leading: const Icon(Icons.person_add_alt_1_outlined, color: AppColors.primary),
                  title: const LocalizedUiText('Create Client'),
                  onTap: () => Navigator.of(sheet).pop('create')),
              for (final client in clients)
                ListTile(title: Text(client.companyName), subtitle: Text(client.email),
                  onTap: () => Navigator.of(sheet).pop(client)),
              if (clients.isEmpty && !ActiveCompanySession.canWrite('clients'))
                const ListTile(title: LocalizedUiText('No clients available')),
            ]),
          );
          if (!valid() || result == null) return;
          if (result is ClientProfile) {
            selected = result;
          } else if (result == 'create' && ActiveCompanySession.canWrite('clients')) {
            selected = await Sign2DigitalNavigation.open<ClientProfile>(context, AddClientScreen(
              contactSource: contactSource,
              saveForQuote: (ClientDraft input) async {
                if (!valid() || !ActiveCompanySession.canWrite('clients')) {
                  throw const SignApiException('Company changed while saving client.');
                }
                final saved = await repo.createClient(input);
                if (!valid()) throw const SignApiException('Company changed while saving client.');
                return saved;
              },
            ));
          }
          if (!valid() || selected == null) return;
        }
        if (selected == null && clientId != null && clientId!.isNotEmpty &&
            ActiveCompanySession.canRead('clients')) {
          if (repo is RemoteClientRepository) {
            final id = int.tryParse(clientId!);
            if (id != null) selected = await repo.getClient(id);
          } else {
            final clients = await repo.listClients();
            for (final candidate in clients) {
              if (candidate.id == clientId) { selected = candidate; break; }
            }
          }
          if (!valid()) return;
        }
        final preferences = await DocumentPreferencesRepository.shared.load();
        if (!valid()) return;
        final vat = selected?.vatBasisPoints ?? preferences.vatBasisPoints;
        final now = DateTime.now();
        final draft = QuoteReviewDraft(
          id: 'quote-${now.microsecondsSinceEpoch}', date: now,
          companyId: companyId ?? company?.toString(),
          clientId: selected?.id ?? clientId, jobId: jobId,
          clientName: selected?.companyName ?? clientName ?? '',
          clientEmail: selected?.email ?? clientEmail ?? '',
          clientPhone: selected?.phone ?? clientPhone ?? '',
          billingAddress: selected?.address ?? clientAddress ?? '',
          currency: AppSettingsSession.current.value.currencyCode,
          vatBasisPoints: vat ?? 0,
          vatConfirmed: vat != null, validUntil: now.add(const Duration(days: 30)),
          terms: preferences.texts['quote_terms'] ?? AppStrings.of(context).tr('This quotation is valid until the stated date. Work begins upon acceptance and receipt of the agreed deposit, where applicable. Additional work requires customer approval and may incur extra charges. Estimated schedules may change due to unforeseen circumstances or material availability. Payment follows the agreed terms. Applicable taxes are shown in the quotation.'),
          items: [],
        );
        await Sign2DigitalNavigation.open<void>(context,
          ReviewQuoteScreen(initialDraft: draft, clientRepository: repo, allowAiCreation: true));
      } catch (_) {
        if (valid()) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).tr('Unable to load clients. Please try again.'))));
      }
    });
  }

  @override
  State<CreateQuoteScreen> createState() => _CreateQuoteScreenState();
}

class _CreateQuoteScreenState extends State<CreateQuoteScreen> {
  late QuoteInputMethod _method = widget.photoOnly
      ? QuoteInputMethod.handwrittenPhoto : QuoteInputMethod.voice;
  final TextEditingController _description = TextEditingController();
  final TextEditingController _photoContext = TextEditingController();
  bool get _photoEstimate => _method == QuoteInputMethod.handwrittenPhoto;
  String? _savedAudioPath;
  late String? _selectedImagePath = widget.initialPhoto?.path;
  late Uint8List? _selectedImageBytes = widget.initialPhoto?.bytes;
  bool _voiceDialogOpen = false;
  bool _pickingImage = false;
  bool _startingGeneration = false;
  bool _uploadingCompanyLogo = false;
  void _logoBusy(bool busy) {
    if (mounted) setState(() => _uploadingCompanyLogo = busy);
    widget.onLogoUploadingChanged?.call(busy);
  }
  QuoteDraftInput? _inlineInput;
  QuotePreparationService? _inlineService;

  @override
  void dispose() {
    _description.dispose();
    _photoContext.dispose();
    super.dispose();
  }

  void _message(String message) {
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  void _select(QuoteInputMethod method) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (method == QuoteInputMethod.handwrittenPhoto) {
      _choosePhoto();
      return;
    }
    setState(() => _method = method);
    // Open the recording popup; the microphone starts only after Play.
    if (method == QuoteInputMethod.voice) {
      _openVoice();
    }
  }

  Future<void> _openVoice() async {
    if (_voiceDialogOpen || !mounted) {
      return;
    }
    _voiceDialogOpen = true;
    var recordingSaved = false;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: const Color(0x80000000),
        useSafeArea: true,
        builder: (_) => AiVoiceFlowDialog(
          recorder:
              widget.voiceRecorderFactory?.call() ??
              LocalVoiceRecorderService(),
          // The shared recorder never passes quote input to job AI.
          // Quote extraction starts after recording in Create Quote.
          extraction: OpenAiVoiceJobExtractionService(),
          recordingTitle: 'Record Quote Details',
          autoStart: false,
          onQuoteAudioSaved: (path) {
            recordingSaved = true;
            if (mounted) {
              setState(() => _savedAudioPath = path);
            }
          },
        ),
      );
    } finally {
      _voiceDialogOpen = false;
    }
    // A completed voice recording immediately continues to real quote AI.
    if (mounted && recordingSaved) {
      await _generate();
    }
  }

  Future<void> _choosePhoto() async {
    if (_pickingImage || !mounted) return;
    _pickingImage = true;
    try {
      final company = ActiveCompanySession.companyId;
      final selected = await CreateQuoteScreen.readSourcePhoto(ImageSource.camera, pickImage: widget.pickImage);
      if (selected == null || !mounted || company != ActiveCompanySession.companyId) return;
      setState(() {
        _method = QuoteInputMethod.handwrittenPhoto;
        _selectedImagePath = selected.path;
        _selectedImageBytes = selected.bytes;
      });
      await _generate();
    } on FormatException catch (error) {
      _message(error.message);
    } catch (_) {
      _message('Unable to select photo. Please try again.');
    } finally {
      _pickingImage = false;
    }
  }

  /// Runtime-only developer key. Never save it in preferences, assets or logs.
  Future<String?> _requestTemporaryApiKey() =>
      Sign2DigitalTemporaryAiKeyDialog.request(context);

  void _createManual() {
    if (_uploadingCompanyLogo) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final draft = QuoteReviewDraft(
      id: 'quote-${now.microsecondsSinceEpoch}', date: now,
      clientId: widget.clientId, jobId: widget.jobId, companyId: widget.companyId,
      clientName: widget.clientName ?? '', clientEmail: widget.clientEmail ?? '',
      clientPhone: widget.clientPhone ?? '', billingAddress: widget.clientAddress ?? '',
      currency: AppSettingsSession.current.value.currencyCode,
      vatConfirmed: false,
      validUntil: now.add(const Duration(days: 30)),
      terms: AppStrings.of(context).tr('This quotation is valid until the stated date. Work begins upon acceptance and receipt of the agreed deposit, where applicable. Additional work requires customer approval and may incur extra charges. Estimated schedules may change due to unforeseen circumstances or material availability. Payment follows the agreed terms. Applicable taxes are shown in the quotation.'),
      items: [],
    );
    Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
      builder: (_) => ReviewQuoteScreen(initialDraft: draft),
    ));
  }

  Future<void> _generate() async {
    if (_startingGeneration || _inlineInput != null || _uploadingCompanyLogo) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (_method == QuoteInputMethod.voice && _savedAudioPath == null) {
      await _openVoice();
      return;
    }
    if (_method == QuoteInputMethod.handwrittenPhoto &&
        _selectedImagePath == null) {
      _message('Upload an image to generate a quote.');
      return;
    }
    if (_method == QuoteInputMethod.text && _description.text.trim().isEmpty) {
      _message('Enter your quote instructions before generating a draft.');
      return;
    }
    final prepared = QuoteDraftInput(
      method: _method,
      createdAt: DateTime.now(),
      clientId: widget.clientId,
      jobId: widget.jobId,
      companyId: widget.companyId,
      clientName: widget.clientName,
      clientEmail: widget.clientEmail,
      clientPhone: widget.clientPhone,
      clientAddress: widget.clientAddress,
      description: _method == QuoteInputMethod.text
          ? _description.text.trim()
          : null,
      audioPath: _method == QuoteInputMethod.voice ? _savedAudioPath : null,
      photoEstimate: _photoEstimate,
      photoCurrency: _photoEstimate
          ? (widget.photoEstimateCurrency ?? AppSettingsSession.current.value.currencyCode)
          : null,
      clarification: _photoEstimate && _photoContext.text.trim().isNotEmpty
          ? _photoContext.text.trim() : null,
      photoPath: _method == QuoteInputMethod.handwrittenPhoto
          ? _selectedImagePath
          : null,
    );
    if (widget.onInputPrepared != null) {
      widget.onInputPrepared!(prepared);
      return;
    }
    _startingGeneration = true;
    try {
    QuotePreparationService service;
    if (widget.quotePreparationService != null) {
      service = widget.quotePreparationService!;
    } else if (MobileAuthRepository.shared.isSignedIn) {
      // Real sessions use the server-only OpenAI key; no key dialog in Flutter.
      service = RemoteQuotePreparationService();
    } else {
      if (_photoEstimate) {
        _message('Sign in to use Photo AI.');
        return;
      }
      final key = await _requestTemporaryApiKey();
      if (!mounted || key == null) {
        return;
      }
      service = OpenAiQuotePreparationService(temporaryApiKey: key);
    }
    if (!mounted) {
      return;
    }
    if (widget.embedded) {
      setState(() { _inlineInput = prepared; _inlineService = service; });
      return;
    }
    final result = await Sign2DigitalNavigation.push<QuoteReviewDraft>(context,
      MaterialPageRoute<QuoteReviewDraft>(
        builder: (_) => QuoteAiProcessingScreen(
          input: prepared, service: service, returnDraft: widget.returnToReview,
          directPhoto: prepared.photoEstimate, sourcePhotoBytes: prepared.photoEstimate ? _selectedImageBytes : null,
        ),
      ),
    );
    if (widget.returnToReview && result != null && mounted) Navigator.of(context).pop(result);
    } finally { _startingGeneration = false; }
  }

  Widget _generateButton() => Stack(
                alignment: Alignment.center,
                children: [
                  Sign2DigitalPrimaryButton(
                    key: const Key('quote-generate-draft'),
                    label: '',
                    enabled: !_uploadingCompanyLogo,
                    onPressed: _generate,
                  ),
                  IgnorePointer(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SvgPicture.asset(
                          'assets/icons/stars.svg',
                          width: 22,
                          height: 22,
                          colorFilter: const ColorFilter.mode(
                            AppColors.white,
                            BlendMode.srcIn,
                          ),
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(
                                Icons.auto_awesome,
                                color: AppColors.white,
                                size: 22,
                              ),
                        ),
                        const SizedBox(width: 10),
                        LocalizedUiText(
                          'Generate Draft',
                          style: AppTextStyles.primaryButton.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              );

  Widget _inputContent() => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!widget.photoOnly)
                          MissingCompanyLogoUpload(documentCompanyId: widget.companyId,
                            onUploadingChanged: _logoBusy),
                        if (!widget.photoOnly) ...[
                        Sign2DigitalQuoteInputMethodCard(
                          key: const Key('quote-method-voice'),
                          label: 'Voice',
                          description: 'Describe your project out loud and let AI do the rest',
                          iconAsset: 'assets/icons/microphone.svg',
                          fallbackIcon: Icons.mic_none_outlined,
                          selected: _method == QuoteInputMethod.voice,
                          onTap: () => _select(QuoteInputMethod.voice),
                        ),
                        if (_method == QuoteInputMethod.voice &&
                            _savedAudioPath != null) ...[
                          const SizedBox(height: 14),
                          const LocalizedUiText(
                            'Voice recording saved locally',
                            style: AppTextStyles.fieldHint,
                          ),
                        ],
                        const SizedBox(height: 20),
                        Sign2DigitalQuoteInputMethodCard(
                          key: const Key('quote-method-text'),
                          label: 'Text',
                          description:
                              'Type or paste your project details manually',
                          iconAsset: 'assets/icons/description.svg',
                          fallbackIcon: Icons.description_outlined,
                          selected: _method == QuoteInputMethod.text,
                          onTap: () => _select(QuoteInputMethod.text),
                        ),
                        const SizedBox(height: 20),
                        if (_method == QuoteInputMethod.text) ...[
                          const LocalizedUiText(
                            'Enter Prompt here',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                              color: AppColors.dark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            constraints: const BoxConstraints(minHeight: 150),
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: AppColors.placeholder.withAlpha(26),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: TextField(
                              key: const Key('quote-text-input'),
                              controller: _description,
                              minLines: 4,
                              maxLines: null,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              scrollPadding: const EdgeInsets.all(90),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                isCollapsed: true,
                                hintText: AppStrings.of(context).tr('Type or paste your project details manually'),
                                hintStyle: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 14,
                                  color: AppColors.placeholder,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                color: AppColors.dark,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        ],
                        if (_method == QuoteInputMethod.text) const SizedBox(height: 20),
                        ],
                        Sign2DigitalQuoteInputMethodCard(
                          key: const Key('quote-method-photo'),
                          label: 'Photo AI',
                          description: 'Capture work, parts, notes or sketches to generate a quotation',
                          iconAsset: 'assets/icons/camera-outlined.svg',
                          fallbackIcon: Icons.photo_camera_outlined,
                          selected: _photoEstimate,
                          onTap: () => _select(QuoteInputMethod.handwrittenPhoto),
                        ),
                        const SizedBox(height: 20),
                        if (_method == QuoteInputMethod.handwrittenPhoto) ...[
                          Sign2DigitalPhotoSourceCard(
                            key: const Key('quote-photo-upload'),
                            title: _selectedImageBytes == null
                                ? 'Upload Image' : 'Change Image',
                            description: 'Take a photo or choose an image from your gallery',
                            iconAsset: 'assets/icons/camera-outlined.svg',
                            onTap: _choosePhoto,
                          ),
                        ],
                        if (_method == QuoteInputMethod.handwrittenPhoto &&
                            _selectedImageBytes != null) ...[
                          const SizedBox(height: 20),
                          Stack(
                            alignment: Alignment.topRight,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(
                                  _selectedImageBytes!,
                                  width: double.infinity,
                                  height: 180,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) =>
                                      const SizedBox(
                                        height: 180,
                                        child: Center(
                                          child: LocalizedUiText(
                                            'Unable to preview this image',
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                              IconButton.filled(
                                key: const Key('quote-remove-photo'),
                                tooltip: AppStrings.of(context).tr('Remove photo'),
                                onPressed: () => setState(() {
                                  _selectedImageBytes = null;
                                  _selectedImagePath = null;
                                }),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ],
                        if (_photoEstimate) ...[
                          const SizedBox(height: 14),
                          const LocalizedUiText('Written prices are retained. Suggested CHF prices are indicative.',
                            style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.dark)),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: AppColors.placeholder.withAlpha(26),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: TextField(
                              key: const Key('quote-photo-context'),
                              controller: _photoContext,
                              minLines: 2, maxLines: 4, maxLength: 4000,
                              decoration: InputDecoration(border: InputBorder.none,
                                hintText: AppStrings.of(context).tr('Optional: location, work needed, model or measurements')),
                              style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.dark),
                            ),
                          ),
                        ],
                        if (_method == QuoteInputMethod.handwrittenPhoto) const SizedBox(height: 20),
                        if (!widget.returnToReview && !widget.photoOnly) Sign2DigitalQuoteInputMethodCard(
                          key: const Key('quote-method-manual'),
                          label: 'Create Quote Manually',
                          description: 'Enter work items and pricing without AI',
                          iconAsset: 'assets/icons/description.svg',
                          fallbackIcon: Icons.description_outlined,
                          selected: false, onTap: _createManual,
                        ),
                        const SizedBox(height: 20),
                      ],
                    );

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: SingleChildScrollView(
          key: ValueKey(_inlineInput == null ? 'quote-inline-input-scroll' : 'quote-inline-processing-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 12),
          child: _inlineInput == null ? _inputContent() :
            QuoteAiProcessingScreen(input: _inlineInput, service: _inlineService,
              embedded: true, returnDraft: true, onDraftReady: widget.onDraftReady,
               directPhoto: _inlineInput?.photoEstimate ?? false,
               sourcePhotoBytes: (_inlineInput?.photoEstimate ?? false) ? _selectedImageBytes : null),
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 24),
          child: _inlineInput == null ? _generateButton() :
            TextButton(onPressed: () => setState(() {
              _inlineInput = null; _inlineService = null;
            }), child: const LocalizedUiText('Back')),
        ),
      ]);
    }
    return Scaffold(
      backgroundColor: AppColors.white,
      // This action remains usable on short screens and above the keyboard.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: _generateButton(),
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Sign2DigitalHeader(
              translateTitle: true, title: widget.photoOnly ? 'Photo AI' : 'Create Quote',
              onBack: () { if (!_uploadingCompanyLogo) Navigator.of(context).maybePop(); },
              trailing: const SupportAiPromptHint(module: 'quotes'),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: const Key('create-quote-scroll'),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: _inputContent(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
