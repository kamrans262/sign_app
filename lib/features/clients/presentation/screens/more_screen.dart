import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../profile/presentation/widgets/profile_settings_action_card.dart';
import '../../../profile/presentation/screens/qr_billing_screen.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../documents/presentation/screens/documents_screen.dart';
import '../../../documents/domain/document_record.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../auth/data/remote_account_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../expenses/data/remote_expense_repository.dart';
import '../../../invoices/data/remote_invoice_repository.dart';
import '../../../invoices/domain/invoice_record.dart';
import '../../../reminders/data/remote_reminder_repository.dart';
import '../../../subscription/data/remote_subscription_repository.dart';
import '../../../documents/presentation/screens/generate_ai_document_screen.dart';
import '../../../expenses/presentation/screens/expenses_screen.dart';
import '../../../reminders/presentation/screens/reminders_screen.dart';
import '../../../reminders/presentation/screens/notification_inbox_screen.dart';
import '../../../invoices/presentation/screens/invoices_screen.dart';
import '../../../profile/presentation/screens/profile_settings_screen.dart';
import '../../../profile/presentation/screens/my_signature_screen.dart';
import '../../../profile/presentation/screens/document_preferences_screen.dart';
import '../../../subscription/presentation/screens/subscription_overview_screen.dart';

/// Real, company-scoped module entry points; preview-only tools never appear.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, this.onTabSelected, this.onNotReady,
    this.documentGenerator, this.invoiceRepository});
  final ValueChanged<int>? onTabSelected;
  final ValueChanged<String>? onNotReady;
  final AiDocumentGenerator? documentGenerator;
  /// Explicit repository injection only; production continues using Laravel.
  final InvoiceRepository? invoiceRepository;

  Future<void> _open(BuildContext context, Widget screen) =>
      Sign2DigitalNavigation.open<void>(context, screen);

  void _openProfile(BuildContext context) => _open(context,
    ProfileSettingsScreen(
      accountRepository: RemoteAccountRepository(),
      onNavigationSelected: onTabSelected,
      onNotificationTap: () => onNotReady?.call('Notifications'),
    ));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CompanyAccess?>(
    valueListenable: ActiveCompanySession.access,
    builder: (context, currentAccess, child) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth:
            MediaQuery.orientationOf(context) == Orientation.landscape
                ? double.infinity : 720),
      child: ListView(
        key: const Key('more-menu-scroll'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 25),
        children: [
          _tile(context,
            key: const Key('open-profile-settings'),
            title: 'Profile & Settings',
            icon: Icons.account_circle_outlined,
            onTap: () => _openProfile(context)),
          const SizedBox(height: 20),
          if (ActiveCompanySession.canRead('quotes')) ...[
          _tile(context,
            key: const Key('open-quotes'),
            title: 'Quotes',
            icon: Icons.request_quote_outlined,
            onTap: () => _open(context, Scaffold(
              backgroundColor: AppColors.white,
              body: SafeArea(child: Column(children: [
                Sign2DigitalHeader(translateTitle: true, title: 'Quotes',
                  onBack: () => Navigator.of(context).maybePop()),
                const Expanded(child: DocumentsScreen(
                  initialCategory: DocumentCategory.quotes, quotesOnly: true)),
              ])),
            ))),
          const SizedBox(height: 20),
          ],
          if (ActiveCompanySession.canRead('invoices')) ...[
          _tile(context,
            key: const Key('open-invoices'),
            title: 'Invoices',
            icon: Icons.description_outlined,
            onTap: () => _open(context, InvoicesScreen(
              repository: invoiceRepository ?? RemoteInvoiceRepository.shared,
              onNavigationSelected: onTabSelected,
              onNotificationTap: () => onNotReady?.call('Notifications'),
              onProfileTap: () => _openProfile(context),
            ))),
          const SizedBox(height: 20),
          ],
          if (ActiveCompanySession.canRead('expenses')) ...[
          _tile(context,
            key: const Key('open-expenses'),
            title: 'Expenses',
            icon: Icons.receipt_long_outlined,
            onTap: () => _open(context, ExpensesScreen(
              repository: RemoteExpenseRepository.shared,
              onNavigationSelected: onTabSelected,
              onNotificationTap: () => onNotReady?.call('Notifications'),
              onProfileTap: () => _openProfile(context),
            ))),
          const SizedBox(height: 20),
          ],
          _tile(context,
            key: const Key('open-reminders'),
            title: 'Reminders',
            icon: Icons.notifications_active_outlined,
            onTap: () => _open(context, RemindersScreen(
              repository: RemoteReminderRepository.shared,
              onNavigationSelected: onTabSelected,
              onNotificationTap: () => _open(context, const NotificationInboxScreen()),
              onProfileTap: () => _openProfile(context),
            ))),
          const SizedBox(height: 20),
          if (MobileAuthRepository.shared.isSignedIn) ...[
            _tile(context,
              key: const Key('open-my-signature'),
              title: 'Signatures',
              icon: Icons.draw_outlined,
              onTap: () => _open(context, const MySignatureScreen())),
            const SizedBox(height: 20),
            if (ActiveCompanySession.companyId != null) ...[
              _tile(context,
                key: const Key('open-default-texts'),
                title: 'Default Texts',
                icon: Icons.description_outlined,
                onTap: () => _open(context, const DefaultTextsScreen())),
              const SizedBox(height: 20),
            ],
          ],
          if (ActiveCompanySession.isOwner && ActiveCompanySession.companyId != null) ...[
            _tile(context, key: const Key('open-qr-billing'), title: 'QR-Billing', icon: Icons.qr_code_2_rounded, onTap: () => _open(context, const QrBillingScreen())),
            const SizedBox(height: 20),
          ],
          if (ActiveCompanySession.isOwner) ...[
          _tile(context,
            key: const Key('open-subscription'),
            title: 'Subscription',
            icon: Icons.workspace_premium_outlined,
            onTap: () => _open(context, SubscriptionOverviewScreen(
              repository: RemoteSubscriptionRepository(),
              onNavigationSelected: onTabSelected,
              onNotificationTap: () => onNotReady?.call('Notifications'),
              onProfileTap: () => _openProfile(context),
            ))),
          ],
        ],
      ),
    ),
  ));

  Widget _tile(BuildContext context, {required Key key,
    required String title, required IconData icon, required VoidCallback onTap}) => ProfileSettingsActionCard(
      key: key, icon: icon, title: AppStrings.of(context).tr(title),
      subtitle: AppStrings.of(context).tr(const {
        'Profile & Settings':'Personal and business information',
        'Quotes':'Create and manage quotations',
        'Invoices':'Manage invoices and payments',
        'Expenses':'Track business expenses',
        'Reminders':'Manage upcoming tasks',
        'Signatures':'Manage saved signatures',
        'Default Texts':'Manage document templates',
        'QR-Billing':'Manage payment QR details',
        'Subscription':'Manage your subscription',
      }[title] ?? title), onTap: onTap);
}
