import '../../../../core/navigation/sign2digital_navigation.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../data/remote_job_repository.dart';
import 'job_details_screen.dart';

import 'create_job_screen.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/data/client_repository.dart';
import '../../../clients/domain/client_draft.dart';
import '../../../clients/presentation/screens/add_client_screen.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../domain/create_job_draft.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_search_field.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../../data/mock_jobs.dart';
import '../../domain/job_model.dart';
import '../widgets/sign2digital_job_card.dart';

/// Content for the shared authenticated dashboard shell, which already owns
/// the logo header and the fixed five-tab bottom navigation.
class JobsScreen extends StatefulWidget {
  const JobsScreen({
    super.key,
    this.onCreateJob,
    this.onJobTap,
    this.onNotReady,
    this.createdJobs = const [],
    this.includeDemoJobs = true,
    this.loading = false,
    this.errorMessage,
    this.onRetry,
    this.isActive = true,
    this.clientRepository,
    this.onClientCreated,
  });

  final VoidCallback? onCreateJob;
  final ValueChanged<JobModel>? onJobTap;
  final ValueChanged<String>? onNotReady;
  /// Newly created jobs from the authenticated dashboard session.
  final List<JobModel> createdJobs;
  /// Demo cards are visible only in standalone UI preview mode.
  final bool includeDemoJobs;
  final bool loading;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final bool isActive;
  final ClientRepository? clientRepository;
  final VoidCallback? onClientCreated;

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  final TextEditingController _search = TextEditingController();
  JobCategory _category = JobCategory.active;
  List<JobModel> _standaloneJobs = const [];
  bool _standaloneLoading = false;
  String? _standaloneError;
  int _reloadSerial = 0;
  bool _checkingClients = false;
  bool? _hasClients;
  bool _clientCheckFailed = false;
  int _clientCheckSerial = 0;

  ClientRepository? get _clientRepository => widget.clientRepository ??
      (MobileAuthRepository.shared.isSignedIn ? RemoteClientRepository.shared : null);

  bool get _canCheckClients => _clientRepository != null && ActiveCompanySession.canRead('clients');
  bool get _canCreateClient => ActiveCompanySession.canWrite('clients');

  bool get _liveStandalone =>
      MobileAuthRepository.shared.isSignedIn && widget.onCreateJob == null;

  @override
  void initState() {
    super.initState();
    ActiveCompanySession.selected.addListener(_companyChanged);
    if (_liveStandalone) _loadStandalone();
    _scheduleClientCheck();
  }

