import '../../../support/presentation/widgets/support_ai_prompt_hint.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_approved_confirmation.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../../core/widgets/sign2digital_modal_guard.dart';
import '../../../../core/services/sign_api_client.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_ai_voice_button.dart';
import '../../../../core/widgets/sign2digital_bottom_navigation_bar.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../../core/widgets/sign2digital_outlined_container.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../jobs/data/local_job_photo_source.dart';
import '../../../jobs/data/mock_jobs.dart';
import '../../../jobs/data/remote_job_repository.dart';
import '../../../jobs/data/demo_created_job_repository.dart';
import '../../../jobs/domain/create_job_draft.dart';
import '../../../jobs/presentation/screens/create_job_screen.dart';
import '../../../clients/data/client_repository.dart';
import '../../../clients/data/demo_client_repository.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/domain/client_draft.dart';
import '../../../clients/domain/client_profile.dart';
import '../../../clients/presentation/screens/add_client_screen.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../jobs/domain/job_model.dart';
import '../../../jobs/presentation/widgets/ai_voice_flow_dialog.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_preview.dart';
import '../../../jobs/services/voice_job_extraction_service.dart';
import '../../../jobs/services/voice_recorder_service.dart';
import '../../domain/expense_record.dart';
import '../../services/expense_voice_extraction_service.dart';
import '../../services/remote_expense_voice_extraction_service.dart';
import '../widgets/sign2digital_expense_upload_tile.dart';

enum _ExpenseJobChoice { noJob }
enum _ExpenseCreateChoice { client, job }

class _ExpenseClient {
  const _ExpenseClient(this.id, this.name);
  factory _ExpenseClient.fromJob(JobModel job) => _ExpenseClient(
      job.clientId, job.clientName.trim().isEmpty ? job.clientId : job.clientName);
  final String id;
  final String name;
}

