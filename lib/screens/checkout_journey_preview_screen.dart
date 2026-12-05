import 'package:material_ui/material_ui.dart';

/// UI-only checkout journey. Every transition uses local demo state.
/// No Supabase, payment gateway, or shipping API is called from this screen.
class CheckoutJourneyPreviewScreen extends StatefulWidget {
  const CheckoutJourneyPreviewScreen({
    super.key,
    required this.productTitle,
    required this.productPrice,
  });

  final String productTitle;
  final double productPrice;

  @override
  State<CheckoutJourneyPreviewScreen> createState() =>
      _CheckoutJourneyPreviewScreenState();
}

enum _Step {
  checkout, sellerReview, paymentDue, paymentMethod, paymentResult,
  held, fulfilment, receipt, protection, claim, claimReview, completed, rejected,
}

class _CheckoutJourneyPreviewScreenState
    extends State<CheckoutJourneyPreviewScreen> {
  _Step _step = _Step.checkout;
  String _fulfilment = 'shipping';
  String _paymentMethod = 'card';
  bool _protection = false;
  bool _paymentFailed = false;
  String _claimReason = 'مخالف للصور';
  final _claimDetails = TextEditingController();
  final _paymentPhone = TextEditingController();

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String t(String ar, String en) => _ar ? ar : en;
  double get _shipping => _fulfilment == 'shipping' ? 70 : 0;
  double get _protectionFee => _protection ? widget.productPrice * .08 : 0;
  double get _total => widget.productPrice + _shipping + _protectionFee;

  @override
  void dispose() {
    _claimDetails.dispose();
    _paymentPhone.dispose();
    super.dispose();
  }

  void go(_Step value) => setState(() => _step = value);

  Widget priceLine(String label, double value, {bool bold = false}) {
    final style = TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontSize: bold ? 17 : 14);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(child: Text(label, style: style)),
        Text(value.toStringAsFixed(0) + ' ج.م', style: style),
      ]),
    );
  }

  Widget section(String title, Widget child) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 10),
        child,
      ]),
    ),
  );

  Widget primary(String label, VoidCallback action) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: action,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(label)),
    ),
  );

  Widget secondary(String label, VoidCallback action) => SizedBox(
    width: double.infinity,
    child: OutlinedButton(onPressed: action, child: Text(label)),
  );

  Widget status(String title, String detail, IconData icon) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, size: 30),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 5),
        Text(detail),
      ])),
    ]),
  );

  Future<void> sellerProtectionNotice() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('تنبيه مهم – حماية المشتري', 'Important – Buyer protection')),
        content: SingleChildScrollView(child: Text(t(
          'هذا الطلب مشمول بحماية المشتري. إذا وصل المنتج مخالفًا للصور أو الجودة أو لما تم الاتفاق عليه بينك وبين المشتري، يحق للمشتري تقديم اعتراض خلال ٤٨ ساعة من تأكيد الاستلام. عند ثبوت المخالفة، يتم تعليق مستحقاتك وتتحمل أنت رسوم إرجاع المنتج أو رسوم الشحن المرتبطة بإعادته. لا يتحمل المشتري هذه التكاليف. بقبول الطلب، أنت توافق على هذه الشروط.',
          'This order includes buyer protection. If the item differs from its photos, quality, or what was agreed with the buyer, the buyer may submit a claim within 48 hours after confirming receipt. If upheld, your proceeds remain on hold and you bear the return or return-shipping costs. The buyer does not pay these costs. Accepting the order means you agree to these terms.',
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('رجوع', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('أوافق وأقبل الطلب', 'Agree and accept'))),
        ],
      ),
    );
    if (accepted == true && mounted) {
      go(_fulfilment == 'shipping' && _paymentMethod != 'cod'
          ? _Step.paymentDue : _Step.fulfilment);
    }
  }

  Widget checkout() => ListView(padding: const EdgeInsets.all(16), children: [
    section(t('طريقة الاستلام', 'Fulfilment'), Column(children: [
      RadioListTile<String>(
        contentPadding: EdgeInsets.zero, value: 'shipping', groupValue: _fulfilment,
        onChanged: (v) => setState(() { _fulfilment = v!; }),
        title: Text(t('توصيل للمنزل', 'Delivery to home')),
        subtitle: Text(t('توصيل إلى العنوان المحدد', 'Deliver to your selected address')),
      ),
      RadioListTile<String>(
        contentPadding: EdgeInsets.zero, value: 'pickup', groupValue: _fulfilment,
        onChanged: (v) => setState(() { _fulfilment = v!; _protection = false; _paymentMethod = 'offline'; }),
        title: Text(t('استلام من البائع', 'Pickup from seller')),
        subtitle: Text(t('بدون شحن أو رسوم حماية', 'No shipping or buyer-protection fee')),
      ),
    ])),
    if (_fulfilment == 'shipping') ...[
      const SizedBox(height: 12),
      section(t('عنوان التوصيل', 'Delivery address'), ListTile(
        contentPadding: EdgeInsets.zero, leading: const Icon(Icons.location_on_outlined),
        title: Text(t('المعادي، القاهرة', 'Maadi, Cairo')),
        subtitle: Text(t('قريب – يستغرق التوصيل ١–٢ يوم', 'Nearby – delivery takes 1–2 days')),
        trailing: TextButton(onPressed: () {}, child: Text(t('تعديل', 'Edit'))),
      )),
      const SizedBox(height: 12),
    ],
    section(t('المنتجات', 'Items'), Column(children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const CircleAvatar(child: Icon(Icons.shopping_bag_outlined)),
        title: Text(widget.productTitle),
        subtitle: Text(t('مقاس / حالة المنتج حسب الإعلان', 'Variant and condition as listed')),
        trailing: Text(widget.productPrice.toStringAsFixed(0) + ' ج.م'),
      ),
    ])),
    const SizedBox(height: 12),
    if (_fulfilment == 'shipping' && _paymentMethod != 'cod') ...[
      section(t('حماية المشتري اختيارية', 'Buyer protection is optional'),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero, value: _protection,
          onChanged: (v) => setState(() => _protection = v ?? false),
          title: Text(t('أريد تفعيل حماية المشتري – ٨٪', 'Add buyer protection – 8%')),
          subtitle: Text(t('المبلغ يظل محجوزًا، ويمكنك الاعتراض خلال ٤٨ ساعة بعد تأكيد الاستلام.',
              'Funds remain held; report a mismatch within 48 hours after confirming receipt.')),
          controlAffinity: ListTileControlAffinity.leading,
        )),
      const SizedBox(height: 12),
    ],
    if (_fulfilment == 'shipping')
      section(t('طريقة الدفع', 'Payment method'), Column(children: [
        method('card', Icons.credit_card, t('بطاقة بنكية', 'Bank card')),
        method('instapay', Icons.phone_android, 'InstaPay'),
        method('wallet', Icons.account_balance_wallet_outlined, t('محفظة إلكترونية', 'E-wallet')),
        method('cod', Icons.local_shipping_outlined, t('دفع عند الاستلام', 'Cash on delivery')),
      ])),
    const SizedBox(height: 12),
    section(t('ملخص الطلب', 'Order summary'), Column(children: [
      priceLine(t('سعر المنتجات', 'Items subtotal'), widget.productPrice),
      if (_protection && _paymentMethod != 'cod')
        priceLine(t('رسوم حماية المشتري (٨٪)', 'Buyer protection (8%)'), _protectionFee),
      if (_shipping > 0) priceLine(t('الشحن', 'Shipping'), _shipping),
      const Divider(),
      priceLine(t('الإجمالي', 'Total'), _total, bold: true),
    ])),
    const SizedBox(height: 10),
    if (_fulfilment == 'shipping' && _paymentMethod == 'cod')
      Text(t('ستدفع المبلغ نقدًا لشركة الشحن عند الاستلام. لا يتم حجز مبلغ إلكتروني.',
        'Pay the courier in cash on delivery. No online payment hold is created.')),
    if (_fulfilment == 'shipping' && _paymentMethod != 'cod' && _protection)
      Text(t('المبلغ لا يتحول للبائع إلا بعد تأكيد الاستلام وانتهاء فترة الحماية.',
        'Seller proceeds are not released until receipt is confirmed and the protection period ends.')),
    const SizedBox(height: 16),
    primary(t('تأكيد الطلب – ', 'Confirm order – ') + _total.toStringAsFixed(0) + ' ج.م',
      () => go(_Step.sellerReview)),
    const SizedBox(height: 8),
    Text(t('معاينة ببيانات تجريبية – لن يتم إرسال طلب فعلي.',
      'Demo preview – no real order will be submitted.'), textAlign: TextAlign.center),
  ]);

  Widget sellerReview() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('طلب شراء جديد', 'New purchase request'),
      t('يراجع البائع المنتجات وبيانات الطلب قبل القبول أو الرفض.',
        'The seller reviews the item and order details before accepting or rejecting.'), Icons.receipt_long_outlined),
    const SizedBox(height: 12),
    section(t('تفاصيل الطلب', 'Order details'), Column(children: [
      priceLine(t('قيمة المنتجات', 'Items subtotal'), widget.productPrice),
      if (_protection) priceLine(t('رسوم حماية المشتري', 'Buyer protection fee'), _protectionFee),
      if (_shipping > 0) priceLine(t('الشحن', 'Shipping'), _shipping),
      const Divider(),
      priceLine(t('الإجمالي', 'Order total'), _total, bold: true),
      ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.person_outline),
        title: Text(t('المشتري: عضو كنزا', 'Buyer: Kenza member')),
        subtitle: Text(t('حساب تجريبي', 'Demo account'))),
      ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.account_balance_wallet_outlined),
        title: Text(t('مستحقاتك من المنتجات', 'Your item proceeds')),
        subtitle: Text(t('بدون عمولة بيع من كنزا', 'No seller commission from Kenza')),
        trailing: Text(widget.productPrice.toStringAsFixed(0) + ' ج.م')),
    ])),
    if (_protection) ...[
      const SizedBox(height: 12),
      section(t('موافقتك مطلوبة قبل القبول', 'Your acknowledgement is required'),
        Text(t('إذا وصل المنتج مخالفًا للصور أو الجودة أو لما تم الاتفاق عليه، يحق للمشتري الاعتراض خلال ٤٨ ساعة من تأكيد الاستلام. عند ثبوت المخالفة، تُعلّق مستحقاتك وتتحمل رسوم الإرجاع أو الشحن المرتبط بإعادته.',
          'If the item differs from its photos, quality, or what was agreed, the buyer may claim within 48 hours after confirming receipt. If upheld, your proceeds are held and you bear the return or return-shipping costs.'))),
    ],
    const SizedBox(height: 16),
    primary(t('قبول الطلب', 'Accept order'), () async {
      if (_protection) {
        await sellerProtectionNotice();
      } else {
        go(_fulfilment == 'shipping' && _paymentMethod != 'cod'
            ? _Step.paymentDue : _Step.fulfilment);
      }
    }),
    const SizedBox(height: 8),
    secondary(t('رفض الطلب', 'Reject order'), () => go(_Step.rejected)),
  ]);

  Widget paymentDue() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('البائع قبل طلبك', 'The seller accepted your request'),
      t('المنتجات محجوزة لك. أمامك ٢٤ ساعة لإتمام الدفع.',
        'Your items are reserved. You have 24 hours to complete payment.'), Icons.check_circle_outline),
    const SizedBox(height: 12),
    section(t('المهلة المتبقية – مثال توضيحي', 'Time remaining – demo'),
      const Text('23:59:59', textAlign: TextAlign.center,
        style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold))),
    const SizedBox(height: 12),
    section(t('ملخص المبلغ', 'Payment summary'), Column(children: [
      priceLine(t('قيمة المنتجات', 'Items'), widget.productPrice),
      if (_protection) priceLine(t('حماية المشتري (٨٪)', 'Buyer protection (8%)'), _protectionFee),
      priceLine(t('الشحن', 'Shipping'), _shipping),
      const Divider(),
      priceLine(t('المطلوب دفعه', 'Amount due'), _total, bold: true),
    ])),
    const SizedBox(height: 16),
    primary(t('ادفع الآن', 'Pay now'), () => go(_Step.paymentMethod)),
  ]);

  Widget method(String value, IconData icon, String label) =>
      RadioListTile<String>(
        contentPadding: EdgeInsets.zero,
        value: value,
        groupValue: _paymentMethod,
        onChanged: (v) => setState(() {
          _paymentMethod = v!;
          if (v == 'cod') _protection = false;
        }),
        secondary: Icon(icon),
        title: Text(label),
      );

  Widget paymentMethod() => ListView(padding: const EdgeInsets.all(16), children: [
    status(
      _paymentMethod == 'card' ? t('الدفع بالبطاقة البنكية', 'Pay by bank card')
        : _paymentMethod == 'wallet' ? t('الدفع بالمحفظة الإلكترونية', 'Pay by e-wallet')
        : t('الدفع بإنستاباي', 'Pay with InstaPay'),
      t('الإجمالي للدفع: ', 'Amount due: ') + _total.toStringAsFixed(0) + ' ج.م',
      Icons.lock_outline,
    ),
    const SizedBox(height: 12),
    if (_paymentMethod == 'card')
      section(t('صفحة الدفع الآمنة', 'Secure hosted payment page'), Column(children: [
        const Icon(Icons.verified_user_outlined, size: 42),
        const SizedBox(height: 8),
        Text(t('سيتم عرض صفحة بوابة الدفع المستضافة هنا. بيانات البطاقة لا تمر عبر خوادم كنزا ولا تُحفظ داخل التطبيق.',
          'The provider-hosted checkout page will appear here. Card details never pass through Kenza servers or get stored in the app.')),
      ]))
    else
      section(_paymentMethod == 'wallet' ? t('رقم المحفظة', 'Wallet number')
        : t('رقم الهاتف المرتبط بإنستاباي', 'Phone linked to InstaPay'), Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _paymentPhone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: t('رقم الهاتف', 'Phone number'),
                hintText: '01XXXXXXXXX',
                prefixIcon: const Icon(Icons.phone_android),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(t('سيصلك طلب تأكيد الدفع على المحفظة أو تطبيق إنستاباي.',
              'A payment approval request will be sent to your wallet or InstaPay app.')),
          ],
        )),
    const SizedBox(height: 12),
    section(t('حجز المبلغ', 'Payment hold'), Text(t(
      'بعد تأكيد الدفع رسميًا، تظهر حالة «تم حجز المبلغ». لا نعتمد على صفحة الرجوع لإثبات الدفع.',
      'After official payment confirmation, the order shows “Amount held”. Returning to the app is not proof of payment.',
    ))),
    const SizedBox(height: 16),
    primary(t('متابعة – معاينة تجريبية', 'Continue – demo preview'), () {
      if (_paymentMethod != 'card' && _paymentPhone.text.trim().length < 8) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('أدخل رقم الهاتف بصورة صحيحة.', 'Enter a valid phone number.'))),
        );
        return;
      }
      _paymentFailed = false;
      go(_Step.paymentResult);
    }),
  ]);

  Widget paymentResult() => ListView(padding: const EdgeInsets.all(16), children: [
    status(_paymentFailed ? t('لم تتم عملية الدفع', 'Payment not completed') : t('صفحة دفع تجريبية', 'Demo payment page'),
      _paymentFailed ? t('لم يتم خصم أي مبلغ. يمكنك إعادة المحاولة خلال المهلة.',
        'No amount was charged. You can retry within the payment window.')
      : t('لا تدخل بيانات بطاقة حقيقية هنا. عند الربط ستظهر صفحة بوابة الدفع.',
        'Do not enter real card details here. The provider checkout appears after integration.'), Icons.lock_outline),
    const SizedBox(height: 16),
    if (!_paymentFailed) primary(t('محاكاة نجاح الدفع', 'Simulate payment success'), () => go(_Step.held)),
    if (!_paymentFailed) const SizedBox(height: 8),
    secondary(_paymentFailed ? t('إعادة المحاولة', 'Retry') : t('محاكاة فشل الدفع', 'Simulate payment failure'), () {
      setState(() {
        if (_paymentFailed) { _step = _Step.paymentMethod; } else { _paymentFailed = true; }
      });
    }),
  ]);

  Widget held() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('تم حجز المبلغ', 'Amount held'),
      t('تأكيد الدفع هنا تجريبي. مستحقات البائع لا تتحرر قبل إتمام الرحلة.',
        'Payment confirmation is simulated. Seller proceeds are not released until the journey is complete.'), Icons.verified_outlined),
    const SizedBox(height: 12),
    section(t('الخطوات التالية', 'Next steps'), Column(children: [
      timeline(t('تم قبول الطلب والدفع', 'Order accepted and paid'), true),
      timeline(t('البائع يجهز ويسلم المنتج', 'Seller prepares and hands over the item'), false),
      timeline(t('توصيل المنتج', 'Item delivery'), false),
      timeline(t('تأكيد الاستلام', 'Confirm receipt'), false),
      if (_protection) timeline(t('فترة حماية ٤٨ ساعة', '48-hour protection window'), false),
      timeline(t('تسوية مستحقات البائع', 'Seller settlement'), false),
    ])),
    const SizedBox(height: 16),
    primary(t('متابعة حالة الطلب', 'View order progress'), () => go(_Step.fulfilment)),
  ]);

  Widget timeline(String label, bool done) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked),
    title: Text(label),
  );

  Widget fulfilment() => ListView(padding: const EdgeInsets.all(16), children: [
    status(_fulfilment == 'pickup' ? t('الاستلام الشخصي قيد التجهيز', 'Personal pickup is being prepared')
      : t('البائع يجهز الطلب', 'Seller is preparing the order'),
      t('حالة تجريبية – البائع يؤكد جاهزية المنتج أو تسليمه للشحن.',
        'Demo status – the seller marks the item ready or handed to the courier.'), Icons.local_shipping_outlined),
    const SizedBox(height: 12),
    if (_paymentMethod == 'cod' && _fulfilment == 'shipping')
      section(t('المبلغ المستحق عند الاستلام', 'Cash due on delivery'),
        priceLine(t('يُدفع لمندوب الشحن', 'Pay the courier'), _total, bold: true)),
    section(t('حالة الطلب', 'Order status'), Column(children: [
      timeline(t('تم قبول الطلب', 'Order accepted'), true),
      if (_fulfilment == 'shipping' && _paymentMethod != 'cod') timeline(t('تم حجز المبلغ', 'Amount held'), true),
      timeline(t('تجهيز المنتج', 'Preparing item'), true),
      timeline(_fulfilment == 'pickup' ? t('جاهز للاستلام', 'Ready for pickup') : t('تم تسليم الشحنة', 'Handed to courier'), false),
      timeline(t('تأكيد الاستلام', 'Receipt confirmation'), false),
    ])),
    const SizedBox(height: 16),
    primary(_fulfilment == 'pickup' ? t('تأكيد جاهزية الاستلام', 'Mark ready for pickup')
      : t('محاكاة تسليم الشحنة', 'Simulate courier handover'), () => go(_Step.receipt)),
  ]);

  Widget receipt() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('تم توصيل المنتج', 'Item delivered'),
      t('راجع المنتج جيدًا قبل تأكيد الاستلام.', 'Inspect the item before confirming receipt.'), Icons.inventory_2_outlined),
    const SizedBox(height: 12),
    if (_protection) section(t('حماية المشتري مفعّلة', 'Buyer protection is active'),
      Text(t('بعد تأكيد الاستلام تبدأ مدة حماية ٤٨ ساعة. إذا وصل المنتج مخالفًا للصور أو الجودة أو الاتفاق، يمكنك تقديم اعتراض خلالها.',
        'After confirming receipt, a 48-hour protection window begins. If the item differs from the photos, quality, or agreement, you can submit a claim during this period.'))),
    const SizedBox(height: 16),
    primary(t('تأكيد استلام المنتج', 'Confirm receipt'),
      () => go(_protection ? _Step.protection : _Step.completed)),
  ]);

  Widget protection() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('بدأت فترة الحماية – ٤٨ ساعة', 'Protection window started – 48 hours'),
      t('يظل المبلغ محجوزًا خلال هذه الفترة. إذا لم يوجد اعتراض، يصبح مستحق البائع جاهزًا للتسوية بعد انتهائها.',
        'Funds remain held during this period. If no claim is opened, seller proceeds become eligible for settlement after expiry.'), Icons.shield_outlined),
    const SizedBox(height: 12),
    section(t('هل المنتج مطابق؟', 'Does the item match?'),
      Text(t('إذا كان مخالفًا للصور أو الجودة أو الاتفاق، أبلغنا خلال فترة الحماية.',
        'If it differs from the photos, quality, or agreement, report it during the protection window.'))),
    const SizedBox(height: 16),
    primary(t('الإبلاغ عن مشكلة', 'Report a problem'), () => go(_Step.claim)),
    const SizedBox(height: 8),
    secondary(t('لا توجد مشكلة – إنهاء المعاينة', 'No issue – finish preview'), () => go(_Step.completed)),
  ]);

  Widget claim() => ListView(padding: const EdgeInsets.all(16), children: [
    section(t('تقديم اعتراض', 'Submit a claim'), Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<String>(
          value: _claimReason,
          decoration: InputDecoration(labelText: t('سبب الاعتراض', 'Claim reason')),
          items: [
            DropdownMenuItem(value: 'مخالف للصور', child: Text(t('مخالف للصور', 'Different from photos'))),
            DropdownMenuItem(value: 'مشكلة في الجودة', child: Text(t('مشكلة في الجودة', 'Quality issue'))),
            DropdownMenuItem(value: 'مخالف للاتفاق', child: Text(t('مخالف لما تم الاتفاق عليه', 'Different from agreement'))),
            DropdownMenuItem(value: 'سبب آخر', child: Text(t('سبب آخر', 'Other'))),
          ],
          onChanged: (v) => setState(() => _claimReason = v ?? _claimReason),
        ),
        const SizedBox(height: 12),
        TextField(controller: _claimDetails, minLines: 4, maxLines: 6,
          decoration: InputDecoration(labelText: t('اشرح المشكلة', 'Describe the issue'), border: const OutlineInputBorder())),
      ],
    )),
    const SizedBox(height: 16),
    primary(t('إرسال الاعتراض', 'Submit claim'), () {
      if (_claimDetails.text.trim().length < 10) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('اكتب تفاصيل أكثر عن المشكلة.', 'Please add more detail.'))));
        return;
      }
      go(_Step.claimReview);
    }),
  ]);

  Widget claimReview() => ListView(padding: const EdgeInsets.all(16), children: [
    status(t('تم تسجيل الاعتراض – المبلغ معلّق', 'Claim submitted – funds on hold'),
      t('سبب الاعتراض: ', 'Claim reason: ') + _claimReason + t('. مستحقات البائع معلّقة لحين المراجعة. إذا ثبتت المخالفة، يتحمل البائع رسوم الإرجاع أو الشحن المرتبط به.',
        '. Seller proceeds remain on hold during review. If upheld, the seller bears the return or return-shipping costs.'), Icons.pending_actions),
    const SizedBox(height: 16),
    primary(t('إنهاء المعاينة', 'Finish preview'), () => go(_Step.completed)),
  ]);

  Widget terminal(String title, String body, IconData icon) => ListView(padding: const EdgeInsets.all(16), children: [
    status(title, body, icon),
    const SizedBox(height: 16),
    primary(t('العودة لبداية المعاينة', 'Restart preview'), () => setState(() {
      _step = _Step.checkout; _fulfilment = 'shipping'; _paymentMethod = 'card';
      _protection = false; _paymentFailed = false; _claimDetails.clear(); _paymentPhone.clear();
    })),
  ]);

  String get title {
    switch (_step) {
      case _Step.checkout: return t('إتمام الطلب', 'Checkout');
      case _Step.sellerReview: return t('طلب جديد عند البائع', 'Seller order review');
      case _Step.paymentDue: return t('ادفع الآن', 'Pay now');
      case _Step.paymentMethod: return t('طريقة الدفع', 'Payment method');
      case _Step.paymentResult: return t('تأكيد الدفع', 'Payment');
      case _Step.held: return t('تم حجز المبلغ', 'Amount held');
      case _Step.fulfilment: return t('تجهيز وشحن الطلب', 'Order fulfilment');
      case _Step.receipt: return t('تأكيد الاستلام', 'Confirm receipt');
      case _Step.protection: return t('حماية المشتري', 'Buyer protection');
      case _Step.claim: return t('الإبلاغ عن مشكلة', 'Report a problem');
      case _Step.claimReview: return t('مراجعة الاعتراض', 'Claim review');
      case _Step.completed: return t('اكتملت المعاينة', 'Preview completed');
      case _Step.rejected: return t('تم رفض الطلب', 'Order rejected');
    }
  }

  Widget get body {
    switch (_step) {
      case _Step.checkout: return checkout();
      case _Step.sellerReview: return sellerReview();
      case _Step.paymentDue: return paymentDue();
      case _Step.paymentMethod: return paymentMethod();
      case _Step.paymentResult: return paymentResult();
      case _Step.held: return held();
      case _Step.fulfilment: return fulfilment();
      case _Step.receipt: return receipt();
      case _Step.protection: return protection();
      case _Step.claim: return claim();
      case _Step.claimReview: return claimReview();
      case _Step.completed:
        return terminal(t('انتهت رحلة الشراء التجريبية', 'Demo journey completed'),
          t('تم استعراض الشاشات محليًا دون إنشاء طلب أو تحصيل مبلغ.',
            'Screens were previewed locally. No order was created and no payment was collected.'), Icons.check_circle_outline);
      case _Step.rejected:
        return terminal(t('البائع رفض الطلب', 'Seller rejected the order'),
          t('لم يتم تحصيل أي مبلغ. يمكنك بدء طلب جديد لاحقًا.',
            'No payment was collected. You can start a new request later.'), Icons.cancel_outlined);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        Padding(padding: const EdgeInsetsDirectional.only(end: 12),
          child: Center(child: Chip(
            avatar: const Icon(Icons.visibility_outlined, size: 16),
            label: Text(t('معاينة', 'Preview')),
          ))),
      ],
    ),
    body: Column(children: [
      LinearProgressIndicator(value: (_step.index + 1) / _Step.values.length),
      Expanded(child: body),
    ]),
  );
}
