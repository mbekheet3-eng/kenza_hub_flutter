import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';

import '../services/notification_service.dart';
import '../utils/message_date.dart';
import 'conversation_screen.dart';
import 'bundle_order_details_screen.dart';
import 'orders_offers_screen.dart';
import 'product_detail_screen.dart';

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

class _NotificationsListState extends State<NotificationsList>
    with AutomaticKeepAliveClientMixin {
  // Keep the list (and its scroll position) alive while a target screen
  // pushed from a notification is open, and across tab switches.
  @override
  bool get wantKeepAlive => true;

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
      'new_offer' || 'offer_accepted' || 'offer_rejected' ||
      'auction_outbid' || 'auction_won' || 'auction_sold' ||
      'auction_lost' || 'auction_no_sale' || 'auction_ended' =>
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
      case 'auction_outbid':
        return strings.notificationAuctionOutbidTitle;
      case 'auction_won':
        return strings.notificationAuctionWonTitle;
      case 'auction_sold':
        return strings.notificationAuctionSoldTitle;
      case 'auction_lost':
        return strings.notificationAuctionLostTitle;
      case 'auction_no_sale':
        return strings.notificationAuctionNoSaleTitle;
      case 'auction_ended':
        return strings.notificationAuctionEndedTitle;
      default:
        return row['title']?.toString() ?? strings.newNotification;
    }
  }

  String _date(dynamic value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    if (date == null) return '';
    return formatMessageDate(
      date,
      Localizations.localeOf(context).languageCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
          return ListView.builder(
            itemCount: 6,
            itemBuilder: (context, index) => ListTile(
              leading: CircleAvatar(
                backgroundColor:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              title: Container(
                height: 14,
                width: 160,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              subtitle: Container(
                height: 12,
                width: 220,
                margin: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          );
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
        // One row per event: exact duplicates (same type and target)
        // collapse to the latest, and new messages from one
        // conversation group into a single counted row.
        final seen = <String>{};
        final messageCounts = <String, int>{};
        final deduped = <Map<String, dynamic>>[];
        for (final row in rows) {
          final data = row['data'] is Map
              ? Map<String, dynamic>.from(row['data'] as Map)
              : const <String, dynamic>{};
          final type = row['type']?.toString() ?? '';
          if (type == 'new_message' &&
              row['is_read'] != true &&
              (data['conversation_id']?.toString().isNotEmpty ?? false)) {
            // Group only unread messages with a real conversation id;
            // read ones and keyless ones keep their own row.
            final conversationId = data['conversation_id'].toString();
            messageCounts[conversationId] =
                (messageCounts[conversationId] ?? 0) + 1;
            if (messageCounts[conversationId]! > 1) continue;
          } else if (type != 'new_message') {
            final target = data['order_id']?.toString() ??
                data['bundle_order_id']?.toString() ??
                data['offer_id']?.toString() ??
                row['id']?.toString() ??
                '';
            if (!seen.add('$type:$target')) continue;
          }
          deduped.add(row);
        }

        String dayHeader(DateTime date) {
          final now = DateTime.now();
          final day = DateTime(date.year, date.month, date.day);
          final today = DateTime(now.year, now.month, now.day);
          final diff = today.difference(day).inDays;
          final ar = Localizations.localeOf(context).languageCode == 'ar';
          if (diff == 0) return ar ? 'النهاردة' : 'Today';
          if (diff == 1) return ar ? 'أمس' : 'Yesterday';
          return formatMessageDate(
            date,
            Localizations.localeOf(context).languageCode,
          );
        }

        final items = <Widget>[];
        String? lastHeader;
        for (final row in deduped) {
          final created =
              DateTime.tryParse(row['created_at']?.toString() ?? '')
                  ?.toLocal();
          if (created != null) {
            final header = dayHeader(created);
            if (header != lastHeader) {
              lastHeader = header;
              items.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  header,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ));
            }
          }
          final unread = row['is_read'] != true;
          final type = row['type']?.toString() ?? '';
          final data = row['data'] is Map
              ? Map<String, dynamic>.from(row['data'] as Map)
              : const <String, dynamic>{};
          var title = _notificationTitle(row);
          var body = row['body']?.toString() ?? '';
          if (type == 'new_message' && unread) {
            final count =
                messageCounts[data['conversation_id']?.toString() ?? ''] ?? 1;
            if (count > 1) {
              title = Localizations.localeOf(context).languageCode == 'ar'
                  ? '$count رسايل جديدة'
                  : '$count new messages';
            }
          }
          if (type == 'order_expired') {
            // One canonical wording per event type, regardless of the
            // stored body variant.
            body = Localizations.localeOf(context).languageCode == 'ar'
                ? 'انتهت مهلة الحجز البالغة ٢٤ ساعة وتم إتاحة المنتج من جديد.'
                : 'The 24-hour hold expired and the product is available again.';
          }
          items.add(ListTile(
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
              child: _icon(type, isBundle: _isBundleNotification(row)),
            ),
            title: Text(
              title,
              style: TextStyle(
                  fontWeight: unread ? FontWeight.w800 : FontWeight.w500),
            ),
            subtitle: Text(
              body,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
            trailing: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _date(row['created_at']),
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).hintColor,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (unread)
                      Icon(Icons.circle,
                          size: 10,
                          color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 10),
                    Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right),
                  ],
                ),
              ],
            ),
          ));
          items.add(const Divider(height: 1));
        }
        return ListView(
          key: const PageStorageKey('kenza-notifications-list'),
          children: items,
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
      // Push the target above this route instead of popping it first,
      // so back returns to the notifications list at the same scroll
      // position the user left.
      final navigator = Navigator.of(context);
      if (bundleOrderId != null && bundleOrderId.isNotEmpty) {
        await navigator.push<void>(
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
        await navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => OrdersOffersScreen(
              targetTransactionId: targetId,
              targetIsOffer: isOffer,
            ),
          ),
        );
        return;
      }
      // Auction notes without an order (outbid / lost / no sale /
      // watched ending) open the product page and its auction panel.
      final auctionProductId = data['auction_id'] != null
          ? data['product_id']?.toString()
          : null;
      if (auctionProductId != null && auctionProductId.isNotEmpty) {
        await navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => ProductDetailScreen(productId: auctionProductId),
          ),
        );
        return;
      }
      if (conversationId == null || conversationId.isEmpty) return;
      await navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ConversationScreen(conversationId: conversationId),
        ),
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
