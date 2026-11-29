import 'package:material_ui/material_ui.dart';
import '../widgets/kenza_asset_icon.dart';
import '../l10n/app_strings.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/notification_service.dart';
import 'conversation_screen.dart';
import 'notifications_screen.dart';

/// Messages only. Notifications live on their own screen, opened from the
/// bell in the AppBar. Orders and offers moved to OrdersOffersScreen.
class MessagesInboxScreen extends StatefulWidget {
  const MessagesInboxScreen({super.key});

  @override
  State<MessagesInboxScreen> createState() => _MessagesInboxScreenState();
}

class _MessagesInboxScreenState extends State<MessagesInboxScreen> {
  final _client = Supabase.instance.client;
  final _notificationService = NotificationService();
  late Future<List<Map<String, dynamic>>> _conversations;
  late Stream<List<Map<String, dynamic>>> _notificationStream;

  String get _userId => _client.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _notificationStream = _client.auth.currentUser == null
        ? Stream.value(const <Map<String, dynamic>>[])
        : _notificationService.watchNotifications();
    _reload();
  }

  void _reload() {
    _conversations = _loadConversations();
  }

  Future<List<Map<String, dynamic>>> _attachOtherMemberNames(
    List<dynamic> rawRows,
  ) async {
    final rows = rawRows.cast<Map<String, dynamic>>();
    final otherMemberIds = rows.map((row) {
      return row['buyer_id'] == _userId
          ? row['seller_id'] as String
          : row['buyer_id'] as String;
    }).toSet().toList();

    if (otherMemberIds.isEmpty) return [];

    final profiles = await _client
        .from('member_public_profiles')
        .select('id,first_name')
        .inFilter('id', otherMemberIds);
    final names = {
      for (final profile in profiles)
        profile['id'] as String: profile['first_name'] as String?,
    };

    return rows.map((row) {
      final otherId = row['buyer_id'] == _userId
          ? row['seller_id'] as String
          : row['buyer_id'] as String;
      return {
        ...row,
        '_other_member_name': names[otherId],
      };
    }).toList();
  }

  Future<List<Map<String, dynamic>>> _loadConversations() async {
    final rows = await _client.from('conversations')
        .select('id,product_id,buyer_id,seller_id,created_at,products(title),messages(body,created_at)')
        .or('buyer_id.eq.$_userId,seller_id.eq.$_userId')
        .order('created_at', ascending: false);
    return _attachOtherMemberNames(rows);
  }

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
    return '${date.day}/${date.month}/${date.year}';
  }

  /// Bell opening the standalone notifications screen, with the same
  /// unread-notifications badge the bottom-nav Messages tab shows
  /// (same stream, same unread count).
  Widget _notificationsBell() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _notificationStream,
      builder: (context, snapshot) {
        final unreadCount = (snapshot.data ?? const [])
            .where((notification) => notification['is_read'] != true)
            .length;
        return IconButton(
          tooltip: AppStrings.of(context)!.notificationsTitle,
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.notifications_outlined),
              if (unreadCount > 0)
                PositionedDirectional(
                  top: -4,
                  end: -4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.error,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      unreadCount > 99 ? '99+' : '$unreadCount',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onError,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          ),
        );
      },
    );
  }

  Widget _empty(String message) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 110),
          Icon(Icons.inbox_outlined, size: 48, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          Center(child: Text(message)),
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
    if (rows.isEmpty) return _empty(AppStrings.of(context)!.noConversations);
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final row = rows[index];
        final messages = (row['messages'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        messages.sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
        final preview = messages.isEmpty ? AppStrings.of(context)!.startConversationShort : (messages.first['body']?.toString() ?? AppStrings.of(context)!.messagePreviewFallback);
        return ListTile(
          leading: CircleAvatar(child: KenzaAssetIcon('assets/message.png', size: 24, scale: 1.3)),
          title: Text(_productTitle(row), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${_otherMemberName(row)} • $preview', maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text(_date(row['created_at']), style: Theme.of(context).textTheme.bodySmall),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ConversationScreen(conversationId: row['id'] as String)),
          ).then((_) => _refresh()),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(AppStrings.of(context)!.messagesTab),
        actions: [_notificationsBell()],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _loadList(_conversations, _conversationList),
      ),
    );
  }
}
