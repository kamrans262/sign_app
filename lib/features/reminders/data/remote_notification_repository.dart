import 'package:flutter/foundation.dart';
import '../../../core/services/active_company_session.dart';
import '../../../core/services/sign_api_client.dart';
import '../../auth/data/mobile_auth_repository.dart';

class InAppNotification {
  const InAppNotification({
    required this.id, required this.companyId,
    required this.title, required this.body,
    required this.createdAt, required this.isRead,
    this.linkType, this.linkId,
  });

  final int id, companyId;
  final String title, body;
  final DateTime createdAt;
  final bool isRead;
  final String? linkType;
  final int? linkId;
}

class NotificationInboxSnapshot {
  const NotificationInboxSnapshot(this.records, this.unreadCount);
  final List<InAppNotification> records;
  final int unreadCount;
}

/// In-app only; never assumes that a provider accepted or delivered a push.
class RemoteNotificationRepository {
  RemoteNotificationRepository({SignApiClient? api})
      : _api = api ?? MobileAuthRepository.shared.api;

  static final shared = RemoteNotificationRepository();
  static final changes = ValueNotifier<int>(0);
  final SignApiClient _api;

  int _company() {
    final id = ActiveCompanySession.companyId;
    if (id == null || id < 1) {
      throw const SignApiException('Select a company before opening notifications.');
    }
    return id;
  }

  void _check(int id) {
    if (ActiveCompanySession.companyId != id) {
      throw const SignApiException('Company changed during notifications.');
    }
  }

  static Map<String, dynamic> _map(Object? raw) {
    if (raw is! Map) throw const SignApiException('Invalid notification response.');
    return Map<String, dynamic>.from(raw);
  }

  static int _int(Object? raw) =>
      raw is num ? raw.toInt() : int.tryParse(raw.toString()) ?? 0;

  /// Read the authoritative unread total without downloading the entire inbox.
  Future<int> unreadCount() async {
    final company = _company();
    final response = await _api.get('/api/v1/notifications',
      companyScoped: true, queryParameters: {
        'page': '1', 'per_page': '1', 'unread_only': '1', 'quote_links': '1',
      });
    _check(company);
    final raw = _map(response['data'])['unread_count'];
    final count = raw is int ? raw : int.tryParse(raw.toString());
    if (count == null || count < 0) {
      throw const SignApiException('Invalid unread notification count.');
    }
    return count;
  }

  Future<NotificationInboxSnapshot> list() async {
    final company = _company(), records = <InAppNotification>[];
    var unreadCount = 0;
    for (var page = 1; page <= 100; page++) {
      final response = await _api.get('/api/v1/notifications',
        companyScoped: true, queryParameters: {
          'page': page.toString(), 'per_page': '100', 'quote_links': '1',
        });
      _check(company);
      final data = _map(response['data']);
      final rows = data['records'];
      final lastPage = _int(data['last_page']);
      if (rows is! List || lastPage < page || lastPage > 100) {
        throw const SignApiException('Invalid notification list.');
      }
      if (page == 1) unreadCount = _int(data['unread_count']);
      for (final raw in rows) {
        final row = _map(raw);
        final id = _int(row['id']);
        if (id < 1 || _int(row['company_id']) != company ||
            _int(row['recipient_user_id']) < 1) {
          throw const SignApiException('Cross-company notification rejected.');
        }
        final date = DateTime.tryParse((row['created_at'] ?? '').toString());
        if (date == null) {
          throw const SignApiException('Invalid notification timestamp.');
        }
        final rawLinkType = row['link_type']?.toString();
        final linkId = _int(row['link_id']);
        // New server-side event types must not make the inbox unreadable.
        // Only known routes with valid IDs can be opened; destinations still
        // verify membership and document permissions independently.
        final linkType = linkId > 0 &&
            const ['reminder', 'signed_quote', 'invoice'].contains(rawLinkType)
                ? rawLinkType : null;
        records.add(InAppNotification(
          id: id, companyId: company,
          title: (row['title'] ?? '').toString(),
          body: (row['body'] ?? '').toString(),
          createdAt: date.toLocal(),
          isRead: row['read_at'] != null,
          linkType: linkType, linkId: linkType == null ? null : linkId,
        ));
      }
      if (page == lastPage) {
        return NotificationInboxSnapshot(records, unreadCount);
      }
    }
    throw const SignApiException('Notification pagination limit exceeded.');
  }

  Future<void> markRead(int id) async {
    if (id < 1) throw const SignApiException('Invalid notification.');
    final company = _company();
    await _api.post('/api/v1/notifications/$id/read',
      companyScoped: true);
    _check(company);
    changes.value++;
  }

  Future<void> markAllRead() async {
    final company = _company();
    await _api.post('/api/v1/notifications/read-all', companyScoped: true);
    _check(company);
    changes.value++;
  }

  Future<void> dismiss(int id) async {
    if (id < 1) throw const SignApiException('Invalid notification.');
    final company = _company();
    await _api.delete('/api/v1/notifications/$id',
      companyScoped: true);
    _check(company);
    changes.value++;
  }
}