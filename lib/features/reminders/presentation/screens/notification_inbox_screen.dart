import '../../../../core/navigation/sign2digital_navigation.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../data/remote_notification_repository.dart';
import '../../services/m20_push_coordinator.dart';
import 'reminders_screen.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../documents/data/remote_document_repository.dart';
import '../../../documents/presentation/screens/document_details_screen.dart';
import '../../../invoices/data/remote_invoice_repository.dart';
import '../../../invoices/presentation/screens/invoice_details_screen.dart';

/// M20 inbox, using the existing Sign2Digital header/card dimensions and colors.
/// Displays only real company-scoped Laravel notifications; permission is handled at startup.
class NotificationInboxScreen extends StatefulWidget {
  const NotificationInboxScreen({super.key, this.repository, this.initialNotificationId});
  final RemoteNotificationRepository? repository;
  final int? initialNotificationId;

  @override
  State<NotificationInboxScreen> createState() => _NotificationInboxScreenState();
}

class _NotificationInboxScreenState extends State<NotificationInboxScreen> {
  RemoteNotificationRepository get _repository =>
      widget.repository ?? RemoteNotificationRepository.shared;
  NotificationInboxSnapshot? _snapshot;
  bool _loading = true, _busy = false;
  String? _error;
  int? _pendingOpenId;
  bool _openingDocument = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _pendingOpenId = widget.initialNotificationId;
    _load();
    M20PushCoordinator.shared.inboxChanges.addListener(_onNewPush);
  }

  @override
  void dispose() {
    M20PushCoordinator.shared.inboxChanges.removeListener(_onNewPush);
    super.dispose();
  }

  void _onNewPush() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    final company = ActiveCompanySession.companyId;
    setState(() { _loading = true; _error = null; });
    try {
      final result = await _repository.list();
      if (mounted && generation == _loadGeneration &&
          company == ActiveCompanySession.companyId) {
        setState(() { _snapshot = result; _loading = false; });
        final pending = _pendingOpenId;
        _pendingOpenId = null;
        if (pending != null) {
          for (final item in result.records) {
            if (item.id == pending && ['signed_quote','invoice'].contains(item.linkType) &&
                item.companyId == ActiveCompanySession.companyId) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && ModalRoute.of(context)?.isCurrent == true) _open(item);
              });
              break;
            }
          }
        }
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          if (company != ActiveCompanySession.companyId) _snapshot = null;
          _loading = false;
          _error = 'Unable to load notifications. Tap to retry.';
        });
      }
    }
  }

  Future<void> _change(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: LocalizedUiText('Unable to update notifications.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(InAppNotification item) async {
    if (!item.isRead) {
      await _change(() => _repository.markRead(item.id));
    }
    if (!mounted || item.linkId == null ||
        item.companyId != ActiveCompanySession.companyId) return;
    if (item.linkType == 'signed_quote') {
      if (_openingDocument || item.linkId! < 1) return;
      _openingDocument = true;
      try {
        final id = 'signed-${item.linkId}';
        final repository = RemoteDocumentRepository.shared;
        final record = await repository.details(id);
        if (!mounted || item.companyId != ActiveCompanySession.companyId) return;
        if (record.id != id) return;
        await Sign2DigitalNavigation.open<void>(context, DocumentDetailsScreen(
          documentId: id, document: record, loadDocument: repository.details,
          loadSignedPdf: repository.downloadPdf,
        ));
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: LocalizedUiText('Unable to load document.')),
        );
      } finally {
        _openingDocument = false;
      }
      if (mounted) _load();
      return;
    }
    if (item.linkType == 'invoice') {
      if (_openingDocument || item.linkId! < 1) return;
      _openingDocument = true;
      try {
        final repository = RemoteInvoiceRepository.shared;
        final invoice = await repository.invoiceDetail('invoice-${item.linkId}');
        if (!mounted || item.companyId != ActiveCompanySession.companyId) return;
        await Sign2DigitalNavigation.open<void>(context, InvoiceDetailsScreen(invoice: invoice, repository: repository, fromDocuments: true));
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: LocalizedUiText('Unable to load document.')));
      } finally { _openingDocument = false; }
      if (mounted) _load();
      return;
    }
    if (item.linkType != 'reminder') return;
    // The reminder destination independently checks the active company and
    // signed-in user's ownership; link metadata never grants authorization.
    await Sign2DigitalNavigation.push(context,MaterialPageRoute<void>(
      builder: (_) => const RemindersScreen(),
    ));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final unread = {'fr': 'non lues', 'de': 'ungelesen', 'it': 'non lette'}[language] ?? 'unread';
    final rows = _snapshot?.records ?? const <InAppNotification>[];
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(child: Column(children: [
        Sign2DigitalHeader(
          translateTitle: true, title: 'Notifications',
          onBack: () => Navigator.of(context).maybePop(),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
          child: Row(children: [
            Expanded(child: Text(
              '${_snapshot?.unreadCount ?? 0} $unread',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                  fontWeight: FontWeight.w600, color: AppColors.dark),
            )),
            TextButton(
              onPressed: _busy || rows.isEmpty ? null :
                () => _change(_repository.markAllRead),
              child: const LocalizedUiText('Mark all read'),
            ),
            IconButton(
              key: const Key('notifications-refresh'),
              tooltip: 'Refresh notifications',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh, color: AppColors.primary),
            ),
          ]),
        ),
        Expanded(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                ? Center(child: TextButton(
                    onPressed: _load, child: Text(_error!)))
                : rows.isEmpty
                  ? const Center(child: LocalizedUiText('No notifications',
                      style: TextStyle(fontFamily: 'Inter',
                          color: AppColors.placeholder)))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
                        itemCount: rows.length,
                        separatorBuilder: (_, index) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final item = rows[index];
                          return Material(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(10),
                            child: ListTile(
                              key: Key('notification-${item.id}'),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color:
                                  AppColors.lightBorder),
                              ),
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFE3ECF0),
                                child: Icon(Icons.notifications_none,
                                  color: AppColors.primary),
                              ),
                              title: Text(item.title,
                                style: TextStyle(
                                  fontFamily: 'Inter', fontSize: 15,
                                  color: AppColors.dark,
                                  fontWeight: item.isRead
                                      ? FontWeight.w500 : FontWeight.w700,
                                )),
                              subtitle: Text(item.body,
                                style: const TextStyle(
                                    fontFamily: 'Inter', fontSize: 13)),
                              onTap: () => _open(item),
                              trailing: IconButton(
                                key: Key('notification-dismiss-${item.id}'),
                                tooltip: 'Dismiss',
                                onPressed: _busy ? null : () => _change(
                                    () => _repository.dismiss(item.id)),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ))),
      ])),
    );
  }
}