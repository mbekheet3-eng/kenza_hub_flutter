import 'package:flutter/foundation.dart';

/// True when Supabase refused login because the signup email was never
/// confirmed (error code `email_not_confirmed`). The login screen uses
/// this to offer the signup-code flow instead of a dead-end message.
bool isEmailNotConfirmedError(Object error) {
  final raw = error.toString().toLowerCase();
  return raw.contains('email_not_confirmed') ||
      raw.contains('email not confirmed');
}

/// True when the server refused because codes/requests came too fast.
/// Only then should a resend countdown restart; a network failure must
/// leave resend available immediately.
bool isRateLimitError(Object error) {
  final raw = error.toString().toLowerCase();
  return raw.contains('only request this after') ||
      raw.contains('for security purposes') ||
      raw.contains('over_email_send_rate_limit') ||
      raw.contains('over_request_rate_limit') ||
      raw.contains('rate limit') ||
      raw.contains('too many') ||
      raw.contains('429');
}

/// Maps raw backend/auth errors to a precise, user-readable message.
/// Raw technical text is logged only, never shown to the user.
String friendlyError(Object error, String languageCode, {String? fallback}) {
  debugPrint('Kenza error: $error');
  final raw = error.toString().toLowerCase();
  String t(String ar, String en, String fr) =>
      languageCode == 'ar' ? ar : languageCode == 'fr' ? fr : en;

  if (raw.contains('invalid login credentials') ||
      raw.contains('invalid_credentials') ||
      raw.contains('invalid email or password')) {
    return t('البريد الإلكتروني أو كلمة المرور غير صحيحة. تأكد منهما وحاول مرة أخرى.',
        'Email or password is incorrect. Check both and try again.',
        'E-mail ou mot de passe incorrect. Vérifiez-les et réessayez.');
  }
  if (raw.contains('email not confirmed') || raw.contains('email_not_confirmed')) {
    return t('بريدك الإلكتروني غير مؤكد بعد. أدخل رمز التأكيد المكوّن من ٦ أرقام المرسل إلى بريدك، أو اطلب رمزًا جديدًا.',
        'Your email is not confirmed yet. Enter the 6-digit confirmation code sent to your email, or request a new code.',
        'Votre e-mail n’est pas encore confirmé. Saisissez le code de confirmation à 6 chiffres envoyé à votre adresse, ou demandez-en un nouveau.');
  }
  if (raw.contains('user already registered') ||
      raw.contains('already been registered') ||
      raw.contains('user_already_exists')) {
    return t('هذا البريد مسجل بالفعل في كنزا، فمش هنبعت رمز تأكيد جديد. سجل الدخول، أو استخدم «هل نسيت كلمة المرور؟» لو نسيتها.',
        'This email is already registered on Kanza, so no new confirmation code will be sent. Log in, or use "Forgot password?" if you forgot it.',
        'Cet e-mail est déjà enregistré sur Kanza : aucun nouveau code de confirmation ne sera envoyé. Connectez-vous, ou utilisez « Mot de passe oublié ? ».');
  }
  if (raw.contains('password') && (raw.contains('weak') || raw.contains('at least') || raw.contains('characters'))) {
    return t('كلمة المرور ضعيفة. استخدم ٨ أحرف على الأقل فيها حرف كبير وصغير ورمز خاص.',
        'Password is too weak. Use at least 8 characters with upper, lower and a special character.',
        'Mot de passe trop faible. Utilisez au moins 8 caractères avec majuscule, minuscule et symbole.');
  }
  if (raw.contains('invalid') && raw.contains('email')) {
    return t('صيغة البريد الإلكتروني غير صحيحة. راجع البريد وحاول مرة أخرى.',
        'The email format is invalid. Check the email and try again.',
        'Le format de l’e-mail est invalide. Vérifiez-le et réessayez.');
  }
  if (raw.contains('only request this after') ||
      raw.contains('for security purposes')) {
    return t('لسه بدري على إعادة الإرسال. استنى لحد ما العدّاد يخلص وبعدين اطلب رمزًا جديدًا، واستخدم أحدث رمز يوصلك بس.',
        'It is too soon to resend. Wait for the countdown to finish, then request a new code, and use only the newest code you receive.',
        'Trop tôt pour renvoyer. Attendez la fin du compte à rebours, demandez un nouveau code et utilisez uniquement le plus récent.');
  }
  if (raw.contains('otp_expired') ||
      raw.contains('token has expired') ||
      raw.contains('invalid token')) {
    // Supabase returns this same error for a wrong, replaced, already-used
    // or truly expired code; it does not say which. Say exactly that
    // instead of claiming the code merely expired.
    return t('الرمز ده مش شغال: يا إما غلط، أو انتهت صلاحيته (١٥ دقيقة)، أو فيه رمز أحدث اتبعت بعده. استخدم أحدث رمز وصلك، أو اطلب رمزًا جديدًا.',
        'This code does not work: it is either wrong, expired (15 minutes), or a newer code was sent after it. Use the newest code you received, or request a new one.',
        'Ce code ne fonctionne pas : il est faux, expiré (15 minutes), ou un code plus récent a été envoyé après. Utilisez le plus récent ou demandez-en un nouveau.');
  }
  if (raw.contains('facebook_no_id_token_fallback_failed')) {
    return t('فيسبوك ما رجعش بيانات إكمال الدخول، والطريقة البديلة ما اشتغلتش. حاول مرة تانية، أو سجل بالبريد الإلكتروني أو جوجل.',
        'Facebook did not return the data needed to finish sign-in, and the fallback did not work. Try again, or sign in with email or Google.',
        'Facebook n’a pas renvoyé les données nécessaires pour terminer la connexion, et la solution de secours a échoué. Réessayez, ou connectez-vous par e-mail ou Google.');
  }
  if (raw.contains('facebook_supabase_rejected') ||
      raw.contains('facebook_no_session')) {
    return t('وصلنا لفيسبوك لكن كنزا ما قدرتش تنشئ جلستك. حاول مرة تانية، ولو اتكررت سجل بالبريد الإلكتروني أو جوجل وبلغنا.',
        'We reached Facebook but Kenza could not create your session. Try again; if it repeats, sign in with email or Google and let us know.',
        'Nous avons joint Facebook mais Kenza n’a pas pu créer votre session. Réessayez ; si cela se répète, connectez-vous par e-mail ou Google et prévenez-nous.');
  }
  if (raw.contains('facebook_login_failed')) {
    return t('فيسبوك رفض إكمال تسجيل الدخول. تأكد إن حساب فيسبوك شغال وحاول مرة تانية، أو سجل بالبريد الإلكتروني.',
        'Facebook refused to complete sign-in. Check your Facebook account and try again, or sign in with email.',
        'Facebook a refusé de terminer la connexion. Vérifiez votre compte Facebook et réessayez, ou connectez-vous par e-mail.');
  }
  if (raw.contains('provider is not enabled') || raw.contains('unsupported provider')) {
    return t('طريقة تسجيل الدخول دي مش مفعّلة حاليًا. سجل بالبريد الإلكتروني أو جوجل.',
        'This sign-in method is not enabled right now. Sign in with email or Google.',
        'Cette méthode de connexion n’est pas activée pour le moment. Connectez-vous par e-mail ou Google.');
  }
  if (raw.contains('rate limit') || raw.contains('too many') || raw.contains('429')) {
    return t('حاولت مرات كثيرة في وقت قصير. انتظر قليلًا ثم حاول مرة أخرى.',
        'Too many attempts in a short time. Wait a little, then try again.',
        'Trop de tentatives en peu de temps. Attendez un peu puis réessayez.');
  }
  if (raw.contains('timeoutexception') || raw.contains('timed out')) {
    return t('التحميل أخد وقت طويل قوي والاتصال بطيء. تأكد من الشبكة ودوس إعادة المحاولة.',
        'Loading took too long and the connection is slow. Check your network and tap retry.',
        'Le chargement a pris trop de temps, connexion lente. Vérifiez le réseau et réessayez.');
  }
  if (raw.contains('socket') || raw.contains('network') || raw.contains('connection') ||
      raw.contains('timeout') || raw.contains('failed host lookup') || raw.contains('clientexception')) {
    return t('لا يوجد اتصال بالإنترنت أو الاتصال ضعيف. تأكد من الشبكة وحاول مرة أخرى.',
        'No internet connection, or it is weak. Check your network and try again.',
        'Pas de connexion Internet ou connexion faible. Vérifiez le réseau et réessayez.');
  }
  if (raw.contains('permission denied') || raw.contains('42501') || raw.contains('unauthorized') ||
      raw.contains('row-level security') || raw.contains('not authorized')) {
    return t('ليس لديك صلاحية لتنفيذ هذا الإجراء. سجل الدخول بحسابك وحاول مرة أخرى.',
        'You do not have permission for this action. Log in with your account and try again.',
        'Vous n’avez pas la permission pour cette action. Connectez-vous et réessayez.');
  }
  if (raw.contains('not found') || raw.contains('pgrst116') || raw.contains('no rows')) {
    return t('العنصر المطلوب غير موجود، ربما حُذف أو تغيّر. حدّث الصفحة وحاول مرة أخرى.',
        'The requested item was not found; it may have been deleted or changed. Refresh and try again.',
        'Élément introuvable ; il a peut-être été supprimé ou modifié. Actualisez et réessayez.');
  }
  if (raw.contains('duplicate') || raw.contains('23505') || raw.contains('unique')) {
    return t('هذا العنصر موجود بالفعل، فلا يمكن إضافته مرة أخرى.',
        'This item already exists and cannot be added again.',
        'Cet élément existe déjà et ne peut pas être ajouté à nouveau.');
  }
  if (raw.contains('foreign key') || raw.contains('23503')) {
    return t('لا يمكن إتمام الإجراء لأن له بيانات مرتبطة، مثل طلبات سابقة.',
        'This cannot be completed because related data exists, such as previous orders.',
        'Impossible de terminer car des données liées existent, comme des commandes précédentes.');
  }
  if (raw.contains('products_condition_check')) {
    // The four declared conditions are not enabled on this server yet
    // (migration pending). The listing was NOT saved with a downgraded
    // legacy condition; say so precisely instead of a generic error.
    return t('حالة المنتج المختارة لسه مش مفعّلة على الخادم، فالإعلان ما اتحفظش بيها وما بدّلناهاش بـ«مستعمل». اختر «جديد» لو ينطبق على منتجك، أو استنى تفعيل الحالات الجديدة.',
        'The selected product condition is not enabled on the server yet, so the listing was not saved with it and was not downgraded to "Used". Choose "New" if it applies, or wait until the new conditions are enabled.',
        'L’état choisi n’est pas encore activé sur le serveur ; l’annonce n’a pas été enregistrée avec cet état et n’a pas été rétrogradée en « Occasion ». Choisissez « Neuf » si cela s’applique, ou attendez l’activation des nouveaux états.');
  }
  if (raw.contains('products_defect_details_required')) {
    return t('اخترت «مستعمل فيه عيب»، فلازم تكتب العيب بوضوح في خانة العيوب قبل الحفظ.',
        'You chose "Used, with a defect", so the defect must be described clearly in the defects field before saving.',
        'Vous avez choisi « Occasion, avec un défaut » ; décrivez clairement le défaut avant d’enregistrer.');
  }

  // Auction RPC error codes (precise, never raw).
  if (raw.contains('auction_bid_too_low')) {
    return t('مزايدتك أقل من الحد الأدنى الحالي. ارفع أقصى سعر وحاول مرة أخرى.',
        'Your bid is below the current minimum. Raise your maximum and try again.',
        'Votre enchère est sous le minimum actuel. Augmentez votre maximum et réessayez.');
  }
  if (raw.contains('auction_own_listing')) {
    return t('ده إعلانك، فما ينفعش تزايد على مزادك.',
        'This is your own listing, so you cannot bid on your auction.',
        'C’est votre annonce : vous ne pouvez pas enchérir sur votre propre enchère.');
  }
  if (raw.contains('auction_ended')) {
    return t('المزاد ده انتهى خلاص. حدّث الصفحة عشان تشوف النتيجة.',
        'This auction has already ended. Refresh to see the result.',
        'Cette enchère est déjà terminée. Actualisez pour voir le résultat.');
  }
  if (raw.contains('auction_buy_now_unavailable')) {
    return t('الشراء الفوري ما بقاش متاح، لأن المزايدة بدأت أو المزاد انتهى.',
        'Buy now is no longer available because bidding has started or the auction ended.',
        'L’achat immédiat n’est plus disponible : les enchères ont commencé ou sont terminées.');
  }
  if (raw.contains('auction_listing_use_bidding')) {
    return t('المنتج ده في مزاد شغال، فالشراء بيكون بالمزايدة بس لحد ما المزاد يخلص.',
        'This item is in a live auction, so it can only be bought by bidding until the auction ends.',
        'Cet article est en enchère en cours : il ne peut être acheté qu’en enchérissant jusqu’à la fin.');
  }
  if (raw.contains('auction_listing_locked')) {
    return t('ما ينفعش تعدّل سعر أو كمية أو جمهور إعلان في مزاد شغال. استنى المزاد يخلص أو الغيه قبل أي مزايدة.',
        'You cannot change the price, quantity or audience of a listing in a live auction. Wait for it to end, or cancel it before any bid.',
        'Vous ne pouvez pas modifier prix, quantité ou audience pendant une enchère en cours. Attendez la fin ou annulez avant toute enchère.');
  }
  if (raw.contains('auction_cancel_has_bids')) {
    return t('ما ينفعش تلغي المزاد بعد ما جت عليه مزايدات.',
        'You cannot cancel the auction after bids have been placed.',
        'Vous ne pouvez pas annuler l’enchère après des offres.');
  }
  if (raw.contains('auction_already_active')) {
    return t('المنتج ده عليه مزاد شغال بالفعل.',
        'This item already has a live auction.',
        'Cet article a déjà une enchère en cours.');
  }
  if (raw.contains('auction_single_item_only')) {
    return t('المزاد لمنتج واحد بكمية واحدة ومن غير ألوان أو مقاسات متعددة.',
        'Auctions are for a single item with quantity one and no color/size variants.',
        'Les enchères concernent un article unique, quantité un, sans variantes couleur/taille.');
  }
  if (raw.contains('auction_product_has_active_order')) {
    return t('المنتج ده عليه طلب شراء قائم، فما ينفعش يبدأ مزاد دلوقتي.',
        'This item has an active purchase order, so an auction cannot start now.',
        'Cet article a une commande en cours : impossible de lancer une enchère maintenant.');
  }
  if (raw.contains('auction_reserve_below_start')) {
    return t('الحد الأدنى السري لازم يكون أكبر من سعر البداية أو يساويه.',
        'The secret reserve must be at least the starting price.',
        'Le prix de réserve secret doit être au moins le prix de départ.');
  }
  if (raw.contains('auction_invalid_buy_now_price')) {
    return t('سعر الشراء الفوري لازم يكون أكبر من سعر البداية، وما يقلش عن الحد الأدنى السري.',
        'The buy-now price must be above the starting price and not below the secret reserve.',
        'Le prix d’achat immédiat doit dépasser le prix de départ et ne pas être sous la réserve secrète.');
  }
  if (raw.contains('auction_invalid_duration')) {
    return t('مدة المزاد لازم تكون يوم أو ٣ أو ٥ أو ٧ أيام.',
        'Auction duration must be 1, 3, 5 or 7 days.',
        'La durée doit être de 1, 3, 5 ou 7 jours.');
  }
  if (raw.contains('auction_audience_restricted')) {
    return t('الإعلان ده مقصور على جمهور معين اختاره البائع، فما ينفعش تزايد عليه.',
        'This listing is restricted to an audience chosen by the seller, so you cannot bid on it.',
        'Cette annonce est réservée à un public choisi par le vendeur : enchère impossible.');
  }
  if (raw.contains('auction_account_not_active')) {
    return t('حسابك مش مفعّل حاليًا، فما ينفعش تزايد أو تبدأ مزاد.',
        'Your account is not active right now, so you cannot bid or start an auction.',
        'Votre compte n’est pas actif : enchère impossible pour le moment.');
  }
  if (raw.contains('auction_not_your_product')) {
    return t('المنتج ده مش بتاعك، فما ينفعش تبدأ أو تلغي مزاده.',
        'This item is not yours, so you cannot start or cancel its auction.',
        'Cet article ne vous appartient pas : impossible de lancer ou d’annuler son enchère.');
  }
  if (raw.contains('auction_listing_unavailable') || raw.contains('auction_not_found')) {
    return t('المزاد ده مش متاح دلوقتي. حدّث الصفحة وحاول مرة أخرى.',
        'This auction is not available right now. Refresh and try again.',
        'Cette enchère n’est pas disponible pour le moment. Actualisez et réessayez.');
  }
  if (raw.contains('auction_product_has_active_offer')) {
    return t('المنتج ده عليه عرض سعر قائم، فما ينفعش يبدأ مزاد دلوقتي.',
        'This item has an active price offer, so an auction cannot start now.',
        'Cet article a une offre de prix en cours : impossible de lancer une enchère maintenant.');
  }
  if (raw.contains('auction_product_in_active_bundle')) {
    return t('المنتج ده داخل طلب مجموعة قائم، فما ينفعش يبدأ مزاد دلوقتي.',
        'This item is in an active bundle order, so an auction cannot start now.',
        'Cet article est dans une commande groupée en cours : impossible de lancer une enchère maintenant.');
  }
  if (raw.contains('auction_review_product_invalid')) {
    return t('ما ينفعش الموافقة على المزاد لأن حالة المنتج اتغيرت (اتباع أو عليه طلب/عرض أو حساب البائع مجمّد). راجع المنتج الأول.',
        'This auction cannot be approved because the listing changed (sold, has an order/offer, or the seller is frozen). Review the listing first.',
        'Cette enchère ne peut pas être approuvée car l’annonce a changé. Vérifiez l’annonce d’abord.');
  }
  if (raw.contains('auction_order_no_postponement')) {
    return t('طلب المزاد ما ينفعش يتأجل؛ الدفع خلال ٢٤ ساعة من الفوز.',
        'Auction orders cannot be postponed; payment is due within 24 hours of winning.',
        'Les commandes d’enchère ne peuvent pas être reportées ; paiement sous 24 heures.');
  }
  if (raw.contains('paid_order_cannot_be_cancelled') ||
      raw.contains('paid_order_no_postponement')) {
    return t('الطلب ده مدفوع، فما ينفعش يتلغي أو يتأجل من هنا. تواصل مع الدعم لو في مشكلة.',
        'This order is paid, so it cannot be cancelled or postponed here. Contact support if there is a problem.',
        'Cette commande est payée : impossible de l’annuler ou de la reporter ici. Contactez le support.');
  }
  if (raw.contains('online_payment_required_before_delivery')) {
    return t('لازم الدفع يتم الأول قبل تأكيد التسليم أو الاستلام.',
        'Payment must be completed before delivery or receipt can be confirmed.',
        'Le paiement doit être effectué avant de confirmer la livraison ou la réception.');
  }
  if (raw.contains('auction_')) {
    return t('تعذر إتمام إجراء المزاد. راجع البيانات وحاول مرة أخرى.',
        'The auction action could not be completed. Check the details and try again.',
        'L’action d’enchère n’a pas pu aboutir. Vérifiez et réessayez.');
  }
  if (raw.contains('check constraint') || raw.contains('23514') || raw.contains('invalid input')) {
    return t('بعض البيانات المدخلة غير صحيحة. راجع الخانات وحاول مرة أخرى.',
        'Some entered data is invalid. Review the fields and try again.',
        'Certaines données saisies sont invalides. Vérifiez les champs et réessayez.');
  }
  if (raw.contains('storage') || raw.contains('bucket') || raw.contains('signed url')) {
    return t('تعذر تحميل الصورة. تأكد من الاتصال وحاول مرة أخرى.',
        'The image could not be loaded. Check your connection and try again.',
        'Impossible de charger l’image. Vérifiez la connexion et réessayez.');
  }
  // App-thrown Exception with a readable (Arabic) message: keep it.
  final cleaned = error.toString().replaceFirst('Exception: ', '').trim();
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(cleaned) && !cleaned.contains('Postgrest')) {
    return cleaned;
  }
  return fallback ??
      t('حدث خطأ غير متوقع. حاول مرة أخرى، وإن استمر أخبرنا بما كنت تفعله.',
          'An unexpected error occurred. Try again, and if it persists tell us what you were doing.',
          'Une erreur inattendue est survenue. Réessayez et, si elle persiste, dites-nous ce que vous faisiez.');
}
