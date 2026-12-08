import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';

import '../services/notification_service.dart';
import 'main_navigation_screen.dart';
import 'bundle_order_details_screen.dart';
import 'orders_offers_screen.dart';

/// The notifications list, shared by the standalone [NotificationsScreen]
/// route and the الإشعارات tab of the Messages screen.
///
/// Mark-as-read happens here. What happens after a tap is the caller's job:
/// [onNotificationSelected] receives the tapped row.
class NotificationsList extends StatefulWidget {
  const NotificationsList({super.key, required this.onNotificationSelected});

  final void Function(Map<String, dynamic> row) onNotificationSelected;

  @override
  State<NotificationsList> createState() => _NotificationsListState();
}

class _NotificationsListState extends State<NotificationsList> {
  final _service = NotificationService();
  late Stream<List<Map<String, dynamic>>> _notifications;

  @override
  void initState() {
    super.initState();
    _notifications = _service.watchNotifications();
  }

  Future<void> _openNotification(Map<String, dynamic> row) async {
    try {
      if (row['is_read'] != true) {
        await _service.markAsRead(row['id'] as String);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.notificationOpenError)),
      );
      return;
    }
    if (!mounted) return;
    widget.onNotificationSelected(row);
  }

  bool _isBundleNotification(Map<String, dynamic> row) {
    final rawData = row['data'];
    return rawData is Map && rawData['bundle_order_id'] != null;
  }

  Widget _icon(String? type, {bool isBundle = false}) {
    if (isBundle) {
      return KenzaAssetIcon('assets/orders.png', size: 24, scale: 1.3);
    }
    final asset = switch (type) {
      'new_message' => 'assets/message.png',
      'new_offer' || 'offer_accepted' || 'offer_rejected' =>
        'assets/icons/1795220047615-removebg-preview.png',
      'order_updated' || 'order_reminder' || 'order_expired' => 'assets/delivery.png',
      'new_order' || 'order_accepted' || 'order_rejected' || 'order_delivered' || 'order_completed' => 'assets/orders.png',
      _ => 'assets/notification.png',
    };
    return KenzaAssetIcon(asset, size: 24, scale: 1.3);
  }

  String _notificationTitle(Map<String, dynamic> row) {
    if (_isBundleNotification(row)) {
      final storedTitle = row['title']?.toString().trim();
      if (storedTitle != null && storedTitle.isNotEmpty) return storedTitle;
    }
    final strings = AppStrings.of(context)!;
    switch (row['type']?.toString()) {
      case 'new_message':
        return strings.notificationNewMessageTitle;
      case 'new_offer':
        return strings.notificationNewOfferTitle;
      case 'offer_accepted':
        return strings.notificationOfferAcceptedTitle;
      case 'offer_rejected':
        return strings.notificationOfferRejectedTitle;
      case 'new_order':
        return strings.notificationNewOrderTitle;
      case 'order_accepted':
        return strings.notificationOrderAcceptedTitle;
      case 'order_rejected':
        return strings.notificationOrderRejectedTitle;
      case 'order_delivered':
        return strings.notificationOrderDeliveredTitle;
      case 'order_completed':
        return strings.notificationOrderCompletedTitle;
      case 'order_updated':
        return strings.notificationOrderUpdatedTitle;
      case 'order_reminder':
        return strings.notificationOrderReminderTitle;
      case 'order_expired':
        return strings.notificationOrderExpiredTitle;
      default:
        return row['title']?.toString() ?? strings.newNotification;
    }
  }

  String _date(dynamic value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    if (date == null) return '';
    return '${date.day}/${date.month}/${date.year} - '
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _notifications,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(AppStrings.of(context)!.notificationsLoadError),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const KenzaAssetIcon('assets/notification.png', size: 96),
                  const SizedBox(height: 24),
                  Text(
                    AppStrings.of(context)!.notificationsEmptyTitle,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppStrings.of(context)!.notificationsEmptySubtitle,
                    style: TextStyle(
                      fontSize: 15,
                      color: Theme.of(context).hintColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final row = rows[index];
            final unread = row['is_read'] != true;
            return ListTile(
              tileColor: unread
                  ? Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.35)
                  : null,
              onTap: () => _openNotification(row),
              leading: CircleAvatar(
                backgroundColor: unread
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                child: _icon(
                  row['type']?.toString(),
                  isBundle: _isBundleNotification(row),
                ),
              ),
              title: Text(
                _notificationTitle(row),
                style: TextStyle(fontWeight: unread ? FontWeight.w800 : FontWeight.w500),
              ),
              subtitle: Text(
                "${row['body'] ?? ''}\n${_date(row['created_at'])}",
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
              isThreeLine: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (unread)
                    Icon(Icons.circle, size: 10, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 10),
                  const Icon(Icons.chevron_right),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Standalone notifications route. Push taps no longer open it — they open
/// the Messages tab on its الإشعارات tab instead — but the route is kept
/// so any existing deep link to it keeps working.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _service = NotificationService();

  Future<void> _markAllRead() async {
    try {
      await _service.markAllAsRead();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.notificationsUpdateError)),
      );
    }
  }

  Future<void> _openNotification(Map<String, dynamic> row) async {
    try {
      if (!mounted) return;
      final rawData = row['data'];
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : <String, dynamic>{};
      final bundleOrderId = data['bundle_order_id']?.toString();
      final conversationId = data['conversation_id']?.toString();
      final orderId = data['order_id']?.toString();
      final offerId = data['offer_id']?.toString();
      // Close the app-level notifications route before opening the target.
      final rootNavigator = Navigator.of(context, rootNavigator: true);
      rootNavigator.pop();
      if (bundleOrderId != null && bundleOrderId.isNotEmpty) {
        await rootNavigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => BundleOrderDetailsScreen(bundleOrderId: bundleOrderId),
          ),
        );
        return;
      }
      if ((orderId != null && orderId.isNotEmpty) ||
          (offerId != null && offerId.isNotEmpty)) {
        // Resolve the tab from the actual transaction participants.
        // Notification type alone is insufficient: a counteroffer is sent
        // as new_offer to the buyer, and expiry may notify both participants.
        final isOffer = orderId == null || orderId.isEmpty;
        final targetId = isOffer ? offerId : orderId;
        if (targetId == null || targetId.isEmpty) return;
        await rootNavigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => OrdersOffersScreen(
              targetTransactionId: targetId,
              targetIsOffer: isOffer,
            ),
          ),
        );
        return;
      }
      await MainNavigationScreen.openMessagesFromNotification(
        conversationId: conversationId,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.notificationOpenError)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppStrings.of(context)!.notificationsTitle),
        actions: [
          TextButton(
            onPressed: _markAllRead,
            child: Text(AppStrings.of(context)!.readAll),
          ),
        ],
      ),
      body: NotificationsList(onNotificationSelected: _openNotification),
    );
  }
}
