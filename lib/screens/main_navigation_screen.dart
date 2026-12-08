import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../services/marketplace_service.dart';
import '../services/notification_service.dart';
import 'categories_screen.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import '../widgets/kenza_asset_icon.dart';
import 'messages_inbox_screen.dart';
import 'conversation_screen.dart';
import 'product_form_screen.dart';
import 'profile_screen.dart';

/// Persistent top-level navigation for the marketplace.
///
/// Each tab owns a nested Navigator so pages pushed from that tab keep the
/// shared bottom navigation visible.
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  static Future<void> Function(String?, {bool showNotifications})? _notificationMessageHandler;

  /// Public entry point used by notification taps to open the Messages tab.
  /// With [showNotifications], the Messages screen opens on its الإشعارات
  /// tab instead of the conversation list.
  static Future<void> openMessagesFromNotification({String? conversationId, bool showNotifications = false}) async {
    await _notificationMessageHandler?.call(conversationId, showNotifications: showNotifications);
  }

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _selectedIndex = 0;
  int _returnIndex = 0;
  int _messagesInitialTab = 0;
  bool _openingSell = false;
  final _notificationService = NotificationService();
  late Stream<List<Map<String, dynamic>>> _notificationStream;

  /// Cached once per auth state: _messagesIcon runs for both icon and
  /// selectedIcon on every build, and creating realtime streams there
  /// resubscribes duplicate channel topics and can throw.
  late Stream<List<Map<String, dynamic>>> _messagesStream;
  Future<int> _ordersActionCount = Future.value(0);
  late final StreamSubscription<AuthState> _authSubscription;
  late final List<GlobalKey<NavigatorState>> _navigatorKeys;

  @override
  void initState() {
    super.initState();
    MainNavigationScreen._notificationMessageHandler = _openMessagesFromNotification;
    _navigatorKeys = List.generate(5, (_) => GlobalKey<NavigatorState>());
    _notificationStream = _currentNotificationStream();
    _messagesStream = _currentMessagesStream();
    _ordersActionCount = _loadOrdersActionCount();
    // Refresh the signed-in user's public "last active" timestamp
    // (best-effort; failures are silent).
    MarketplaceService().touchLastActive().catchError((_) {});
    _authSubscription =
        Supabase.instance.client.auth.onAuthStateChange.listen((state) {
      if (!mounted) return;
      setState(() {
        _notificationStream = _currentNotificationStream();
        _messagesStream = _currentMessagesStream();
        _ordersActionCount = _loadOrdersActionCount();
        _messagesInitialTab = 0;
        if (state.session == null) {
          _selectedIndex = 0;
          // Recreate the authenticated tab navigators so a later sign-in
          // starts with fresh inbox/profile pages.
          _navigatorKeys[3] = GlobalKey<NavigatorState>();
          _navigatorKeys[4] = GlobalKey<NavigatorState>();
        } else {
          _navigatorKeys[3] = GlobalKey<NavigatorState>();
          _navigatorKeys[4] = GlobalKey<NavigatorState>();
          MarketplaceService().touchLastActive().catchError((_) {});
        }
      });
    });
  }

  @override
  void dispose() {
    MainNavigationScreen._notificationMessageHandler = null;
    _authSubscription.cancel();
    super.dispose();
  }

  Stream<List<Map<String, dynamic>>> _currentNotificationStream() {
    return Supabase.instance.client.auth.currentUser == null
        ? Stream.value(const <Map<String, dynamic>>[])
        : _notificationService.watchNotifications();
  }

  Stream<List<Map<String, dynamic>>> _currentMessagesStream() {
    if (Supabase.instance.client.auth.currentUser == null) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
    try {
      return Supabase.instance.client
          .from('messages')
          .stream(primaryKey: ['id']);
    } catch (_) {
      return Stream.value(const <Map<String, dynamic>>[]);
    }
  }

  /// Messages tab icon badge = unread notifications + unread messages,
  /// matching the two tab counts inside the inbox.
  Widget _messagesIcon(double iconSize) {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _messagesStream,
      builder: (context, messageSnapshot) {
        final unreadMessages = (messageSnapshot.data ?? const [])
            .where((m) => m['sender_id'] != userId && m['read_at'] == null)
            .length;
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: _notificationStream,
          builder: (context, snapshot) {
            final unreadCount = unreadMessages +
                (snapshot.data ?? const [])
                    .where((notification) => notification['is_read'] != true)
                    .length;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            KenzaAssetIcon('assets/icons/message_icon.png', size: iconSize, scale: 1.0),
            if (unreadCount > 0)
              PositionedDirectional(
                top: -4,
                end: -6,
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
            );
          },
        );
      },
    );
  }

  /// Count of orders/offers waiting for my action, for the account-tab badge
  /// (orders live under the account tab; there is no orders destination).
  Future<int> _loadOrdersActionCount() async {
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) return 0;
    try {
      final results = await Future.wait([
        client.from('product_offers').select('id').eq('seller_id', userId).eq('status', 'pending'),
        client.from('product_offers').select('id').eq('buyer_id', userId).eq('status', 'pending').not('counter_price', 'is', null),
        client.from('product_orders').select('id').eq('seller_id', userId).eq('status', 'pending'),
        client.from('product_orders').select('id').eq('buyer_id', userId).eq('status', 'accepted').eq('payment_status', 'unpaid'),
        client.from('product_orders').select('id').eq('buyer_id', userId).eq('status', 'delivered'),
      ]);
      var count = results.fold<int>(0, (sum, rows) => sum + rows.length);
      try {
        final bundles = await client
            .from('bundle_orders')
            .select('id')
            .eq('seller_id', userId)
            .eq('status', 'pending');
        count += bundles.length;
      } catch (_) {
        // Bundle tables may not exist on every environment yet.
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  Widget _accountIcon(double iconSize) {
    return FutureBuilder<int>(
      future: _ordersActionCount,
      builder: (context, snapshot) {
        final count = snapshot.data ?? 0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            KenzaAssetIcon('assets/icons/profile_icon.png', size: iconSize, scale: 1.0),
            if (count > 0)
              PositionedDirectional(
                top: -4,
                end: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.error,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onError,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<bool> _ensureSignedIn() async {
    if (Supabase.instance.client.auth.currentUser != null) return true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const FractionallySizedBox(
        heightFactor: 0.94,
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          child: LoginScreen(),
        ),
      ),
    );

    return mounted && Supabase.instance.client.auth.currentUser != null;
  }

  Future<void> _openSell() async {
    // Reuse the current form only while it is still on the Sell tab's stack.
    // A stale flag must never prevent the user from reopening Add Product.
    final sellNavigator = _navigatorKeys[2].currentState;
    if (sellNavigator?.canPop() == true) {
      if (mounted) setState(() => _selectedIndex = 2);
      return;
    }

    // Avoid opening multiple sign-in sheets/routes from rapid repeated taps.
    if (_openingSell) return;
    _openingSell = true;

    try {
      if (!await _ensureSignedIn() || !mounted) return;

      final navigator = _navigatorKeys[2].currentState;
      if (navigator == null) return;

      setState(() => _selectedIndex = 2);
      await navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => const ProductFormScreen()),
      );
    } finally {
      _openingSell = false;
      if (mounted) {
        setState(() => _selectedIndex = _returnIndex);
      }
    }
  }

  Future<void> _openMessagesFromNotification(String? conversationId, {bool showNotifications = false}) async {
    if (!await _ensureSignedIn() || !mounted) return;

    setState(() {
      _returnIndex = 3;
      _selectedIndex = 3;
      // Fresh inbox builds (first visit, or after the tab navigator keys
      // are recreated) start on the requested tab.
      _messagesInitialTab = showNotifications ? 1 : 0;
    });

    final navigator = _navigatorKeys[3].currentState;
    if (navigator == null) return;

    // Keep the inbox as the root of the Messages tab and open the selected
    // conversation inside that tab, not on the app-level navigator.
    navigator.popUntil((route) => route.isFirst);
    if (showNotifications) {
      // Already-mounted inbox switches tabs; a fresh one starts there via
      // _messagesInitialTab above.
      MessagesInboxScreen.showTab(1);
      return;
    }
    if (conversationId == null || conversationId.isEmpty) return;

    MessagesInboxScreen.showTab(0);
    await navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(conversationId: conversationId),
      ),
    );
  }

  Future<void> _selectDestination(int index) async {
    if (index == 2) {
      await _openSell();
      return;
    }

    if (index == 3 || index == 4) {
      if (!await _ensureSignedIn() || !mounted) return;
    }

    if (mounted) {
      setState(() {
        _ordersActionCount = _loadOrdersActionCount();
        _returnIndex = index;
        _selectedIndex = index;
        // A normal tap on the Messages destination starts fresh builds on
        // the conversation list; the mounted inbox keeps its own tab.
        if (index == 3) _messagesInitialTab = 0;
      });
    }
  }

  Widget _tabNavigator(int index, Widget initialPage) {
    return Navigator(
      key: _navigatorKeys[index],
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) => initialPage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context)!;
    final signedIn = Supabase.instance.client.auth.currentUser != null;
    // Keep the bottom navigation usable with Android's large-font settings.
    // At larger scales, show only the selected label to avoid five labels
    // competing for the narrow width of each destination.
    final textScaler = MediaQuery.textScalerOf(context);
    final textScale = textScaler.scale(1.0);
    final languageCode = Localizations.localeOf(context).languageCode;
    final labelSize = languageCode == 'ar' ? 12.0 : 10.5;
    final scaledLabelSize = textScaler.scale(labelSize);
    final iconSize = textScale >= 1.2 ? 28.0 : 36.0;
    final navigationBarHeight = math.max(
      92.0,
      iconSize + (scaledLabelSize * 1.3) + 36.0,
    ).toDouble();
    final destinations = <Widget>[
      _tabNavigator(0, const HomeScreen()),
      _tabNavigator(1, const CategoriesScreen()),
      _tabNavigator(2, const SizedBox.shrink()),
      _tabNavigator(
        3,
        signedIn ? MessagesInboxScreen(initialTab: _messagesInitialTab) : const SizedBox.shrink(),
      ),
      _tabNavigator(
        4,
        signedIn ? const ProfileScreen() : const SizedBox.shrink(),
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: destinations,
      ),
      bottomNavigationBar: NavigationBar(
        height: navigationBarHeight,
        backgroundColor: Theme.of(context).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: Colors.transparent,
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectDestination,
        labelBehavior: textScale >= 1.3
            ? NavigationDestinationLabelBehavior.onlyShowSelected
            : NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: labelSize,
            height: 1.0,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        destinations: [
          NavigationDestination(
            icon: KenzaAssetIcon('assets/icons/home_icone.png', size: iconSize, scale: 1.0),
            selectedIcon: KenzaAssetIcon('assets/icons/home_icone.png', size: iconSize, scale: 1.0),
            label: strings.mainHome,
          ),
          NavigationDestination(
            icon: KenzaAssetIcon('assets/icons/discover_icon.png', size: iconSize, scale: 1.0),
            selectedIcon: KenzaAssetIcon('assets/icons/discover_icon.png', size: iconSize, scale: 1.0),
            label: strings.discoverTitle,
          ),
          NavigationDestination(
            icon: KenzaAssetIcon('assets/icons/Add_icon.png', size: iconSize, scale: 1.0),
            selectedIcon: KenzaAssetIcon('assets/icons/Add_icon.png', size: iconSize, scale: 1.0),
            label: strings.addProduct,
          ),
          NavigationDestination(
            icon: _messagesIcon(iconSize),
            selectedIcon: _messagesIcon(iconSize),
            label: strings.messages,
          ),
          NavigationDestination(
            icon: _accountIcon(iconSize),
            selectedIcon: _accountIcon(iconSize),
            label: strings.accountTab,
          ),
        ],
      ),
    );
  }
}
