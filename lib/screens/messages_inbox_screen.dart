import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/notification_service.dart';
import '../utils/message_date.dart';
import 'conversation_screen.dart';
import 'notifications_screen.dart';
import 'bundle_order_details_screen.dart';
import 'orders_offers_screen.dart';

/// Messages and notifications in one place: two tabs under the bottom-nav
/// الرسائل destination. Tab 0 is the conversation list (the default);
/// tab 1 is the notifications list. Orders and offers live in
/// OrdersOffersScreen.
class MessagesInboxScreen extends StatefulWidget {
  const MessagesInboxScreen({super.key, this.initialTab = 0});

  /// Which tab to show first: 0 = الرسائل, 1 = الإشعارات.
  final int initialTab;

  /// Switch the tab of the mounted inbox, if one is mounted. Used by the
  /// shell when a push notification is tapped.
  static void showTab(int index) => _showTabHandler?.call(index);

  static void Function(int index)? _showTabHandler;

  @override
  State<MessagesInboxScreen> createState() => _MessagesInboxScreenState();
}

class _MessagesInboxScreenState extends State<MessagesInboxScreen>
    with SingleTickerProviderStateMixin {
  final _client = Supabase.instance.client;
  final _notificationService = NotificationService();
  late final TabController _tabs;
  late Future<List<Map<String, dynamic>>> _conversations;

  /// Cached once: creating a realtime stream inside build() resubscribes on
  /// every rebuild and can throw on duplicate channel topics, blanking the
  /// whole screen. Counts must never be able to take the screen down.
  late final Stream<List<Map<String, dynamic>>> _notificationsStream;

  String? get _userId => _client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    MessagesInboxScreen._showTabHandler = (index) {
      if (mounted) _tabs.animateTo(index.clamp(0, 1));
    };
    _notificationsStream = _safeNotificationsStream();
    _reload();
  }

  @override
  void dispose() {
    MessagesInboxScreen._showTabHandler = null;
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    _conversations = _loadConversations();
  }

  Stream<List<Map<String, dynamic>>> _safeNotificationsStream() {
    try {
      return _notificationService.watchNotifications();
    } catch (_) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
  }

  /// Defensive parse: embedded rows are not guaranteed to be
  /// Map<String, dynamic> in every payload shape; a bad cast here used to
  /// throw inside builders and blank the screen.
  List<Map<String, dynamic>> _messagesOf(Map<String, dynamic> row) {
    final raw = row['messages'];
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<List<Map<String, dynamic>>> _attachOtherMemberNames(
    List<dynamic> rawRows,
  ) async {
    final rows = rawRows.cast<Map<String, dynamic>>();
    final otherMemberIds = rows
        .map((row) => row['buyer_id'] == _userId
            ? row['seller_id']?.toString()
            : row['buyer_id']?.toString())
        .whereType<String>()
        .toSet()
        .toList();

    if (otherMemberIds.isEmpty) return [];

    final profiles = await _client
        .from('member_public_profiles')
        .select('id,first_name')
        .inFilter('id', otherMemberIds);
    final names = <String, String?>{
      for (final profile in profiles)
        if (profile['id'] != null)
          profile['id'].toString(): profile['first_name']?.toString(),
    };

    return rows.map((row) {
      final otherId = row['buyer_id'] == _userId
          ? row['seller_id']?.toString()
          : row['buyer_id']?.toString();
      return {
        ...row,
        '_other_member_name': names[otherId],
      };
    }).toList();
  }

  Future<List<Map<String, dynamic>>> _loadConversations() async {
    if (_userId == null) return const [];
    final rows = await _client.from('conversations')
        .select('id,product_id,buyer_id,seller_id,created_at,products(title),messages(body,created_at,sender_id,read_at)')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

  int _unreadIn(Map<String, dynamic> row) {
    try {
      return _messagesOf(row)
          .where((m) =>
              m['sender_id']?.toString() != _userId && m['read_at'] == null)
          .length;
    } catch (_) {
      return 0;
    }
  }

  Widget _countBadge(int count) {
    if (count <= 0) return const SizedBox.shrink();
    // Do not set Container.alignment here: it makes the badge expand to
    // fill the tab / ListTile trailing area, turning the small count
    // into a tall red bar and squeezing the conversation title away.
    return Container(
      key: const ValueKey('messages-count-badge'),
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.error,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onError,
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _tabLabel(String label, int count) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          if (count > 0) ...[const SizedBox(width: 6), _countBadge(count)],
        ],
      );

  String _otherMemberName(Map<String, dynamic> row) {
    final name = row['_other_member_name'] as String?;
    return name?.trim().isNotEmpty == true
        ? name!.trim()
        : AppStrings.of(context)!.memberFallback;
  }

  Future<void> _refresh() async {
    setState(() {
      _reload();
    });
    await _conversations;
  }

  String _productTitle(Map<String, dynamic> row) {
    final product = row['products'];
    if (product is Map && product['title'] is String) return product['title'] as String;
    return AppStrings.of(context)!.productFallback;
  }

  String _date(dynamic value) {
    if (value is! String) return '';
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return '';
    return formatMessageDate(
      date,
      Localizations.localeOf(context).languageCode,
    );
  }

  Future<void> _markAllNotificationsRead() async {
    try {
      await _notificationService.markAllAsRead();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context)!.notificationsUpdateError)),
      );
    }
  }

  /// Route notifications to the screen that owns the referenced item.
  /// Stay on the notifications tab: pushing the target above the inbox
  /// means back returns to this tab with its scroll position intact,
  /// instead of landing on the messages tab.
  /// The orders screen resolves the correct tab from the actual participants;
  /// notification type alone is ambiguous for counteroffers and expiries.
  void _openNotificationFromTab(Map<String, dynamic> row) {
    final rawData = row['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final bundleOrderId = data['bundle_order_id']?.toString();
    if (bundleOrderId != null && bundleOrderId.isNotEmpty) {
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => BundleOrderDetailsScreen(bundleOrderId: bundleOrderId),
            ),
          )
          .then((_) => _refresh());
      return;
    }

    final orderId = data['order_id']?.toString();
    final offerId = data['offer_id']?.toString();
    if ((orderId != null && orderId.isNotEmpty) ||
        (offerId != null && offerId.isNotEmpty)) {
      final isOffer = orderId == null || orderId.isEmpty;
      final targetId = isOffer ? offerId : orderId;
      if (targetId == null || targetId.isEmpty) return;
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => OrdersOffersScreen(
                targetTransactionId: targetId,
                targetIsOffer: isOffer,
              ),
            ),
          )
          .then((_) => _refresh());
      return;
    }

    final conversationId = data['conversation_id']?.toString();
    if (conversationId == null || conversationId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ConversationScreen(conversationId: conversationId)),
    ).then((_) => _refresh());
  }

  /// Vinted-style empty state: big centered 3D illustration, bold title,
  /// grey subtitle, generous spacing.
  Widget _empty() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 110),
          const Center(child: KenzaAssetIcon('assets/message.png', size: 96)),
          const SizedBox(height: 24),
          Center(
            child: Text(
              AppStrings.of(context)!.messagesEmptyTitle,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              AppStrings.of(context)!.messagesEmptySubtitle,
              style: TextStyle(
                fontSize: 15,
                color: Theme.of(context).hintColor,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );

  Widget _loadList(
    Future<List<Map<String, dynamic>>> future,
    Widget Function(List<Map<String, dynamic>>) content,
  ) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 80),
              Center(child: Text(AppStrings.of(context)!.inboxLoadError)),
              Center(child: TextButton(onPressed: _refresh, child: Text(AppStrings.of(context)!.retryAction))),
            ],
          );
        }
        return content(snapshot.data ?? []);
      },
    );
  }

  Widget _conversationList(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return _empty();
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final row = rows[index];
        final messages = _messagesOf(row);
        messages.sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
        // Image-only messages have an empty body; show the generic
        // preview instead of a blank line (the image column is not
        // selected here so the inbox keeps working before the
        // conversation-images migration reaches PROD).
        final lastBody = messages.isEmpty
            ? null
            : messages.first['body']?.toString().trim();
        final preview = messages.isEmpty
            ? AppStrings.of(context)!.startConversationShort
            : (lastBody == null || lastBody.isEmpty
                ? AppStrings.of(context)!.messagePreviewFallback
                : lastBody);
        final unread = _unreadIn(row);
        return ListTile(
          tileColor: unread > 0
              ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35)
              : null,
          leading: CircleAvatar(
            radius: 24,
            child: KenzaAssetIcon('assets/message.png', size: 24),
          ),
          title: Text(
            _otherMemberName(row),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w500),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                preview,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400),
              ),
              Text(
                _productTitle(row),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).hintColor,
                ),
              ),
            ],
          ),
          trailing: SizedBox(
            width: 108,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    _date(messages.isEmpty ? row['created_at'] : messages.first['created_at']),
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w400,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (unread > 0) ...[const SizedBox(height: 4), _countBadge(unread)],
              ],
            ),
          ),
          onTap: () async {
            if (unread > 0) {
              try {
                await _client
                    .from('messages')
                    .update({'read_at': DateTime.now().toUtc().toIso8601String()})
                    .eq('conversation_id', row['id'] as String)
                    .neq('sender_id', _userId ?? '')
                    .isFilter('read_at', null);
              } catch (_) {}
            }
            if (!context.mounted) return;
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ConversationScreen(conversationId: row['id'] as String)),
            );
            _refresh();
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: AnimatedBuilder(
          animation: _tabs,
          builder: (context, _) => Text(
            _tabs.index == 1 ? strings.notificationsTitle : strings.messagesTab,
          ),
        ),
        actions: [
          AnimatedBuilder(
            animation: _tabs,
            builder: (context, _) => _tabs.index == 1
                ? TextButton(
                    onPressed: _markAllNotificationsRead,
                    child: Text(strings.readAll),
                  )
                : const SizedBox.shrink(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(kTextTabBarHeight),
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _notificationsStream,
            builder: (context, notifSnapshot) {
              var unreadNotifications = 0;
              try {
                unreadNotifications = (notifSnapshot.data ?? const [])
                    .where((n) => n['is_read'] != true)
                    .length;
              } catch (_) {
                unreadNotifications = 0;
              }
              return FutureBuilder<List<Map<String, dynamic>>>(
                future: _conversations,
                builder: (context, convSnapshot) {
                  var unreadMessages = 0;
                  try {
                    unreadMessages = (convSnapshot.data ?? const [])
                        .fold<int>(0, (sum, row) => sum + _unreadIn(row));
                  } catch (_) {
                    unreadMessages = 0;
                  }
                  return TabBar(
                    controller: _tabs,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                    labelStyle:
                        const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    unselectedLabelStyle: const TextStyle(fontSize: 12),
                    tabs: [
                      Tab(child: _tabLabel(strings.messagesTab, unreadMessages)),
                      Tab(
                        child: _tabLabel(
                          strings.notificationsTitle,
                          unreadNotifications,
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            child: _loadList(_conversations, _conversationList),
          ),
          NotificationsList(onNotificationSelected: _openNotificationFromTab),
        ],
      ),
    );
  }
}
