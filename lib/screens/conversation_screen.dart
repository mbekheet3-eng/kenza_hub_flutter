import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_strings.dart';
import '../services/marketplace_transaction_service.dart';
import '../utils/relative_time.dart';
import '../widgets/member_avatar.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _service = MarketplaceTransactionService();
  final _messageController = TextEditingController();
  bool _sending = false;
  late Stream<List<Map<String, dynamic>>> _messages;
  late Future<Map<String, dynamic>?> _otherMember;
  String? _otherMemberId;
  String? _productId;
  bool _blockedByMe = false;
  final Map<String, Future<String>> _imageUrls = {};

  String _t(String ar, String en, String fr) =>
      switch (Localizations.localeOf(context).languageCode) {
        'ar' => ar,
        'fr' => fr,
        _ => en,
      };

  @override
  void initState() {
    super.initState();
    _messages = _service.watchMessages(widget.conversationId);
    _otherMember = _loadOtherMemberProfile();
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _loadOtherMemberProfile() async {
    final client = Supabase.instance.client;
    final myId = client.auth.currentUser?.id;
    if (myId == null) return null;

    final conversation = await client
        .from('conversations')
        .select('buyer_id,seller_id,product_id')
        .eq('id', widget.conversationId)
        .maybeSingle();
    if (conversation == null) return null;

    final otherMemberId = conversation['buyer_id'] == myId
        ? conversation['seller_id'] as String
        : conversation['buyer_id'] as String;
    _otherMemberId = otherMemberId;
    _productId = conversation['product_id'] as String?;
    final blocked = await _service.hasBlocked(otherMemberId);
    if (mounted && blocked != _blockedByMe) {
      setState(() => _blockedByMe = blocked);
    }
    return client
        .from('member_public_profiles')
        .select('first_name,avatar_url')
        .eq('id', otherMemberId)
        .maybeSingle();
  }

  Future<void> _send() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      // Only this operation determines whether the message was sent.
      await _service.sendMessage(widget.conversationId, text);
      _messageController.clear();

      if (!mounted) return;

      // Incoming and outgoing messages are reflected by the realtime stream.
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${AppStrings.of(context)!.sendMessageFailed}')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendImage() async {
    if (_sending) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1800,
      maxHeight: 2200,
    );
    if (picked == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final bytes = await picked.readAsBytes();
      final extension = picked.name.contains('.')
          ? picked.name.split('.').last
          : 'jpg';
      await _service.sendImageMessage(
        widget.conversationId,
        bytes: bytes,
        fileExtension: extension,
        caption: _messageController.text,
      );
      _messageController.clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t(
            'إرسال الصور مش متاح لسه أو فشل، جرّب تاني',
            'Image sending is not available yet or failed, try again',
            "L'envoi d'images n'est pas encore disponible ou a échoué",
          )),
        ));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _blockOther() async {
    final otherId = _otherMemberId;
    if (otherId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('حظر المستخدم؟', 'Block this user?',
            'Bloquer cet utilisateur ?')),
        content: Text(_t(
          'مش هتقدروا تبعتوا رسائل لبعض بعد الحظر.',
          'You will no longer be able to message each other.',
          'Vous ne pourrez plus vous envoyer de messages.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('رجوع', 'Back', 'Retour')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('حظر', 'Block', 'Bloquer')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.blockUser(otherId);
      if (!mounted) return;
      setState(() => _blockedByMe = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('تم الحظر', 'User blocked', 'Utilisateur bloqué')),
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t(
          'الحظر مش متاح لسه، جرّب تاني بعدين',
          'Blocking is not available yet, try again later',
          "Le blocage n'est pas encore disponible",
        )),
      ));
    }
  }

  Future<void> _reportOther() async {
    final productId = _productId;
    if (productId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('إبلاغ عن المستخدم؟', 'Report this user?',
            'Signaler cet utilisateur ?')),
        content: Text(_t(
          'هيوصل بلاغك لفريق كنزا للمراجعة.',
          'Your report will go to the Kenza team for review.',
          "Votre signalement sera examiné par l'équipe Kenza.",
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('رجوع', 'Back', 'Retour')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('إبلاغ', 'Report', 'Signaler')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.reportConversationProduct(productId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('وصل بلاغك، شكرًا', 'Report sent, thank you',
            'Signalement envoyé, merci')),
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t(
          'البلاغ ما اتبعتش، يمكن فيه بلاغ مفتوح من قبل',
          'Report not sent; you may already have an open report',
          "Signalement non envoyé; un signalement est peut-être déjà ouvert",
        )),
      ));
    }
  }

  DateTime _createdAt(Map<String, dynamic> row) =>
      DateTime.tryParse(row['created_at'] as String? ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);

  void _showMessageDetails(BuildContext context, Map<String, dynamic> row) {
    final strings = AppStrings.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final sentAt =
        DateTime.tryParse(row['created_at'] as String? ?? '')?.toLocal();
    final dateText =
        sentAt == null ? '—' : DateFormat.yMMMMd(locale).format(sentAt);
    final timeText =
        sentAt == null ? '—' : DateFormat.jm(locale).format(sentAt);
    final relativeText =
        sentAt == null ? '' : formatRelativeTime(sentAt, strings);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.messageDetailsTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${strings.dateLabel}: $dateText'),
            const SizedBox(height: 8),
            Text('${strings.timeLabel}: $timeText'),
            if (relativeText.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                relativeText,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.close),
          ),
        ],
      ),
    );
  }

  Widget _bubbleContent(
      BuildContext context, Map<String, dynamic> row, bool mine) {
    final body = (row['body'] as String? ?? '').trim();
    final imagePath = row['image_storage_path'] as String?;
    final textStyle = TextStyle(
      color: mine
          ? Theme.of(context).colorScheme.onPrimaryContainer
          : Colors.black87,
    );
    if (imagePath == null || imagePath.isEmpty) {
      return Text(body, style: textStyle);
    }
    final urlFuture = _imageUrls.putIfAbsent(
        imagePath, () => _service.signedMessageImageUrl(imagePath));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FutureBuilder<String>(
            future: urlFuture,
            builder: (context, snapshot) {
              if (snapshot.hasData) {
                return Image.network(
                  snapshot.data!,
                  width: 220,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 220,
                    height: 140,
                    child: Icon(Icons.broken_image_outlined),
                  ),
                );
              }
              return const SizedBox(
                width: 220,
                height: 140,
                child: Center(child: CircularProgressIndicator()),
              );
            },
          ),
        ),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(body, style: textStyle),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final myId = Supabase.instance.client.auth.currentUser?.id;

    return Scaffold(
      appBar: AppBar(
        title: FutureBuilder<Map<String, dynamic>?>(
          future: _otherMember,
          builder: (context, snapshot) {
            final member = snapshot.data;
            final firstName = member?['first_name'] as String?;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MemberAvatar(
                  avatarUrl: member?['avatar_url'] as String?,
                  radius: 17,
                ),
                const SizedBox(width: 10),
                Text(
                  firstName?.isNotEmpty == true ? firstName! : AppStrings.of(context)!.conversationFallback,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            );
          },
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'block') _blockOther();
              if (value == 'report') _reportOther();
            },
            itemBuilder: (_) => [
              if (!_blockedByMe)
                PopupMenuItem(
                  value: 'block',
                  child: Text(_t('حظر المستخدم', 'Block user', 'Bloquer')),
                ),
              PopupMenuItem(
                value: 'report',
                child: Text(_t('إبلاغ', 'Report', 'Signaler')),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _messages,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Text('${AppStrings.of(context)!.conversationLoadFailed}: ${snapshot.error}'),
                  );
                }
                final rows = snapshot.data ?? [];
                if (rows.isEmpty) {
                  return Center(
                    child: Text(AppStrings.of(context)!.startConversationHint),
                  );
                }
                // Sort explicitly by time (oldest first) so the order never
                // depends on the order the stream delivers the rows.
                final sortedRows = rows.toList()
                  ..sort((a, b) => _createdAt(a).compareTo(_createdAt(b)));
                // Keep the newest message at the bottom and open the view there.
                final displayRows = sortedRows.reversed.toList(growable: false);
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(16),
                  itemCount: displayRows.length,
                  itemBuilder: (context, index) {
                    final row = displayRows[index];
                    final mine = row['sender_id'] == myId;
                    return Align(
                      alignment: mine
                          ? AlignmentDirectional.centerEnd
                          : AlignmentDirectional.centerStart,
                      child: GestureDetector(
                        onTap: () => _showMessageDetails(context, row),
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 300),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            // Sent messages use a tinted bubble so they stay
                            // visible on the white background; received
                            // messages are light grey.
                            color: mine
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: _bubbleContent(context, row, mine),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _sending || _blockedByMe ? null : _sendImage,
                    icon: const Icon(Icons.image_outlined),
                    tooltip: _t('إرسال صورة', 'Send image', 'Envoyer une image'),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: AppStrings.of(context)!.messageInputHint,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending || _blockedByMe ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
