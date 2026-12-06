import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_strings.dart';

/// UI-only checkout journey based on kenza-checkout-design.pdf.
/// All actions below are local preview states; no backend or payment API.
class CheckoutJourneyPreviewScreen extends StatefulWidget {
  const CheckoutJourneyPreviewScreen({super.key, required this.productTitle, required this.productPrice});
  final String productTitle;
  final double productPrice;
  @override
  State<CheckoutJourneyPreviewScreen> createState() => _CheckoutJourneyPreviewScreenState();
}
enum _Stage { checkout, seller, due, payment, paymentStatus, held, fulfilment, receipt, protection, claim, claimReview, done, rejected }

class _CheckoutJourneyPreviewScreenState extends State<CheckoutJourneyPreviewScreen> {
  AppStrings get _l10n => AppStrings.of(context)!;
  static const red = Color(0xFFC62828), navy = Color(0xFF14213D);
  _Stage stage = _Stage.checkout;
  String fulfilment = 'delivery', payment = 'card', governorate = 'القاهرة';
  late String claimReason;
  @override
  void didChangeDependencies() { super.didChangeDependencies(); claimReason = _l10n.checkoutClaimDiffersFromPhotos; }
  bool bundle = false, couponApplied = false, protection = false, failed = false, handedOver = false;
  final coupon = TextEditingController(), phone = TextEditingController(), claimDetails = TextEditingController();
  Timer? timer;
  Timer? protectionTimer;
  int seconds = 86400;
  int protectionSeconds = 172800;
  double get items => widget.productPrice * (bundle ? 2 : 1);
  double get bundleDiscount => bundle ? 50 : 0; // Example value shown in the supplied PDF.
  double get couponDiscount => 0; // Coupon value is seller-configured; the PDF does not specify a rate.
  // Intentionally empty until governorate rates are configured from admin settings.
  static const Map<String, double> shippingRates = <String, double>{};
  bool get shippingConfigured => fulfilment != 'delivery' || shippingRates.containsKey(governorate);
  double get shipping => fulfilment == 'delivery' ? (shippingRates[governorate] ?? 0) : 0;
  String get amountWithShipping => shippingConfigured
      ? money(total)
      : '${money(total)} + الشحن يحدد لاحقًا';
  bool get protected => fulfilment == 'delivery' && payment != 'cod' && protection;
  double get protectionFee => protected ? (items - bundleDiscount - couponDiscount) * .08 : 0;
  double get total => items - bundleDiscount - couponDiscount + shipping + protectionFee;
  double get sellerNet => items - bundleDiscount - couponDiscount;
  String money(double n) => n.toStringAsFixed(0) + ' ج';
  String formatCountdown(int value) {
    final h = (value ~/ 3600).toString().padLeft(2, '0');
    final m = ((value % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (value % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
  String get countdown => formatCountdown(seconds);
  String get protectionCountdown => formatCountdown(protectionSeconds);
  @override
  void dispose() { timer?.cancel(); protectionTimer?.cancel(); coupon.dispose(); phone.dispose(); claimDetails.dispose(); super.dispose(); }
  void go(_Stage s) => setState(() => stage = s);
  void startWindow() {
    seconds = 86400; timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (seconds <= 0) { t.cancel(); setState(() {}); } else { setState(() => seconds--); }
    });
  }
  void startProtectionWindow() {
    protectionSeconds = 172800;
    protectionTimer?.cancel();
    protectionTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (protectionSeconds <= 0) {
        t.cancel();
        setState(() => protectionSeconds = 0);
      } else {
        setState(() => protectionSeconds--);
      }
    });
  }
  Widget price(String label, double value, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [Expanded(child: Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color))),
      Text(money(value), style: TextStyle(fontWeight: bold ? FontWeight.w900 : FontWeight.w500, color: color))]));
  Widget card(String title, Widget child, {IconData? icon}) => Container(
    margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE0E2E6)), borderRadius: BorderRadius.circular(12)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [if (icon != null) Icon(icon, color: red), if (icon != null) const SizedBox(width: 7),
        Expanded(child: Text(title, style: const TextStyle(color: navy, fontSize: 16, fontWeight: FontWeight.w900)))]),
      const SizedBox(height: 10), child]));
  Widget primary(String label, VoidCallback action) => SizedBox(width: double.infinity, height: 52,
    child: FilledButton(style: FilledButton.styleFrom(backgroundColor: red, foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      onPressed: action, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900))));
  Widget secondary(String label, VoidCallback action) => SizedBox(width: double.infinity, height: 48,
    child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: red, side: const BorderSide(color: red)),
      onPressed: action, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))));
  Widget productRow(String title, double value) => Container(
    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(9),
    decoration: BoxDecoration(color: const Color(0xFFF5F5F6), borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0xFFE1E1E1))),
    child: Row(children: [Container(width: 54, height: 54, decoration: BoxDecoration(color: const Color(0xFFE8E8EA), borderRadius: BorderRadius.circular(8)),
      child: const Icon(Icons.shopping_bag_outlined, color: navy, size: 28)), const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontWeight: FontWeight.w800)), Text(_l10n.checkoutSizeConditionExample, style: TextStyle(fontSize: 12, color: Colors.black54))])),
      Text(money(value), style: const TextStyle(fontWeight: FontWeight.w800))]));
  Widget method(String value, IconData icon, String label) => RadioListTile<String>(
    dense: true, contentPadding: EdgeInsets.zero, activeColor: red, value: value, groupValue: payment,
    onChanged: (v) => setState(() { payment = v!; if (v == 'cod') protection = false; }),
    secondary: Icon(icon, color: navy), title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget checkout() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutFulfilmentMethod, Column(children: [
      SegmentedButton<String>(segments: [ButtonSegment(value: 'delivery', label: Text(_l10n.checkoutHomeDelivery)),
        ButtonSegment(value: 'pickup', label: Text(_l10n.checkoutPickupFromSeller))], selected: {fulfilment},
        onSelectionChanged: (v) => setState(() { fulfilment = v.first;
          if (fulfilment == 'pickup') { protection = false; payment = 'direct'; } else if (payment == 'direct') payment = 'card'; })),
      if (fulfilment == 'delivery') ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(value: governorate, decoration: InputDecoration(labelText: _l10n.checkoutGovernorate, border: OutlineInputBorder()),
          items: const ['القاهرة','الجيزة','الإسكندرية','القليوبية','الشرقية','الدقهلية'].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
          onChanged: (v) => setState(() => governorate = v ?? 'القاهرة')),
        ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.location_on_outlined), title: Text(_l10n.checkoutSavedAddress),
          subtitle: Text(_l10n.checkoutExampleAddress), trailing: Icon(Icons.edit_outlined, color: red))]])),
    card(_l10n.checkoutProducts, Column(children: [
      productRow(widget.productTitle, widget.productPrice), if (bundle) productRow(_l10n.checkoutAnotherProductSameSeller, widget.productPrice),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(
        onPressed: () => setState(() => bundle = !bundle), icon: Icon(bundle ? Icons.remove_circle_outline : Icons.add_circle_outline),
        label: Text(bundle ? _l10n.checkoutRemoveExtraProduct : _l10n.checkoutAddProductToBundle))),
      if (bundle) price(_l10n.checkoutBundleDiscountOnSeller, -bundleDiscount, color: red)])),
    if (bundle) card(_l10n.checkoutCouponBundleOnly, Column(children: [
      Row(children: [Expanded(child: TextField(controller: coupon, decoration: InputDecoration(hintText: _l10n.checkoutEnterCoupon, border: OutlineInputBorder(), isDense: true))),
        const SizedBox(width: 8), FilledButton(style: FilledButton.styleFrom(backgroundColor: navy),
          onPressed: () => setState(() => couponApplied = coupon.text.trim().isNotEmpty), child: Text(_l10n.checkoutApply))]),
      if (couponApplied) Text(_l10n.checkoutCouponEntered, style: TextStyle(color: Colors.green))])),
    if (fulfilment == 'delivery' && payment != 'cod') card(_l10n.checkoutProtectionOptional, CheckboxListTile(
      contentPadding: EdgeInsets.zero, activeColor: red, value: protection, onChanged: (v) => setState(() => protection = v ?? false),
      title: Text(_l10n.checkoutEnableProtection, style: TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(_l10n.checkoutProtectionHint),
      controlAffinity: ListTileControlAffinity.leading)),
    if (fulfilment == 'delivery') card(_l10n.checkoutPaymentMethod, Column(children: [
      method('card', Icons.credit_card, _l10n.checkoutCard), method('instapay', Icons.phone_android, _l10n.checkoutInstapay),
      method('wallet', Icons.account_balance_wallet_outlined, _l10n.checkoutWallet), method('cod', Icons.payments_outlined, _l10n.checkoutCod)])),
    if (fulfilment == 'pickup') card(_l10n.checkoutCompletionMethod, Text(_l10n.checkoutDirectNoProtection)),
    card(_l10n.checkoutOrderSummary, Column(children: [price(_l10n.checkoutProductsPrice, items),
      if (bundleDiscount > 0) price(_l10n.checkoutBundleDiscount, -bundleDiscount, color: red),
      if (couponDiscount > 0) price(_l10n.checkoutCouponDiscount, -couponDiscount, color: red),
      if (protectionFee > 0) price(_l10n.checkoutProtectionFee, protectionFee),
      if (fulfilment == 'delivery' && shippingConfigured) price(_l10n.checkoutShippingTo(governorate), shipping),
      if (fulfilment == 'delivery' && !shippingConfigured) const Align(alignment: AlignmentDirectional.centerStart, child: Text('سعر الشحن لهذه المحافظة سيُحدد لاحقًا من إعدادات كنزا.', style: TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w600))),
      Divider(), price(shippingConfigured ? _l10n.checkoutTotal : 'إجمالي المنتجات والرسوم قبل الشحن', total, bold: true)])), 
    card(_l10n.checkoutImportantInfo, Text(fulfilment == 'pickup' ? _l10n.checkoutPickupNoProtectionNote
      : payment == 'cod' ? _l10n.checkoutCodNote
      : protection ? _l10n.checkoutHeldNote
      : _l10n.checkoutProtectionOptionalNote)),
    primary(_l10n.checkoutConfirmOrder(amountWithShipping), () => go(_Stage.seller)),
    SizedBox(height: 8), Text(_l10n.checkoutPreviewOnlyNote, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54))]);

  Widget seller() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutNewPurchaseRequest, Column(children: [productRow(widget.productTitle, widget.productPrice),
      if (bundle) productRow(_l10n.checkoutAnotherProductSameSeller, widget.productPrice), Divider(), price(_l10n.checkoutProductsValue, items),
      if (bundleDiscount > 0) price(_l10n.checkoutBundleDiscountOnYou, -bundleDiscount),
      if (couponDiscount > 0) price(_l10n.checkoutCouponOnYou, -couponDiscount),
      if (shippingConfigured) price(_l10n.checkoutShippingOnBuyer, shipping)
      else const Align(alignment: AlignmentDirectional.centerStart, child: Text('سعر الشحن سيُحدد لاحقًا من إعدادات كنزا.', style: TextStyle(color: Colors.deepOrange))),
      if (protectionFee > 0) price(_l10n.checkoutProtectionOnBuyer, protectionFee), Divider(),
      price(_l10n.checkoutYourNetPayout, sellerNet, bold: true, color: Colors.green),
      Text(_l10n.checkoutZeroCommission, style: TextStyle(color: Colors.green))])),
    card(_l10n.checkoutBuyerInfo, ListTile(contentPadding: EdgeInsets.zero, leading: CircleAvatar(child: Icon(Icons.person_outline)),
      title: Text(_l10n.checkoutKenzaMember), subtitle: Text(_l10n.checkoutDemoData))),
    if (protected) card(_l10n.checkoutProtectionTerms, Text(_l10n.checkoutProtectionTermsBody)),
    Row(children: [Expanded(child: primary(_l10n.checkoutAcceptOrder, () { if (fulfilment == 'delivery' && payment != 'cod') { startWindow(); go(_Stage.due); } else { go(_Stage.fulfilment); } })), SizedBox(width: 10), Expanded(child: secondary(_l10n.checkoutRejectOrder, () => go(_Stage.rejected)))]),
  ]);

  Widget due() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutSellerAccepted, Text(_l10n.checkoutReservedPayWithin)),
    card(_l10n.checkoutTimeLeftToPay, Column(children: [Text(countdown, style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: red)), Text(_l10n.checkoutReservationEnds)])),
    card(_l10n.checkoutOrderSummary, Column(children: [price(_l10n.checkoutProductsValue, items), if (bundleDiscount > 0) price(_l10n.checkoutBundleDiscount, -bundleDiscount),
      if (couponDiscount > 0) price(_l10n.checkoutCouponDiscount, -couponDiscount), if (protectionFee > 0) price(_l10n.checkoutProtectionShort, protectionFee),
      if (shippingConfigured) price(_l10n.checkoutShipping, shipping)
      else const Align(alignment: AlignmentDirectional.centerStart, child: Text('سعر الشحن سيُحدد لاحقًا من إعدادات كنزا.', style: TextStyle(color: Colors.deepOrange))),
      Divider(), price(shippingConfigured ? _l10n.checkoutAmountDue : 'المطلوب قبل إضافة الشحن', total, bold: true)])),
    primary(_l10n.checkoutPayNow(amountWithShipping), () {
      if (seconds <= 0) {
        timer?.cancel();
        go(_Stage.rejected);
        return;
      }
      go(_Stage.payment);
    }),
    SizedBox(height: 8), secondary(_l10n.checkoutCancelOrder, () { timer?.cancel(); go(_Stage.rejected); })]);

  Widget paymentEntry() => ListView(padding: const EdgeInsets.all(16), children: [
    card(payment == 'card' ? _l10n.checkoutPayByCard : payment == 'wallet' ? _l10n.checkoutPayByWallet : _l10n.checkoutPayByInstapay,
      Column(children: [Text(_l10n.checkoutTotalToPay(amountWithShipping), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: navy)),
        if (payment == 'card') ...[
          const Icon(Icons.verified_user_outlined, size: 42, color: navy),
          Text(_l10n.checkoutHostedGatewayNote, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          const Icon(Icons.open_in_new_rounded, size: 42, color: navy),
          Text(
            'سيتم إدخال بيانات البطاقة بأمان داخل صفحة بوابة الدفع المستضافة. لن تُطلب بيانات البطاقة داخل تطبيق كنزة.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            'هذه معاينة للواجهة فقط؛ لا توجد عملية دفع فعلية أو اتصال ببوابة دفع حاليًا.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ] else ...[
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(
            labelText: payment == 'wallet' ? _l10n.checkoutWalletNumber : _l10n.checkoutInstapayPhone,
            hintText: '01XXXXXXXXX', border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.phone_android))),
          SizedBox(height: 8), Text(payment == 'wallet' ? _l10n.checkoutWalletConfirmHint : _l10n.checkoutInstapayConfirmHint)]])),
    primary(_l10n.checkoutContinuePayment, () { if (payment != 'card' && phone.text.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_l10n.checkoutEnterValidPhone))); return; }
      failed = false; go(_Stage.paymentStatus); }),
    SizedBox(height: 8), secondary(_l10n.checkoutBack, () => go(_Stage.due))]);

  Widget paymentStatus() => ListView(padding: const EdgeInsets.all(16), children: [
    card(failed ? _l10n.checkoutPaymentFailed : _l10n.checkoutAwaitingConfirmation,
      Text(failed ? _l10n.checkoutNoChargeRetry
        : _l10n.checkoutWebhookTruthNote)),
    if (!failed) primary(_l10n.checkoutPreviewSuccess, () => go(_Stage.held)),
    SizedBox(height: 8), secondary(failed ? _l10n.checkoutRetry : _l10n.checkoutPreviewFailure, () {
      if (failed) go(_Stage.payment); else setState(() => failed = true); })]);

  Widget timeline(String text, bool done) => ListTile(dense: true, contentPadding: EdgeInsets.zero,
    leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? Colors.green : Colors.blueGrey),
    title: Text(text, style: TextStyle(fontWeight: done ? FontWeight.w800 : FontWeight.normal)));
  Widget held() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutAmountHeld, Text(_l10n.checkoutAmountHeldBody), icon: Icons.verified),
    card(_l10n.checkoutNextSteps, Column(children: [timeline(_l10n.checkoutStepAcceptedPaid, true), timeline(_l10n.checkoutStepSellerHandsOver, false),
      timeline(_l10n.checkoutStepDelivery, false), timeline(_l10n.checkoutStepBuyerConfirms, false), timeline(_l10n.checkoutStepSellerPayout, false)])),
    primary(_l10n.checkoutTrackOrder, () => go(_Stage.fulfilment))]);

  Widget fulfilmentStage() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutPrepareDeliverTitle, Text(fulfilment == 'pickup' ? _l10n.checkoutSellerPreparesPickup
      : payment == 'cod' ? _l10n.checkoutCodAmountDue(amountWithShipping)
      : _l10n.checkoutSellerShipsBody)),
    if (payment == 'cod') card(_l10n.checkoutCashOnDeliveryAmount, Text('المبلغ قبل الشحن: ${money(total)}\n${shippingConfigured ? 'الشحن: ${money(shipping)}' : 'سعر الشحن سيُحدد لاحقًا من إعدادات كنزا.'}\nالإجمالي: $amountWithShipping', style: const TextStyle(fontWeight: FontWeight.w700))),
    primary(fulfilment == 'pickup' ? _l10n.checkoutSellerReadyForPickup : _l10n.checkoutSellerHandedOver, () => setState(() => handedOver = true)),
    if (handedOver) ...[SizedBox(height: 8), card(_l10n.checkoutOrderStatusUpdated, Text(_l10n.checkoutHandoverRecordedPreview)),
      primary(_l10n.checkoutBuyerConfirmReceipt, () => go(_Stage.receipt))]]);

  Widget receipt() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutConfirmReceiptTitle, Text(_l10n.checkoutConfirmReceiptBody)),
    primary(_l10n.checkoutConfirmAndComplete, () {
      if (protected) {
        startProtectionWindow();
        go(_Stage.protection);
      } else {
        go(_Stage.done);
      }
    }),
    SizedBox(height: 8), secondary(_l10n.checkoutNotReceivedOrDiffers, () => go(_Stage.claim))]);
  Widget protectionStage() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutProtectionStarted, Column(children: [
      Text(_l10n.checkoutProtectionStartedBody),
      const SizedBox(height: 12),
      Text(protectionCountdown, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: red)),
      Text(protectionSeconds > 0
          ? 'الوقت المتبقي لتقديم اعتراض'
          : 'انتهت مهلة حماية المشتري'),
    ]), icon: Icons.shield_outlined),
    if (protectionSeconds > 0) primary(_l10n.checkoutSubmitClaim, () => go(_Stage.claim)),
    SizedBox(height: 8),
    secondary(_l10n.checkoutNoClaimComplete, () { protectionTimer?.cancel(); go(_Stage.done); })]);
  Widget claim() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutSubmitClaimTitle, Column(children: [
      DropdownButtonFormField<String>(value: claimReason, decoration: InputDecoration(labelText: _l10n.checkoutClaimReason, border: OutlineInputBorder()),
        items: [_l10n.checkoutClaimDiffersFromPhotos,_l10n.checkoutClaimQualityDiffers,_l10n.checkoutClaimNotAsAgreed,_l10n.checkoutClaimNotReceived].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
        onChanged: (v) => setState(() => claimReason = v ?? claimReason)),
      SizedBox(height: 10), TextField(controller: claimDetails, maxLines: 4, decoration: InputDecoration(labelText: _l10n.checkoutExplainProblem, border: OutlineInputBorder()))])),
    primary(_l10n.checkoutSendClaim, () => go(_Stage.claimReview))]);
  Widget claimReview() => ListView(padding: const EdgeInsets.all(16), children: [
    card(_l10n.checkoutClaimRecorded, Text(_l10n.checkoutClaimRecordedBody(claimReason))),
    primary(_l10n.checkoutEndPreview, () => go(_Stage.done))]);
  Widget result(String title, String detail) => ListView(padding: const EdgeInsets.all(16), children: [
    card(title, Text(detail)), primary(_l10n.checkoutBackToProduct, () => Navigator.of(context).pop())]);

  String get pageTitle => switch (stage) {
    _Stage.checkout => _l10n.checkoutTitle, _Stage.seller => _l10n.checkoutNewPurchaseRequest, _Stage.due => _l10n.checkoutPayNowTitle,
    _Stage.payment => _l10n.checkoutPaymentDetailsTitle, _Stage.paymentStatus => _l10n.checkoutPaymentConfirmationTitle, _Stage.held => _l10n.checkoutAmountHeld,
    _Stage.fulfilment => _l10n.checkoutPrepareDeliverTitle, _Stage.receipt => _l10n.checkoutConfirmReceiptShort, _Stage.protection => _l10n.checkoutBuyerProtectionTitle,
    _Stage.claim => _l10n.checkoutSubmitClaim, _Stage.claimReview => _l10n.checkoutClaimReviewTitle, _Stage.done => _l10n.checkoutOrderCompleted, _Stage.rejected => _l10n.checkoutOrderRejected};
  Widget pageBody() => switch (stage) {
    _Stage.checkout => checkout(), _Stage.seller => seller(), _Stage.due => due(), _Stage.payment => paymentEntry(),
    _Stage.paymentStatus => paymentStatus(), _Stage.held => held(), _Stage.fulfilment => fulfilmentStage(),
    _Stage.receipt => receipt(), _Stage.protection => protectionStage(), _Stage.claim => claim(),
    _Stage.claimReview => claimReview(), _Stage.done => result(_l10n.checkoutOrderCompleted, _l10n.checkoutPreviewEnded),
    _Stage.rejected => result(_l10n.checkoutOrderRejected, _l10n.checkoutRejectedInPreview)};

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl,
    child: Scaffold(backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: navy, elevation: .5, centerTitle: true,
        title: Text(pageTitle, style: const TextStyle(color: navy, fontWeight: FontWeight.w900)),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () {
          if (stage == _Stage.checkout) Navigator.pop(context); else if (stage == _Stage.payment) go(_Stage.due); else go(_Stage.checkout); })),
      body: SafeArea(child: pageBody())));
}