/// Full Create Expense page; returns a validated local record for the caller
/// to save via its injected ExpenseRepository.
class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({super.key, this.initialJob, this.photoSource,
    this.voiceRecorderFactory, this.voiceExtractionService,
    this.requestTemporaryApiKey, this.selectedNavigationIndex = 4,
    this.onNavigationSelected, this.initialExpense, this.latestJobLoader,
    this.jobListLoader, this.clientRepository, this.jobCreator});
  final JobModel? initialJob;
  final Future<JobModel?> Function()? latestJobLoader;
  final Future<List<JobModel>> Function()? jobListLoader;
  final ClientRepository? clientRepository;
  final Future<JobModel> Function(CreateJobDraft)? jobCreator;
  final ExpenseRecord? initialExpense;
  final JobPhotoSource? photoSource;
  final VoiceRecorderService Function()? voiceRecorderFactory;
  final ExpenseVoiceExtractionService? voiceExtractionService;
  final Future<String?> Function(BuildContext)? requestTemporaryApiKey;
  final int selectedNavigationIndex;
  final ValueChanged<int>? onNavigationSelected;
  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _supplier = TextEditingController();
  final _customCategory = TextEditingController();
  final _tagInput = TextEditingController();
  JobModel? _job;
  JobModel? _baselineJob;
  _ExpenseClient? _client;
  List<JobModel>? _cachedAssignmentJobs;
  late final ClientRepository _clientRepository;
  final DemoCreatedJobRepository _demoCreatedJobs = DemoCreatedJobRepository();
  ClientProfile? _clientProfile;
  int? _cachedJobsCompany;
  bool _assignmentPickerOpen = false;
  bool _defaultJobLoading = false;
  bool _jobChoiceMade = false;
  ExpenseCategory? _category;
  DateTime? _date;
  late final DateTime _initialDate;
  bool _dateExplicitlySelected = false;
  final _photos = <LocalJobPhotoSelection>[];
  final _tags = <String>[];
  bool _busy = false;
  bool _voiceOpen = false;
  bool _allowPop = false;
  String? _error;
  String? _voiceJobSuggestion;

  @override
  void initState() {
    super.initState();
    _clientRepository = widget.clientRepository ??
        (MobileAuthRepository.shared.isSignedIn
            ? RemoteClientRepository.shared : DemoClientRepository());
    final existing = widget.initialExpense;
    _initialDate = existing?.date ?? DateUtils.dateOnly(DateTime.now());
    _date = _initialDate;
    _dateExplicitlySelected = existing != null;
    _job = widget.initialJob;
    _baselineJob = _job;
    if (existing == null && _job == null) {
      if (widget.latestJobLoader == null &&
          ActiveCompanySession.companyId == null &&
          !MobileAuthRepository.shared.isSignedIn) {
        // Demo jobs are already displayed in their default list order.
        _job = MockJobsData.jobs.where((job) =>
            job.category != JobCategory.archived).firstOrNull;
        _baselineJob = _job;
      } else {
        _defaultJobLoading = true;
        _loadDefaultJob();
      }
    }
    if (existing != null) {
      for (final job in MockJobsData.jobs) {
        if (job.id == existing.jobId) { _job = job; break; }
      }
      _category = existing.category;
      _customCategory.text = existing.customCategory;
      _date = existing.date;
      _amount.text = existing.amount.toStringAsFixed(2);
      _description.text = existing.description;
      _supplier.text = existing.supplier;
      _photos.addAll(existing.photos);
      _tags.addAll(existing.tags);
    }
    if (_job != null) _client = _ExpenseClient.fromJob(_job!);
    _amount.addListener(_refresh);
    _description.addListener(_refresh);
    _supplier.addListener(_refresh);
    _customCategory.addListener(_refresh);
    _tagInput.addListener(_refresh);
  }
  Future<void> _loadDefaultJob() async {
    JobModel? latest;
    try {
      latest = await (widget.latestJobLoader?.call() ??
          RemoteJobRepository.shared.latestAssignableJob());
    } catch (_) {
      // Loading a default is best-effort; a general expense remains valid.
    }
    if (!mounted) return;
    setState(() {
      _defaultJobLoading = false;
      if (!_jobChoiceMade && latest?.category != JobCategory.archived) {
        _job = latest;
        _baselineJob = latest;
        _client = latest == null ? null : _ExpenseClient.fromJob(latest);
      }
    });
  }

  void _refresh() { if (mounted) setState(() {}); }
  @override
  void dispose() {
    _amount.dispose(); _description.dispose(); _supplier.dispose();
    _customCategory.dispose(); _tagInput.dispose();
    super.dispose();
  }

  bool get _dirty {
    final original = widget.initialExpense;
    if (original != null) {
      return (_job?.id ?? original.jobId) != original.jobId ||
          _category != original.category ||
          _customCategory.text.trim() != original.customCategory ||
          _date != original.date ||
          _amount.text.trim() != original.amount.toStringAsFixed(2) ||
          _description.text != original.description ||
          _supplier.text != original.supplier ||
          _photos.length != original.photos.length ||
          _tags.join('|') != original.tags.join('|') ||
          _tagInput.text.trim().isNotEmpty;
    }
    return _job?.id != _baselineJob?.id ||
        _client?.id != _baselineJob?.clientId ||
        _category != null || _customCategory.text.isNotEmpty ||
        _date != _initialDate || _amount.text.isNotEmpty ||
        _description.text.isNotEmpty || _supplier.text.isNotEmpty ||
        _photos.isNotEmpty || _tags.isNotEmpty ||
        _tagInput.text.isNotEmpty;
  }

  void _notice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    return await showDialog<bool>(context: context, builder: (dialog) => Sign2DigitalApprovedConfirmation(
      title: const LocalizedUiText('Discard expense?'),
      content: const LocalizedUiText('Your unsaved expense information will be lost.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(false),
          child: const LocalizedUiText('Keep editing')),
        TextButton(key: const Key('expense-discard-confirm'),
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const LocalizedUiText('Discard')),
      ],
    )) ?? false;
  }

  Future<void> _cancel() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (await _confirmDiscard() && mounted) {
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<List<JobModel>> _assignmentJobs() async {
    final company = ActiveCompanySession.companyId;
    if (_cachedAssignmentJobs != null && _cachedJobsCompany == company) {
      return _cachedAssignmentJobs!;
    }
    final jobs = await (widget.jobListLoader?.call() ??
        (company == null && !MobileAuthRepository.shared.isSignedIn
            ? Future.value(MockJobsData.jobs)
            : RemoteJobRepository.shared.listJobs()));
    if (ActiveCompanySession.companyId != company) {
      throw StateError('Company changed while loading jobs.');
    }
    final eligible = [..._demoCreatedJobs.jobs, ...jobs]
        .where((job) => job.category != JobCategory.archived)
        .toList(growable: false);
    _cachedAssignmentJobs = eligible;
    _cachedJobsCompany = company;
    return eligible;
  }

  Future<void> _chooseClient() => _chooseAssignment(clientPicker: true);
  Future<void> _chooseJob() => _chooseAssignment(clientPicker: false);

  bool _sameCompany(int? company) =>
      mounted && ActiveCompanySession.companyId == company;

  Future<ClientProfile?> _profileForSelectedClient() async {
    if (_client == null) return null;
    if (_clientProfile?.id == _client!.id) return _clientProfile;
    final clients = await _clientRepository.listClients();
    for (final client in clients) {
      if (client.id == _client!.id) return client;
    }
    return null;
  }

  Future<void> _createClient() async {
    if (!ActiveCompanySession.canWrite('clients')) return;
    final company = ActiveCompanySession.companyId;
    final saved = await showSign2DigitalBottomSheet<ClientProfile>(
      context: context, allowExpandedHeight: true,
      isScrollControlled: true, isDismissible: false, enableDrag: false,
      builder: (_) => AddClientScreen(saveForQuote: (ClientDraft draft) async {
        if (!_sameCompany(company) || !ActiveCompanySession.canWrite('clients')) {
          throw const SignApiException('Company changed while saving client.');
        }
        final created = await _clientRepository.createClient(draft);
        if (!_sameCompany(company)) {
          throw const SignApiException('Company changed while saving client.');
        }
        return created;
      }));
    if (!_sameCompany(company) || saved == null) return;
    setState(() {
      _jobChoiceMade = true;
      _client = _ExpenseClient(saved.id, saved.companyName);
      _clientProfile = saved;
      _job = null;
      _voiceJobSuggestion = null;
      _error = null;
    });
  }

  Future<void> _createJob() async {
    if (!ActiveCompanySession.canWrite('jobs')) return;
    final company = ActiveCompanySession.companyId;
    ClientProfile? client;
    try {
      if (_client == null && ActiveCompanySession.canWrite('clients') &&
          (await _clientRepository.listClients()).isEmpty) {
        await _createClient();
        if (_client == null) return;
      }
      if (!_sameCompany(company) ||
          (_client == null && _clientProfile == null &&
              !ActiveCompanySession.canRead('clients'))) return;
      client = await _profileForSelectedClient();
    } catch (_) {
      if (_sameCompany(company)) _notice('Unable to load clients.');
      return;
    }
    if (!_sameCompany(company)) return;
    if (_client != null && client == null &&
        !MobileAuthRepository.shared.isSignedIn) {
      client = ClientProfile(id: _client!.id, companyName: _client!.name,
          companyType: '', email: '', phone: '', jobCount: 0);
    }
    if (_client != null && client == null) {
      _notice('Unable to load clients.');
      return;
    }
    final draft = await showSign2DigitalBottomSheet<CreateJobDraft>(
      context: context, allowExpandedHeight: true,
      isScrollControlled: true, isDismissible: false, enableDrag: false,
      builder: (_) => CreateJobScreen(initialClient: client,
        clientRepository: _clientRepository));
    if (!_sameCompany(company) || draft == null ||
        !ActiveCompanySession.canWrite('jobs')) return;
    try {
      final created = await (widget.jobCreator?.call(draft) ??
          (MobileAuthRepository.shared.isSignedIn
              ? RemoteJobRepository.shared.createJob(draft)
              : Future.value(_demoCreatedJobs.create(draft))));
      if (!_sameCompany(company)) return;
      setState(() {
        _jobChoiceMade = true;
        _job = created;
        _client = _ExpenseClient.fromJob(created);
        _clientProfile = client?.id == created.clientId ? client : null;
        _cachedAssignmentJobs = [
          created,
          ...?_cachedAssignmentJobs?.where((job) => job.id != created.id),
        ];
        _cachedJobsCompany = company;
        _voiceJobSuggestion = null;
        _error = null;
      });
    } catch (error) {
      if (_sameCompany(company)) _notice(error is SignApiException
          ? error.message : 'Unable to create job.');
    }
  }

  Future<void> _chooseAssignment({required bool clientPicker}) async {
    if (_busy || _assignmentPickerOpen || widget.initialExpense != null) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _assignmentPickerOpen = true);
    try {
      final jobs = await _assignmentJobs();
      if (!_sameCompany(company)) return;
      final profiles = clientPicker &&
              (widget.clientRepository != null || widget.jobListLoader == null) &&
              ActiveCompanySession.canRead('clients')
          ? await _clientRepository.listClients() : <ClientProfile>[];
      if (!_sameCompany(company)) return;
      final clients = <String, _ExpenseClient>{
        for (final job in jobs) job.clientId: _ExpenseClient.fromJob(job),
        for (final client in profiles)
          client.id: _ExpenseClient(client.id, client.companyName),
      }.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final scopedJobs = _client == null ? jobs :
          jobs.where((job) => job.clientId == _client!.id).toList(growable: false);
      final chosen = await Sign2DigitalSelectionSheet.showCustom<Object>(
        title: clientPicker ? 'Select Client' : 'Select Project',
        icon: clientPicker ? Icons.person_outline_rounded : Icons.work_outline_rounded,
        subtitle: clientPicker ? 'Clients' : 'Search projects for this expense',
        context: context,
        isScrollControlled: true,
        builder: (_) => clientPicker
            ? _ExpenseClientSearchContent(
                clients: clients, selectedClientId: _client?.id,
                allowCreate: ActiveCompanySession.canWrite('clients'))
            : ExpenseJobSearchContent(
                jobs: scopedJobs,
                selectedJobId: _job?.id,
                allowNoJob: true,
                allowCreate: ActiveCompanySession.canWrite('jobs'),
                generalExpenseSelected: _client == null && _job == null,
              ),
      );
      if (!_sameCompany(company) || chosen == null) return;
      if (chosen == _ExpenseCreateChoice.client) {
        await _createClient();
        return;
      }
      if (chosen == _ExpenseCreateChoice.job) {
        await _createJob();
        return;
      }
      setState(() {
        _jobChoiceMade = true;
        if (chosen is _ExpenseClient) {
          if (_client?.id != chosen.id) {
            // Never carry a project from the old client to the new client.
            _job = null;
            _voiceJobSuggestion = null;
          }
          _client = chosen;
          _clientProfile = profiles.where((client) => client.id == chosen.id).firstOrNull;
        } else if (chosen is JobModel) {
          _job = chosen;
          _client = _ExpenseClient.fromJob(chosen);
          _clientProfile = null;
          _voiceJobSuggestion = null;
        } else if (chosen == _ExpenseJobChoice.noJob) {
          // A general expense has neither a project nor a client association.
          _job = null;
          _client = null;
          _clientProfile = null;
          _voiceJobSuggestion = null;
        }
        _error = null;
      });
    } catch (_) {
      if (mounted) _notice('Unable to load your jobs.');
    } finally {
      if (mounted) setState(() => _assignmentPickerOpen = false);
    }
  }

  Future<void> _chooseCategory() async {
    final chosen = await Sign2DigitalSelectionSheet.showCustom<ExpenseCategory>(
      title: 'Select Expense Type',
      icon: Icons.account_balance_wallet_outlined,
      subtitle: 'Choose the expense category',
      context: context,
      builder: (sheet) => SafeArea(child: ListView(
        shrinkWrap: true, children: [
          for (final type in ExpenseCategory.values)
            ListTile(key: Key('expense-type-${type.name}'), title: Text(AppStrings.of(sheet).tr(type.label)),
              selected: _category == type,
              trailing: _category == type
                  ? const Icon(Icons.check_circle_rounded,
                      color: AppColors.primary) : null,
              onTap: () => Navigator.of(sheet).pop(type)),
        ])),
    );
    if (chosen != null && mounted) {
      setState(() {
        _category = chosen;
        if (chosen != ExpenseCategory.other) _customCategory.clear();
        _error = null;
      });
    }
  }

  Future<void> _chooseDate() async {
    final result = await Sign2DigitalModalGuard.run<DateTime>(
      context, () => showDatePicker(context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2000), lastDate: DateTime(2100)));
    if (result != null && mounted) setState(() {
      _date = result;
      _dateExplicitlySelected = true;
      _error = null;
    });
  }

  String _dateText(DateTime date) =>
      AppDisplayFormats.longDate(context, date);

  Future<void> _addPhotos() async {
    if (_busy) return;
    final camera = await showSign2DigitalBottomSheet<bool>(context: context,
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(key: const Key('expense-choose-gallery'),
            leading: const Icon(Icons.photo_library_outlined),
            title: const LocalizedUiText('Choose from gallery'),
            onTap: () => Navigator.of(sheet).pop(false)),
          ListTile(key: const Key('expense-choose-camera'),
            leading: const Icon(Icons.photo_camera_outlined),
            title: const LocalizedUiText('Take a photo'),
            onTap: () => Navigator.of(sheet).pop(true)),
        ])));
    if (camera == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final service = widget.photoSource ?? DeviceJobPhotoSource();
      final chosen = camera
          ? <LocalJobPhotoSelection>[?await service.camera()]
          : await service.upload();
      for (final photo in chosen) {
        DeviceJobPhotoSource.validate(photo.name, photo.bytes);
      }
      if (!mounted) return;
      setState(() {
        final existing = _photos.map((p) => p.sourceKey).toSet();
        for (final photo in chosen) {
          if (existing.add(photo.sourceKey)) _photos.add(photo);
        }
      });
    } on FormatException catch (e) {
      _notice(e.message);
    } catch (_) { _notice('Unable to access photos. Try again.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _photoGrid() => GridView.builder(
    key: const Key('expense-photo-grid'),
    shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: _photos.isEmpty ? 1 : 2,
      mainAxisSpacing: 10, crossAxisSpacing: 15,
      childAspectRatio: _photos.isEmpty ? 390 / 118 : 188 / 118,
    ),
    itemCount: _photos.length + 1,
    itemBuilder: (context,index) {
      if (index == _photos.length) {
        return Sign2DigitalExpenseUploadTile(
          key: const Key('expense-add-photo'),
          enabled: !_busy,
          onTap: _addPhotos,
        );
      }
      return Sign2DigitalPhotoPreview(
        key: Key('expense-photo-$index'),
        bytes: _photos[index].bytes, showDemo: false, compactTile: true,
        onRemove: () => setState(() => _photos.removeAt(index)),
      );
    },
  );

  void _addTag(String raw) {
    final candidates = raw.split(',');
    if (!mounted) return;
    setState(() {
      for (final part in candidates) {
        final tag = part.trim();
        if (tag.isNotEmpty && !_tags.any(
            (item) => item.toLowerCase() == tag.toLowerCase())) {
          _tags.add(tag);
        }
      }
      _tagInput.clear();
    });
  }

  Widget _tagField() => Sign2DigitalOutlinedContainer(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.sell_outlined, size: 20, color: AppColors.dark),
      const SizedBox(width: 15),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,children: [
        Text.rich(TextSpan(children: [
          const TextSpan(text: 'Tags', style: AppTextStyles.fieldLabel),
          TextSpan(text: ' (optional)', style: AppTextStyles.fieldHint),
        ])),
        const SizedBox(height: 5),
        if (_tags.isNotEmpty) ...[
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final tag in _tags)
              InputChip(
                key: Key('expense-tag-$tag'), label: Text(tag),
                onDeleted: () => setState(() => _tags.remove(tag)),
              ),
          ]),
          const SizedBox(height: 6),
        ],
        Row(children: [
          Expanded(child: TextField(
            key: const Key('expense-tag-input'),
            controller: _tagInput,
            decoration: const InputDecoration(hintText: 'Add tags',
              border: InputBorder.none, isCollapsed: true),
            textInputAction: TextInputAction.done,
            onSubmitted: _addTag,
            onChanged: (value) {
              if (value.contains(',')) _addTag(value);
            },
          )),
          IconButton(key: const Key('expense-add-tag'),
            tooltip: 'Add tag', onPressed: () => _addTag(_tagInput.text),
            icon: const Icon(Icons.add_circle_outline,
              color: AppColors.primary)),
        ]),
      ])),
    ]),
  );

  Future<void> _extractReceipt() async {
    if (_busy || _photos.isEmpty) return;
    setState(() => _busy = true);
    try {
      final image = _photos.firstWhere(
        (file) => RegExp(r'\.(png|jpe?g)$', caseSensitive: false)
            .hasMatch(file.name));
      final suggestion = await RemoteExpenseVoiceExtractionService()
          .extractReceipt(image);
      await _applyVoice(suggestion);
      _notice('Review extracted receipt details before saving.');
    } on StateError {
      _notice('Select a JPG or PNG receipt for AI extraction.');
    } catch (_) {
      _notice('Unable to extract receipt details. Enter them manually.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyVoice(ExpenseVoiceSuggestion suggested) async {
    if (!mounted) return;
    setState(() {
      _category ??= suggested.category;
      if (_supplier.text.trim().isEmpty && suggested.supplier != null) {
        _supplier.text = suggested.supplier!;
      }
      if (!_dateExplicitlySelected && suggested.date != null) {
        _date = DateUtils.dateOnly(suggested.date!);
        _dateExplicitlySelected = true;
      }
      if (_amount.text.trim().isEmpty && suggested.amount != null) {
        _amount.text = suggested.amount!.toStringAsFixed(2);
      }
      if (_description.text.trim().isEmpty && suggested.description != null) {
        _description.text = suggested.description!;
      }
      for (final tag in suggested.tags) {
        if (!_tags.any((t) => t.toLowerCase() == tag.toLowerCase())) {
          _tags.add(tag);
        }
      }
      _voiceJobSuggestion = suggested.jobReference;
    });
    if (suggested.jobReference != null &&
        suggested.jobReference!.trim().toLowerCase() !=
            _job?.referenceNumber.trim().toLowerCase()) {
      _notice('AI mentioned ${suggested.jobReference}. Select the matching job to confirm.');
    }
  }

  Future<void> _voice() async {
    if (_voiceOpen) return;
    _voiceOpen = true;
    try {
      await showDialog<void>(
        context: context, barrierDismissible: false,
        barrierColor: const Color(0x80000000),
        builder: (_) => AiVoiceFlowDialog(
          recorder: widget.voiceRecorderFactory?.call() ??
              LocalVoiceRecorderService(),
          extraction: OpenAiVoiceJobExtractionService(),
          recordingTitle: 'Record Expense Details',
          onAudioProcessed: (path) async {
            final key = await widget.requestTemporaryApiKey?.call(context) ?? '';
            final extracted = await (widget.voiceExtractionService ??
              RemoteExpenseVoiceExtractionService()).extract(path,key);
            await _applyVoice(extracted);
          },
        ));
    } finally { _voiceOpen = false; }
  }

  Future<void> _save() async {
    if (_busy || _assignmentPickerOpen ||
        (_defaultJobLoading && !_jobChoiceMade)) return;
    if (_tagInput.text.trim().isNotEmpty) _addTag(_tagInput.text);
    final value = double.tryParse(_amount.text.trim()
        .replaceAll('CHF','').replaceAll(',','.').trim());
    final previous = widget.initialExpense;
    if (previous == null && _client != null && _job?.clientId != _client!.id) {
      setState(() => _error = 'Choose a project for the selected client or select General Expense.');
      return;
    }
    if (_category == null) { setState(() => _error = 'Choose an expense type.'); return; }
    if (_category == ExpenseCategory.other && _customCategory.text.trim().isEmpty) {
      setState(() => _error = 'Specify the expense type.');
      return;
    }
    if (_date == null) { setState(() => _error = 'Choose the expense date.'); return; }
    if (value == null || !value.isFinite || value <= 0 ||
        (value * 100 - (value * 100).round()).abs() > .001) {
      setState(() => _error = 'Enter a valid positive CHF amount (maximum 2 decimals).');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final now = DateTime.now();
      setState(() => _allowPop = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final event = ExpenseHistoryEvent(
        id: 'expense-event-${now.microsecondsSinceEpoch}',
        title: previous == null ? 'Expense Created' : 'Expense Updated',
        occurredAt: now,
        description: 'Pending server confirmation.',
      );
      final saved = previous == null
          ? ExpenseRecord(
              id: 'local-expense-${now.microsecondsSinceEpoch}',
              jobId: _job?.id,
              job: _job?.title ?? '',
              clientName: _job?.clientName,
              category: _category!,
              title: _category == ExpenseCategory.other
                  ? _customCategory.text.trim() : _category!.label,
              customCategory: _category == ExpenseCategory.other
                  ? _customCategory.text.trim() : '',
              report: '', amount: value, date: _date!,
              status: ExpenseStatus.toReview,
              description: _description.text.trim(),

              supplier: _supplier.text.trim(),
              photos: List.unmodifiable(_photos), tags: List.unmodifiable(_tags),
              updatedAt: now, history: [event],
            )
          : previous.copyWith(
              jobId: _job?.id ?? previous.jobId,
              job: _job?.title ?? previous.job,
              category: _category!,
              title: _category == ExpenseCategory.other
                  ? _customCategory.text.trim() : _category!.label,
              customCategory: _category == ExpenseCategory.other
                  ? _customCategory.text.trim() : '',
              amount: value, date: _date!,
              description: _description.text.trim(),

              supplier: _supplier.text.trim(),
              photos: List.unmodifiable(_photos), tags: List.unmodifiable(_tags),
              updatedAt: now, history: [...previous.history, event],
            );
      Navigator.of(context).pop(saved);
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _navigate(int index) async {
    if (index == widget.selectedNavigationIndex) return;
    if (!await _confirmDiscard() || !mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onNavigationSelected?.call(index);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop || !_dirty,
    onPopInvokedWithResult: (didPop, result) async {
      if (!didPop) await _cancel();
    },
    child: Scaffold(
      backgroundColor: AppColors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(bottom: false,child: Column(children: [
        Sign2DigitalHeader(translateTitle: true, title: 'Expenses', onBack: _cancel,
          trailing: widget.initialExpense == null ?
              const SupportAiPromptHint(module: 'expenses') : null),
        Expanded(child: SingleChildScrollView(
            key: const Key('create-expense-scroll'),
            padding: const EdgeInsets.fromLTRB(20,0,20,30),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Sign2DigitalAiVoiceButton(onPressed: _voice),
              const SizedBox(height: 20),
              Sign2DigitalSelectionField(
                key: const Key('expense-add-client'),
                label: 'Client',
                iconAsset: 'assets/icons/clients.svg',
                hintText: _defaultJobLoading && !_jobChoiceMade
                    ? 'Loading...' : 'General Expense',
                value: _client?.name ?? widget.initialExpense?.clientName,
                trailing: const Icon(Icons.keyboard_arrow_down_rounded,
                  color: AppColors.secondaryText),
                onTap: widget.initialExpense == null ? _chooseClient : () {}),
              const SizedBox(height: 20),
              Sign2DigitalSelectionField(
                key: const Key('expense-add-job'),
                label: 'Job',
                showLabel: false,
                valueTextStyle: AppTextStyles.fieldLabel,
                iconAsset: 'assets/icons/description.svg',
                hintText: _voiceJobSuggestion ??
                    (_defaultJobLoading && !_jobChoiceMade
                        ? 'Loading...' : _client != null
                            ? 'Select Project' : 'Not linked to a job'),
                value: _job?.title ?? widget.initialExpense?.job,
                trailing: const Icon(Icons.keyboard_arrow_down_rounded,
                  color: AppColors.secondaryText),
                onTap: widget.initialExpense == null ? _chooseJob : () {}),
              const SizedBox(height: 20),
              Sign2DigitalSelectionField(
                key: const Key('expense-add-category'), label: 'Expense Type',
                iconAsset: 'assets/icons/description.svg',
                leadingIcon: Icons.donut_large_outlined, hintText: 'e.g, Material',
                translateValue: true, value: _category?.label,
                trailing: const Icon(Icons.keyboard_arrow_down_rounded,
                  color: AppColors.secondaryText),
                onTap: _chooseCategory),
              if (_category == ExpenseCategory.other) ...[
                const SizedBox(height: 20),
                Sign2DigitalInputField(
                  key: const Key('expense-add-custom-category'),
                  label: 'Specify Expense Type',
                  hintText: 'Enter expense type',
                  iconAsset: 'assets/icons/description.svg',
                  controller: _customCategory,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 120,
                ),
              ],
              const SizedBox(height: 20),
              Sign2DigitalSelectionField(
                key: const Key('expense-add-date'), label: 'Date',
                iconAsset: 'assets/icons/calendar-outlined.svg',
                hintText: _dateText(_initialDate), value: _date == null ? null : _dateText(_date!),
                onTap: _chooseDate),
              const SizedBox(height: 20),
              Sign2DigitalInputField(
                key: const Key('expense-add-amount'),
                label: 'Amount', hintText: '98.00',
                iconAsset: 'assets/icons/hashtag.svg',
                leadingIcon: Icons.monetization_on_outlined,
                inputPrefix: const Text('CHF', style: AppTextStyles.fieldInput),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                controller: _amount),
              const SizedBox(height: 20),
              Sign2DigitalInputField(
                key: const Key('expense-add-description'),
                label: 'Description',
                hintText: 'Complete renovation of the terrace, including new tiles, waterproofing and railings',
                iconAsset: 'assets/icons/description.svg',
                controller: _description, minLines: 2, maxLines: null),
              const SizedBox(height: 20),
              Sign2DigitalInputField(
                key: const Key('expense-add-supplier'),
                label: 'Supplier', hintText: 'Supplier or store',
                iconAsset: 'assets/icons/description.svg',
                controller: _supplier),
              const SizedBox(height: 20),
              Text(
                "${AppStrings.of(context).tr('Photos')} (${AppStrings.of(context).tr('Optional')})",
                key: const Key('expense-photos-optional'),
                style: AppTextStyles.fieldLabel,
              ),
              const SizedBox(height: 8),
              _photoGrid(),
              if (_photos.isNotEmpty && ActiveCompanySession.companyId != null) ...[
                const SizedBox(height: 10),
                Sign2DigitalOutlinedButton(
                  key: const Key('expense-ai-extract-receipt'),
                  label: 'Extract Receipt Details',
                  enabled: !_busy, onPressed: _extractReceipt),
              ],
              const SizedBox(height: 20),
              _tagField(),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(AppStrings.of(context).tr(_error!), key: const Key('expense-add-error'),
                  style: const TextStyle(color: Color(0xFFB42318))),
              ],
              const SizedBox(height: 25),
              Row(children: [
                Expanded(child: Sign2DigitalOutlinedButton(
                  key: const Key('expense-cancel'), label: 'Cancel',
                  primaryOutline: true, onPressed: _cancel)),
                const SizedBox(width: 10),
                Expanded(child: Sign2DigitalPrimaryButton(
                  key: const Key('expense-save-draft'), label: 'Save Expense',
                  enabled: !_assignmentPickerOpen &&
                      (!_defaultJobLoading || _jobChoiceMade),
                  loading: _busy, onPressed: _save)),
              ]),
            ]),
          ),
        ),
      ])),
      bottomNavigationBar: Sign2DigitalBottomNavigationBar(
        selectedIndex: widget.selectedNavigationIndex,
        onSelected: _navigate),
    ),
  );
}

 
/// Owns its search controller for the *entire route transition*, including
/// the bottom sheet's reverse animation after Navigator.pop returns.
class ExpenseJobSearchContent extends StatefulWidget {
  const ExpenseJobSearchContent({
    required this.jobs,
    required this.selectedJobId,
    this.allowNoJob = false,
    this.allowCreate = false,
    this.generalExpenseSelected,
  });

  final List<JobModel> jobs;
  final String? selectedJobId;
  final bool allowNoJob;
  final bool allowCreate;
  final bool? generalExpenseSelected;

  @override
  State<ExpenseJobSearchContent> createState() => ExpenseJobSearchContentState();
}

class ExpenseJobSearchContentState extends State<ExpenseJobSearchContent> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // The surrounding shared sheet owns the header and the available
      // height. Never request a fixed fraction that can overflow it.
      final preferredHeight = MediaQuery.sizeOf(context).height * 0.55;
      final height = constraints.maxHeight.isFinite &&
              constraints.maxHeight < preferredHeight
          ? constraints.maxHeight : preferredHeight;
      final matches = widget.jobs.where((job) => job.matches(_search.text))
          .toList(growable: false);

      return SizedBox(
        height: height,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              key: const Key('expense-job-search'),
              controller: _search,
              style: const TextStyle(color: AppColors.dark),
              decoration: InputDecoration(
                hintText: AppStrings.of(context).tr(widget.allowNoJob
                    ? 'Search projects or reference number' : 'Search jobs or reference number'),
                hintStyle: const TextStyle(color: AppColors.dark),
                suffixIcon: widget.allowCreate ? IconButton(
                  key: const Key('expense-job-create'),
                  tooltip: AppStrings.of(context).tr('Create Project'),
                  icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  onPressed: () => Navigator.of(context).pop(_ExpenseCreateChoice.job),
                ) : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(child: ListView.builder(
            key: const Key('expense-job-options'),
            itemCount: (matches.isEmpty ? 1 : matches.length) +
                (widget.allowNoJob ? 1 : 0),
            itemBuilder: (context, index) {
              if (widget.allowNoJob && index == 0) {
                final selected = widget.generalExpenseSelected ?? (widget.selectedJobId == null);
                return ListTile(
                  key: const Key('expense-job-none'),
                  selected: selected,
                  title: const LocalizedUiText('General Expense',
                    style: TextStyle(color: AppColors.dark)),
                  trailing: selected
                      ? const Icon(Icons.check_circle_rounded,
                          color: AppColors.primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(_ExpenseJobChoice.noJob),
                );
              }
              if (matches.isEmpty) {
                return ListTile(
                  title: LocalizedUiText(widget.allowNoJob ? 'No matching projects' : 'No matching jobs',
                    style: const TextStyle(color: AppColors.dark)),
                );
              }
              final job = matches[index - (widget.allowNoJob ? 1 : 0)];
              final selected = widget.selectedJobId == job.id;
              return ListTile(
                key: Key('expense-job-${job.id}'),
                selected: selected,
                trailing: selected
                    ? const Icon(Icons.check_circle_rounded,
                        color: AppColors.primary)
                    : null,
                title: Text(job.title,
                  style: const TextStyle(color: AppColors.dark)),
                subtitle: Text('${job.referenceNumber} • ${job.clientName}',
                  style: const TextStyle(color: AppColors.dark)),
                onTap: () => Navigator.of(context).pop(job),
              );
            },
          )),
        ]),
      );
    },
  );
}

