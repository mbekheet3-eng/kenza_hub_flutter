import 'dart:async';
import 'package:material_ui/material_ui.dart';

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
  static const red = Color(0xFFC62828), navy = Color(0xFF14213D);
  _Stage stage = _Stage.checkout;
  String fulfilment = 'delivery', payment = 'card', governorate = 'القاهرة', claimReason = 'المنتج مختلف عن الصور';
  bool bundle = false, couponApplied = false, protection = false, failed = false, handedOver = false, saveCard = true;
  final coupon = TextEditingController(), phone = TextEditingController(), claimDetails = TextEditingController();
  Timer? timer;
  int seconds = 86400;
  double get items => widget.productPrice * (bundle ? 2 : 1);
  double get bundleDiscount => bundle ? 50 : 0; // Example value shown in the supplied PDF.
  double get couponDiscount => 0; // Coupon value is seller-configured; the PDF does not specify a rate.
  double get shipping => fulfilment == 'delivery' ? 60 : 0; // Example shipping value shown in the supplied screen.
  bool get protected => fulfilment == 'delivery' && payment != 'cod' && protection;
  double get protectionFee => protected ? (items - bundleDiscount - couponDiscount) * .08 : 0;
  double get total => items - bundleDiscount - couponDiscount + shipping + protectionFee;
  double get sellerNet => items - bundleDiscount - couponDiscount;
  String money(double n) => n.toStringAsFixed(0) + ' ج';
  String get countdown {
    final h = (seconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
  @override
  void dispose() { timer?.cancel(); coupon.dispose(); phone.dispose(); claimDetails.dispose(); super.dispose(); }
  void go(_Stage s) => setState(() => stage = s);
  void startWindow() {
    seconds = 86400; timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (seconds <= 0) { t.cancel(); setState(() {}); } else { setState(() => seconds--); }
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
      child: const Icon(Icons.checkroom_outlined, color: navy, size: 28)), const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)), const Text('مقاس M • حالة ممتازة', style: TextStyle(fontSize: 12, color: Colors.black54))])),
      Text(money(value), style: const TextStyle(fontWeight: FontWeight.w800))]));
  Widget method(String value, IconData icon, String label) => RadioListTile<String>(
    dense: true, contentPadding: EdgeInsets.zero, activeColor: red, value: value, groupValue: payment,
    onChanged: (v) => setState(() { payment = v!; if (v == 'cod') protection = false; }),
    secondary: Icon(icon, color: navy), title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)));

  Widget checkout() => ListView(padding: const EdgeInsets.all(16), children: [
    card('طريقة الاستلام', Column(children: [
      SegmentedButton<String>(segments: const [ButtonSegment(value: 'delivery', label: Text('توصيل للمنزل')),
        ButtonSegment(value: 'pickup', label: Text('استلام من البائع'))], selected: {fulfilment},
        onSelectionChanged: (v) => setState(() { fulfilment = v.first;
          if (fulfilment == 'pickup') { protection = false; payment = 'direct'; } else if (payment == 'direct') payment = 'card'; })),
      if (fulfilment == 'delivery') ...[
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(value: governorate, decoration: const InputDecoration(labelText: 'المحافظة', border: OutlineInputBorder()),
          items: const ['القاهرة','الجيزة','الإسكندرية','القليوبية','الشرقية','الدقهلية'].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
          onChanged: (v) => setState(() => governorate = v ?? 'القاهرة')),
        const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.location_on_outlined), title: Text('عنوان التوصيل المحفوظ'),
          subtitle: Text('المعادي، القاهرة — مثال توضيحي'), trailing: Icon(Icons.edit_outlined, color: red))]])),
    card('المنتجات', Column(children: [
      productRow(widget.productTitle, widget.productPrice), if (bundle) productRow('منتج آخر من نفس البائع', widget.productPrice),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(
        onPressed: () => setState(() => bundle = !bundle), icon: Icon(bundle ? Icons.remove_circle_outline : Icons.add_circle_outline),
        label: Text(bundle ? 'إزالة المنتج الإضافي' : 'إضافة منتج من نفس البائع للباندل'))),
      if (bundle) price('خصم الباندل على حساب البائع', -bundleDiscount, color: red)])),
    if (bundle) card('كود الخصم — للباندل فقط', Column(children: [
      Row(children: [Expanded(child: TextField(controller: coupon, decoration: const InputDecoration(hintText: 'أدخل كود الخصم', border: OutlineInputBorder(), isDense: true))),
        const SizedBox(width: 8), FilledButton(style: FilledButton.styleFrom(backgroundColor: navy),
          onPressed: () => setState(() => couponApplied = coupon.text.trim().isNotEmpty), child: const Text('تطبيق'))]),
      if (couponApplied) const Text('تم إدخال الكود. يحدد البائع قيمة الخصم للباندل، وتُخصم من مستحقاته.', style: TextStyle(color: Colors.green))])),
    if (fulfilment == 'delivery' && payment != 'cod') card('حماية المشتري اختيارية', CheckboxListTile(
      contentPadding: EdgeInsets.zero, activeColor: red, value: protection, onChanged: (v) => setState(() => protection = v ?? false),
      title: const Text('تفعيل حماية المشتري ٨٪', style: TextStyle(fontWeight: FontWeight.w800)),
      subtitle: const Text('المبلغ يظل محجوزًا، ويمكنك الاعتراض خلال ٤٨ ساعة بعد تأكيد الاستلام.'),
      controlAffinity: ListTileControlAffinity.leading)),
    if (fulfilment == 'delivery') card('طريقة الدفع', Column(children: [
      method('card', Icons.credit_card, 'بطاقة بنكية'), method('instapay', Icons.phone_android, 'إنستاباي'),
      method('wallet', Icons.account_balance_wallet_outlined, 'محفظة إلكترونية'), method('cod', Icons.payments_outlined, 'دفع عند الاستلام')])),
    if (fulfilment == 'pickup') card('طريقة الإتمام', const Text('استلام شخصي أو تعامل مباشر — بدون رسوم حماية وبدون سياسات حماية كنزا.')),
    card('ملخص الطلب', Column(children: [price('سعر المنتجات', items),
      if (bundleDiscount > 0) price('خصم الباندل', -bundleDiscount, color: red),
      if (couponDiscount > 0) price('كود الخصم', -couponDiscount, color: red),
      if (protectionFee > 0) price('رسوم حماية المشتري ٨٪', protectionFee),
      if (shipping > 0) price('الشحن — $governorate', shipping), const Divider(), price('الإجمالي', total, bold: true)])),
    card('معلومة مهمة', Text(fulfilment == 'pickup' ? 'الاستلام الشخصي يتم بالاتفاق المباشر ولا تنطبق عليه حماية كنزا.'
      : payment == 'cod' ? 'ستدفع المبلغ نقدًا لشركة الشحن عند الاستلام. لا يتم حجز مبلغ إلكتروني.'
      : protection ? 'يتم حجز المبلغ بعد تأكيد الدفع، ولا يتحول للبائع إلا بعد تأكيد الاستلام وانتهاء فترة الحماية.'
      : 'حماية المشتري اختيارية. راجع تفاصيل الطلب قبل التأكيد.')),
    primary('تأكيد الطلب • ' + money(total), () => go(_Stage.seller)),
    const SizedBox(height: 8), const Text('معاينة للشاشات فقط — لن يتم إرسال طلب أو تحصيل أي مبلغ.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54))]);

  Widget seller() => ListView(padding: const EdgeInsets.all(16), children: [
    card('طلب شراء جديد', Column(children: [productRow(widget.productTitle, widget.productPrice),
      if (bundle) productRow('منتج آخر من نفس البائع', widget.productPrice), const Divider(), price('قيمة المنتجات', items),
      if (bundleDiscount > 0) price('خصم الباندل على حسابك', -bundleDiscount),
      if (couponDiscount > 0) price('كود الخصم على حسابك', -couponDiscount), price('الشحن على المشتري', shipping),
      if (protectionFee > 0) price('رسوم الحماية على المشتري', protectionFee), const Divider(),
      price('صافي مستحقاتك', sellerNet, bold: true, color: Colors.green),
      const Text('صفر عمولة بيع من كنزا.', style: TextStyle(color: Colors.green))])),
    card('بيانات المشتري', const ListTile(contentPadding: EdgeInsets.zero, leading: CircleAvatar(child: Icon(Icons.person_outline)),
      title: Text('عضو كنزا'), subtitle: Text('بيانات تجريبية'))),
    if (protected) card('شروط حماية المشتري', const Text('إذا وصل المنتج مخالفًا للصور أو الجودة أو الاتفاق، يحق للمشتري الاعتراض خلال ٤٨ ساعة من تأكيد الاستلام. عند ثبوت المخالفة تُعلّق مستحقاتك وتتحمل رسوم الإرجاع أو الشحن المرتبط بالإرجاع، وليس المشتري.')),
    Row(children: [Expanded(child: primary('قبول الطلب', () { if (fulfilment == 'delivery' && payment != 'cod') { startWindow(); go(_Stage.due); } else { go(_Stage.fulfilment); } })), const SizedBox(width: 10), Expanded(child: secondary('رفض الطلب', () => go(_Stage.rejected)))]),
  ]);

  Widget due() => ListView(padding: const EdgeInsets.all(16), children: [
    card('البائع قبل طلبك', const Text('المنتجات محجوزة لك. أمامك ٢٤ ساعة لإتمام الدفع.')),
    card('الوقت المتبقي للدفع', Column(children: [Text(countdown, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: red)), const Text('الحجز ينتهي بانتهاء المهلة')])),
    card('ملخص الطلب', Column(children: [price('قيمة المنتجات', items), if (bundleDiscount > 0) price('خصم الباندل', -bundleDiscount),
      if (couponDiscount > 0) price('كود الخصم', -couponDiscount), if (protectionFee > 0) price('حماية المشتري ٨٪', protectionFee),
      price('الشحن', shipping), const Divider(), price('المطلوب دفعه', total, bold: true)])),
    primary('ادفع الآن • ' + money(total), () => go(_Stage.payment)),
    const SizedBox(height: 8), secondary('إلغاء الطلب', () { timer?.cancel(); go(_Stage.rejected); })]);

  Widget paymentEntry() => ListView(padding: const EdgeInsets.all(16), children: [
    card(payment == 'card' ? 'الدفع بالبطاقة البنكية' : payment == 'wallet' ? 'الدفع بالمحفظة الإلكترونية' : 'الدفع بإنستاباي',
      Column(children: [Text('الإجمالي للدفع ' + money(total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: navy)),
        if (payment == 'card') ...[
          const Icon(Icons.verified_user_outlined, size: 42, color: navy),
          const Text('صفحة بوابة الدفع المستضافة ستظهر هنا داخل التطبيق. بيانات البطاقة لا تمر عبر خوادم كنزا ولا تُحفظ لدينا.', textAlign: TextAlign.center),
          const SizedBox(height: 12), const TextField(decoration: InputDecoration(labelText: 'رقم البطاقة', border: OutlineInputBorder()), keyboardType: TextInputType.number),
          const SizedBox(height: 8), const TextField(decoration: InputDecoration(labelText: 'اسم حامل البطاقة', border: OutlineInputBorder())),
          const SizedBox(height: 8), const Row(children: [Expanded(child: TextField(decoration: InputDecoration(labelText: 'MM/YY', border: OutlineInputBorder()))),
            SizedBox(width: 8), Expanded(child: TextField(decoration: InputDecoration(labelText: 'CVV', border: OutlineInputBorder()), obscureText: true))]),
          CheckboxListTile(value: saveCard, onChanged: (v) => setState(() => saveCard = v ?? false), title: const Text('احفظ البطاقة للمشتريات القادمة (عند تفعيل الحفظ الآمن)')),
        ] else ...[
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(
            labelText: payment == 'wallet' ? 'رقم المحفظة' : 'رقم الهاتف المرتبط بحساب إنستاباي',
            hintText: '01XXXXXXXXX', border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.phone_android))),
          const SizedBox(height: 8), Text(payment == 'wallet' ? 'سيصلك طلب تأكيد الدفع على المحفظة.' : 'سيصلك طلب دفع على تطبيق إنستاباي للتأكيد.')]])),
    primary('متابعة الدفع', () { if (payment != 'card' && phone.text.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل رقم الهاتف بصورة صحيحة.'))); return; }
      failed = false; go(_Stage.paymentStatus); }),
    const SizedBox(height: 8), secondary('رجوع', () => go(_Stage.due))]);

  Widget paymentStatus() => ListView(padding: const EdgeInsets.all(16), children: [
    card(failed ? 'لم تتم عملية الدفع' : 'بانتظار تأكيد الدفع',
      Text(failed ? 'لم يتم خصم أي مبلغ. يمكنك إعادة المحاولة خلال مهلة الـ٢٤ ساعة.'
        : 'تأكيد الدفع الحقيقي يكون من إشعار بوابة الدفع الرسمي فقط، وليس من صفحة الرجوع إلى التطبيق.')),
    if (!failed) primary('معاينة نجاح الدفع', () => go(_Stage.held)),
    const SizedBox(height: 8), secondary(failed ? 'إعادة المحاولة' : 'معاينة فشل الدفع', () {
      if (failed) go(_Stage.payment); else setState(() => failed = true); })]);

  Widget timeline(String text, bool done) => ListTile(dense: true, contentPadding: EdgeInsets.zero,
    leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? Colors.green : Colors.blueGrey),
    title: Text(text, style: TextStyle(fontWeight: done ? FontWeight.w800 : FontWeight.normal)));
  Widget held() => ListView(padding: const EdgeInsets.all(16), children: [
    card('تم حجز المبلغ', const Text('تم حجز المبلغ. لا تتحرر مستحقات البائع قبل إتمام خطوات الطلب.'), icon: Icons.verified),
    card('الخطوات التالية', Column(children: [timeline('تم قبول الطلب والدفع', true), timeline('البائع يسلم الشحنة أو يجهز الاستلام', false),
      timeline('التوصيل', false), timeline('تأكيد المشتري للاستلام', false), timeline('تحويل مستحقات البائع', false)])),
    primary('متابعة الطلب', () => go(_Stage.fulfilment))]);

  Widget fulfilmentStage() => ListView(padding: const EdgeInsets.all(16), children: [
    card('تجهيز وتسليم الطلب', Text(fulfilment == 'pickup' ? 'البائع يجهز الطلب للاستلام الشخصي.'
      : payment == 'cod' ? 'الدفع نقدًا لشركة الشحن عند الاستلام. المبلغ المطلوب: ' + money(total)
      : 'البائع يجهز المنتج ويسلمه لشركة الشحن، ثم تبدأ مرحلة التوصيل.')),
    if (payment == 'cod') card('المبلغ النقدي عند الاستلام', price('المبلغ المطلوب من المشتري', total, bold: true)),
    primary(fulfilment == 'pickup' ? 'البائع: الطلب جاهز للاستلام' : 'البائع: تم تسليم الشحنة', () => setState(() => handedOver = true)),
    if (handedOver) ...[const SizedBox(height: 8), card('تم تحديث حالة الطلب', const Text('تم تسجيل التسليم / الجاهزية في المعاينة.')),
      primary('المشتري: تأكيد الاستلام', () => go(_Stage.receipt))]]);

  Widget receipt() => ListView(padding: const EdgeInsets.all(16), children: [
    card('تأكيد استلام الطلب', const Text('هل استلمت المنتجات بالحالة المتفق عليها؟ عند التأكيد تبدأ فترة الحماية إذا كانت مفعلة.')),
    primary('تأكيد الاستلام وإتمام الطلب', () => go(protected ? _Stage.protection : _Stage.done)),
    const SizedBox(height: 8), secondary('لم أستلم / يوجد اختلاف', () => go(_Stage.claim))]);
  Widget protectionStage() => ListView(padding: const EdgeInsets.all(16), children: [
    card('بدأت فترة حماية المشتري', const Text('لديك ٤٨ ساعة من تأكيد الاستلام للاعتراض إذا كان المنتج مختلفًا عن الصور أو الوصف أو الاتفاق. يظل المبلغ محجوزًا خلال هذه الفترة.'), icon: Icons.shield_outlined),
    primary('تقديم اعتراض', () => go(_Stage.claim)), const SizedBox(height: 8),
    secondary('لا يوجد اعتراض — إتمام الطلب', () => go(_Stage.done))]);
  Widget claim() => ListView(padding: const EdgeInsets.all(16), children: [
    card('تقديم اعتراض على الطلب', Column(children: [
      DropdownButtonFormField<String>(value: claimReason, decoration: const InputDecoration(labelText: 'سبب الاعتراض', border: OutlineInputBorder()),
        items: const ['المنتج مختلف عن الصور','اختلاف الجودة أو الحالة','منتج غير مطابق للاتفاق','لم أستلم الطلب'].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
        onChanged: (v) => setState(() => claimReason = v ?? claimReason)),
      const SizedBox(height: 10), TextField(controller: claimDetails, maxLines: 4, decoration: const InputDecoration(labelText: 'اشرح المشكلة', border: OutlineInputBorder()))])),
    primary('إرسال الاعتراض', () => go(_Stage.claimReview))]);
  Widget claimReview() => ListView(padding: const EdgeInsets.all(16), children: [
    card('تم تسجيل الاعتراض', Text('السبب: $claimReason\n\nيظل المبلغ محجوزًا لحين مراجعة الاعتراض. إذا ثبتت المخالفة، يتحمل البائع رسوم الإرجاع أو الشحن المرتبط بالإرجاع.')),
    primary('إنهاء المعاينة', () => go(_Stage.done))]);
  Widget result(String title, String detail) => ListView(padding: const EdgeInsets.all(16), children: [
    card(title, Text(detail)), primary('العودة لتفاصيل المنتج', () => Navigator.of(context).pop())]);

  String get pageTitle => switch (stage) {
    _Stage.checkout => 'إتمام الطلب', _Stage.seller => 'طلب شراء جديد', _Stage.due => 'ادفع الآن',
    _Stage.payment => 'بيانات الدفع', _Stage.paymentStatus => 'تأكيد الدفع', _Stage.held => 'تم حجز المبلغ',
    _Stage.fulfilment => 'تجهيز وتسليم الطلب', _Stage.receipt => 'تأكيد الاستلام', _Stage.protection => 'حماية المشتري',
    _Stage.claim => 'تقديم اعتراض', _Stage.claimReview => 'مراجعة الاعتراض', _Stage.done => 'اكتمل الطلب', _Stage.rejected => 'تم رفض الطلب'};
  Widget pageBody() => switch (stage) {
    _Stage.checkout => checkout(), _Stage.seller => seller(), _Stage.due => due(), _Stage.payment => paymentEntry(),
    _Stage.paymentStatus => paymentStatus(), _Stage.held => held(), _Stage.fulfilment => fulfilmentStage(),
    _Stage.receipt => receipt(), _Stage.protection => protectionStage(), _Stage.claim => claim(),
    _Stage.claimReview => claimReview(), _Stage.done => result('اكتمل الطلب', 'انتهت معاينة رحلة الشراء.'),
    _Stage.rejected => result('تم رفض الطلب', 'تم رفض الطلب في هذه المعاينة.')};

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl,
    child: Scaffold(backgroundColor: const Color(0xFFF7F7F8),
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: navy, elevation: .5, centerTitle: true,
        title: Text(pageTitle, style: const TextStyle(color: navy, fontWeight: FontWeight.w900)),
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () {
          if (stage == _Stage.checkout) Navigator.pop(context); else if (stage == _Stage.payment) go(_Stage.due); else go(_Stage.checkout); })),
      body: SafeArea(child: pageBody())));
}
