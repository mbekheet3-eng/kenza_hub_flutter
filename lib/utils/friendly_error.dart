import 'package:flutter/foundation.dart';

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
    return t('بريدك الإلكتروني غير مؤكد بعد. افتح رسالة التأكيد في بريدك ثم سجل الدخول.',
        'Your email is not confirmed yet. Open the confirmation email, then log in.',
        'Votre e-mail n’est pas encore confirmé. Ouvrez l’e-mail de confirmation puis connectez-vous.');
  }
  if (raw.contains('user already registered') || raw.contains('already been registered')) {
    return t('هذا البريد مسجل بالفعل. سجل الدخول أو استعد كلمة المرور.',
        'This email is already registered. Log in or reset your password.',
        'Cet e-mail est déjà enregistré. Connectez-vous ou réinitialisez le mot de passe.');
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
  if (raw.contains('otp') || raw.contains('token has expired') || raw.contains('invalid token') || raw.contains('code')) {
    if (raw.contains('expired')) {
      return t('انتهت صلاحية الرمز. اطلب رمزًا جديدًا وحاول مرة أخرى.',
          'The code has expired. Request a new code and try again.',
          'Le code a expiré. Demandez un nouveau code et réessayez.');
    }
  }
  if (raw.contains('rate limit') || raw.contains('too many') || raw.contains('429')) {
    return t('حاولت مرات كثيرة في وقت قصير. انتظر قليلًا ثم حاول مرة أخرى.',
        'Too many attempts in a short time. Wait a little, then try again.',
        'Trop de tentatives en peu de temps. Attendez un peu puis réessayez.');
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