class _ExpenseClientSearchContent extends StatefulWidget {
  const _ExpenseClientSearchContent({
    required this.clients,
    required this.selectedClientId,
    this.allowCreate = false,
  });

  final List<_ExpenseClient> clients;
  final String? selectedClientId;
  final bool allowCreate;

  @override
  State<_ExpenseClientSearchContent> createState() => _ExpenseClientSearchContentState();
}

class _ExpenseClientSearchContentState extends State<_ExpenseClientSearchContent> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final preferredHeight = MediaQuery.sizeOf(context).height * 0.55;
      final height = constraints.maxHeight.isFinite &&
              constraints.maxHeight < preferredHeight
          ? constraints.maxHeight : preferredHeight;
      final query = _search.text.trim().toLowerCase();
      final matches = widget.clients.where((client) =>
          client.name.toLowerCase().contains(query)).toList(growable: false);
      return SizedBox(
        height: height,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              key: const Key('expense-client-search'),
              controller: _search,
              style: const TextStyle(color: AppColors.dark),
              decoration: InputDecoration(
                hintText: AppStrings.of(context).tr('Search clients'),
                hintStyle: const TextStyle(color: AppColors.dark),
                suffixIcon: widget.allowCreate ? IconButton(
                  key: const Key('expense-client-create'),
                  tooltip: AppStrings.of(context).tr('Create Client'),
                  icon: const Icon(Icons.person_add_alt_1_outlined,
                    color: AppColors.primary),
                  onPressed: () => Navigator.of(context).pop(_ExpenseCreateChoice.client),
                ) : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(child: ListView.builder(
            key: const Key('expense-client-options'),
            itemCount: 1 + (matches.isEmpty ? 1 : matches.length),
            itemBuilder: (context, index) {
              if (index == 0) {
                final selected = widget.selectedClientId == null;
                return ListTile(
                  key: const Key('expense-client-none'),
                  selected: selected,
                  title: const LocalizedUiText('General Expense',
                    style: TextStyle(color: AppColors.dark)),
                  trailing: selected ? const Icon(Icons.check_circle_rounded,
                    color: AppColors.primary) : null,
                  onTap: () => Navigator.of(context).pop(_ExpenseJobChoice.noJob),
                );
              }
              if (matches.isEmpty) {
                return const ListTile(
                  title: LocalizedUiText('No clients found',
                    style: TextStyle(color: AppColors.dark)),
                );
              }
              final client = matches[index - 1];
              final selected = widget.selectedClientId == client.id;
              return ListTile(
                key: Key('expense-client-option-${client.id}'),
                selected: selected,
                title: Text(client.name, style: const TextStyle(color: AppColors.dark)),
                trailing: selected ? const Icon(Icons.check_circle_rounded,
                  color: AppColors.primary) : null,
                onTap: () => Navigator.of(context).pop(client),
              );
            },
          )),
        ]),
      );
    },
  );
}