  @override
  void didUpdateWidget(covariant JobsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isActive && oldWidget.isActive) {
      _clientCheckSerial++;
      _hasClients = null;
      _clientCheckFailed = false;
    } else if (widget.isActive && (!oldWidget.isActive ||
        oldWidget.clientRepository != widget.clientRepository)) {
      _scheduleClientCheck();
    }
  }

  void _scheduleClientCheck() {
    if (!widget.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isActive && !_checkingClients) {
        _refreshClients(prompt: true);
      }
    });
  }

  void _companyChanged() {
    _clientCheckSerial++;
    if (!mounted) return;
    setState(() {
      _hasClients = null;
      _clientCheckFailed = false;
    });
    if (_liveStandalone) _loadStandalone();
    _scheduleClientCheck();
  }

  Future<void> _loadStandalone() async {
    final serial = ++_reloadSerial;
    final company = ActiveCompanySession.companyId;
    if (!mounted) return;
    setState(() {
      _standaloneJobs = const [];
      _standaloneLoading = true;
      _standaloneError = null;
    });
    try {
      final jobs = await RemoteJobRepository.shared.listJobs();
      if (!mounted || serial != _reloadSerial ||
          ActiveCompanySession.companyId != company) return;
      setState(() {
        _standaloneJobs = jobs;
        _standaloneLoading = false;
      });
    } catch (error) {
      if (!mounted || serial != _reloadSerial ||
          ActiveCompanySession.companyId != company) return;
      setState(() {
        _standaloneError = error is SignApiException
            ? error.message : 'Unable to load company jobs.';
        _standaloneLoading = false;
      });
    }
  }

  Future<void> _openStandaloneJob(JobModel job) async {
    try {
      final details = await RemoteJobRepository.shared.loadDetails(job);
      if (!mounted) return;
      await Sign2DigitalNavigation.open<void>(context,
          JobDetailsScreen(job: details.job, details: details));
      if (mounted) await _loadStandalone();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is SignApiException
              ? error.message : 'Unable to load job details.')));
    }
  }

  @override
  void dispose() {
    ActiveCompanySession.selected.removeListener(_companyChanged);
    _search.dispose();
    super.dispose();
  }

  bool _stillHere(int? company) => mounted && widget.isActive &&
      ActiveCompanySession.companyId == company;

  Future<bool?> _refreshClients({bool prompt = false}) async {
    final repository = _clientRepository;
    if (repository == null || !_canCheckClients || !widget.isActive) return null;
    final company = ActiveCompanySession.companyId;
    final serial = ++_clientCheckSerial;
    setState(() { _clientCheckFailed = false; });
    try {
      final clients = await repository.listClients();
      if (!_stillHere(company) || serial != _clientCheckSerial ||
          repository != _clientRepository) return null;
      final hasClients = clients.isNotEmpty;
      setState(() => _hasClients = hasClients);
      if (prompt && !hasClients && _canCreateClient && !_checkingClients &&
          ModalRoute.of(context)?.isCurrent == true) {
        _checkingClients = true;
        try {
          await _showClientPrompt(company);
        } finally {
          _checkingClients = false;
        }
      }
      return hasClients;
    } catch (_) {
      if (_stillHere(company) && serial == _clientCheckSerial) {
        setState(() { _hasClients = null; _clientCheckFailed = true; });
      }
      return null;
    }
  }

  Future<bool> _showClientPrompt(int? company) async {
    if (!_stillHere(company) || !_canCreateClient) return false;
    final create = await showDialog<bool>(context: context, builder: (dialogContext) =>
      Sign2DigitalFormDialog(
        title: const LocalizedUiText('Create a Client First'),
        content: const LocalizedUiText('Before creating a job, you need to add a client. Please create your first client to continue.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Create Client')),
        ],
      ));
    if (create != true || !_stillHere(company)) return false;
    return _addFirstClient(company);
  }

  Future<bool> _addFirstClient(int? company) async {
    final repository = _clientRepository;
    if (repository == null || !_stillHere(company) || !_canCreateClient) return false;
    try {
      final draft = await Sign2DigitalNavigation.push<ClientDraft>(context,
        MaterialPageRoute<ClientDraft>(builder: (_) => const AddClientScreen()));
      if (draft == null || !_stillHere(company) || repository != _clientRepository) return false;
      if (!_canCreateClient) return false;
      await repository.createClient(draft);
      if (!_stillHere(company) || repository != _clientRepository) return false;
      _clientCheckSerial++;
      setState(() { _hasClients = true; _clientCheckFailed = false; });
      widget.onClientCreated?.call();
      return true;
    } catch (_) {
      if (_stillHere(company)) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Unable to load or save clients. Please try again.')));
      return false;
    }
  }

  Future<void> _createFirstClient() async {
    if (_checkingClients || !_canCreateClient) return;
    _checkingClients = true;
    try {
      await _addFirstClient(ActiveCompanySession.companyId);
    } finally {
      _checkingClients = false;
    }
  }

  Future<void> _handleCreateJob() async {
    if (_checkingClients) return;
    final company = ActiveCompanySession.companyId;
    _checkingClients = true;
    try {
      if (_canCheckClients) {
        final hasClients = await _refreshClients();
        if (!_stillHere(company) || hasClients == null) return;
        if (!hasClients && !await _showClientPrompt(company)) return;
      }
      if (!_stillHere(company)) return;
      if (widget.onCreateJob != null) {
        widget.onCreateJob!();
      } else {
        await _openCreateJob();
      }
    } finally {
      _checkingClients = false;
    }
  }

  Future<void> _openCreateJob() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final draft = await Sign2DigitalNavigation.push<CreateJobDraft>(context,
      MaterialPageRoute<CreateJobDraft>(
        builder: (_) => CreateJobScreen(clientRepository: _clientRepository),
      ),
    );
    if (!mounted || draft == null) {
      return;
    }
    if (_liveStandalone) {
      try {
        await RemoteJobRepository.shared.createJob(draft);
        if (!mounted) return;
        await _loadStandalone();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: LocalizedUiText('Job saved to your company.'),
        ));
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error is SignApiException
              ? error.message : 'Unable to create job.'),
        ));
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: LocalizedUiText('Job draft saved in the design preview only.'),
    ));
  }

  void _notify(String label) {
    if (widget.onNotReady != null) {
      widget.onNotReady!(label);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label will be available in a future screen.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = _liveStandalone ? _standaloneJobs : widget.createdJobs;
    final jobs = <JobModel>[
      ...source.where(
        (job) => job.category == _category && job.matches(_search.text)),
      if (widget.includeDemoJobs && !MobileAuthRepository.shared.isSignedIn)
        ...MockJobsData.search(category: _category, query: _search.text),
    ];
    final categories = JobCategory.values;
    final labels = [
      for (final category in categories)
        '${switch (category) {
          JobCategory.active => 'Active',
          JobCategory.completed => 'Completed',
          JobCategory.archived => 'Archived',
        }} (${(widget.includeDemoJobs && !MobileAuthRepository.shared.isSignedIn ? MockJobsData.count(category) : 0) + source.where(
          (job) => job.category == category,
        ).length})',
    ];
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth:
          MediaQuery.orientationOf(context) == Orientation.landscape
              ? double.infinity : 560),
        child: CustomScrollView(
          key: const Key('jobs-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Sign2DigitalSearchField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      onTrailingTap: () =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                    ),
                    const SizedBox(height: 20),
                    Sign2DigitalDetailsTabs(
                      labels: labels,
                      selectedIndex: _category.index,
                      onSelected: (index) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _category = categories[index]);
                      },
                    ),
                    const SizedBox(height: 20),
                    // Reuse the existing primary button without modifying its API.
                    // The icon and label are painted as one centered overlay.
                    if (ActiveCompanySession.canWrite('jobs')) Semantics(
                      label: 'Create Job',
                      button: true,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Sign2DigitalPrimaryButton(
                            key: const Key('create-job-button'),
                            label: '',
                            onPressed: () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              _handleCreateJob();
                            },
                          ),
                          const IgnorePointer(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add,
                                  size: 24,
                                  color: AppColors.white,
                                ),
                                SizedBox(width: 10),
                                LocalizedUiText(
                                  'Create Job',
                                  style: AppTextStyles.primaryButton,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.loading || _standaloneLoading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(
                  color: AppColors.primary,
                )),
              )
            else if (widget.errorMessage != null ||
                _standaloneError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.errorMessage ?? _standaloneError!,
                          style: AppTextStyles.subtitle,
                          textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: widget.onRetry ??
                              (_liveStandalone ? _loadStandalone : null),
                          child: const LocalizedUiText('Try Again'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (jobs.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: _canCheckClients && _hasClients == null
                        ? (_clientCheckFailed
                            ? TextButton(
                                onPressed: () => _refreshClients(prompt: true),
                                child: const LocalizedUiText('Unable to load or save clients. Please try again.'))
                            : const CircularProgressIndicator(color: AppColors.primary))
                        : _canCheckClients && _hasClients == false
                            ? (_canCreateClient
                                ? TextButton(
                                    key: const Key('jobs-create-client-first'),
                                    onPressed: _createFirstClient,
                                    child: const LocalizedUiText('Create a Client First',
                                      style: TextStyle(fontFamily: 'Inter',
                                        color: AppColors.primary, fontSize: 14,
                                        fontWeight: FontWeight.w500),
                                      textAlign: TextAlign.center))
                                : const LocalizedUiText('No clients yet',
                                    style: AppTextStyles.subtitle,
                                    textAlign: TextAlign.center))
                            : const LocalizedUiText('No jobs found',
                                style: AppTextStyles.subtitle,
                                textAlign: TextAlign.center),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: SliverList.builder(
                  itemCount: jobs.length,
                  itemBuilder: (context, index) {
                    final job = jobs[index];
                    return Padding(
                      key: ValueKey(job.id),
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Sign2DigitalJobCard(
                        job: job,
                        onTap: () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          if (widget.onJobTap != null) {
                            widget.onJobTap!(job);
                          } else if (_liveStandalone) {
                            _openStandaloneJob(job);
                          } else {
                            _notify('Job Details');
                          }
                        },
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
