import 'dart:async';
import '../services/active_company_session.dart';
import '../../features/auth/data/mobile_auth_repository.dart';
import '../../features/reminders/data/remote_notification_repository.dart';
import '../../features/reminders/services/m20_push_coordinator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../assets/dashboard_assets.dart';
import '../theme/app_colors.dart';
import 'sign2digital_support_icon_button.dart';
import '../../features/support/presentation/support_assistant_launcher.dart';

class Sign2DigitalDashboardHeader extends StatefulWidget {
  const Sign2DigitalDashboardHeader({
    super.key,
    this.onNotificationTap,
    this.onProfileTap,
    this.onSupportTap,
    this.profileImage,
  });

  final VoidCallback? onNotificationTap;
  // Retained only to avoid breaking older caller constructors. The profile
  // avatar is intentionally replaced with AI Support in all dashboard headers.
  final VoidCallback? onProfileTap;
  final VoidCallback? onSupportTap;
  final ImageProvider<Object>? profileImage;

  @override
  State<Sign2DigitalDashboardHeader> createState() => _Sign2DigitalDashboardHeaderState();
}

class _Sign2DigitalDashboardHeaderState extends State<Sign2DigitalDashboardHeader>
    with WidgetsBindingObserver {
  int _unread = 0, _generation = 0;
  bool _loading = false, _again = false;
  Timer? _poll;
  bool get _authenticated => MobileAuthRepository.shared.isSignedIn &&
      ActiveCompanySession.companyId != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ActiveCompanySession.selected.addListener(_companyChanged);
    RemoteNotificationRepository.changes.addListener(_refresh);
    M20PushCoordinator.shared.inboxChanges.addListener(_refresh);
    _companyChanged();
  }

  void _companyChanged() {
    _generation++;
    if (_unread != 0 && mounted) setState(() => _unread = 0);
    _poll?.cancel();
    _poll = null;
    if (!_authenticated) return;
    _refresh();
    // Also recover the badge if a push was missed or disabled.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? true) &&
          (WidgetsBinding.instance.lifecycleState == null ||
           WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed)) {
        _refresh();
      }
    });
  }

  Future<void> _refresh() async {
    if (!mounted || !_authenticated) return;
    if (_loading) { _again = true; return; }
    _loading = true;
    final generation = _generation;
    try {
      final count = await RemoteNotificationRepository.shared.unreadCount();
      if (mounted && _authenticated && generation == _generation) {
        setState(() => _unread = count);
      }
    } catch (_) {
      // Keep the last verified count on transient connection failures.
    } finally {
      _loading = false;
      if (_again) {
        _again = false;
        if (mounted && _authenticated) unawaited(_refresh());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _generation++;
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ActiveCompanySession.selected.removeListener(_companyChanged);
    RemoteNotificationRepository.changes.removeListener(_refresh);
    M20PushCoordinator.shared.inboxChanges.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                DashboardAssets.headerLogo,
                width: 165,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Text(
                  'Sign2Digital',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.dark,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            height: 48,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(
                  color: Color(0x1A000000), offset: Offset(0, 4), blurRadius: 24,
                )],
              ),
              child: Material(
                color: AppColors.white,
                shape: const CircleBorder(
                  side: BorderSide(color: AppColors.lightBorder),
                ),
                elevation: 0,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: widget.onNotificationTap,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Center(child: SvgPicture.asset(
                      DashboardAssets.bellIcon,
                      width: 24, height: 24,
                      semanticsLabel: 'Notifications',
                    )),
                    if (_unread > 0 && _authenticated)
                      Positioned(top: -3, right: -3,
                        child: IgnorePointer(child: Semantics(
                          label: '$_unread unread notifications',
                          child: Container(
                            key: const Key('dashboard-notification-count'),
                            constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            decoration: BoxDecoration(color: AppColors.primary,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.white, width: 1.5)),
                            child: Text(_unread > 99 ? '99+' : '$_unread',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontFamily: 'Inter',
                                fontSize: 11, fontWeight: FontWeight.w600,
                                color: AppColors.white)),
                          ),
                        ))),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Sign2DigitalSupportIconButton(
            buttonKey: const Key('dashboard-support-button'),
            onPressed: widget.onSupportTap ?? () =>
                SupportAssistantLauncher.show(context, screen: 'home'),
          ),
        ],
      ),
    );
  }
}
