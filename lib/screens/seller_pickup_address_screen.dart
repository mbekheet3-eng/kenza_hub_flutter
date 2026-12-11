import 'dart:async';
import '../utils/friendly_error.dart';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/map_tiles.dart';

class SellerPickupAddressScreen extends StatefulWidget {
  const SellerPickupAddressScreen({super.key});

  @override
  State<SellerPickupAddressScreen> createState() => _SellerPickupAddressScreenState();
}

class _SellerPickupAddressScreenState extends State<SellerPickupAddressScreen> {
  final _client = Supabase.instance.client;
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  final _phone = TextEditingController();
  final _instructions = TextEditingController();
  final _mapController = MapController();

  double? _latitude;
  double? _longitude;
  bool _mapReady = false;
  bool _loading = true;
  bool _locating = false;
  bool _saving = false;
  bool _mapTilesFailed = false;
  int _tileErrorCount = 0;
  int _tileRetryKey = 0;
  bool _useOsmFallback = false;
  String? _error;
  String? _success;
  StreamSubscription<ServiceStatus>? _serviceStatusSub;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  bool get _fr => Localizations.localeOf(context).languageCode == 'fr';

  String t(String ar, String en, [String? fr]) =>
      _ar ? ar : _fr ? (fr ?? en) : en;

  @override
  void initState() {
    super.initState();
    _phone.text = _client.auth.currentUser?.phone ?? '';
    _loadAddress();
    _serviceStatusSub = Geolocator.getServiceStatusStream().listen((status) {
      if (status == ServiceStatus.enabled && mounted && _error != null) {
        setState(() => _error = null);
      }
    });
  }

  Future<void> _loadAddress() async {
    try {
      final user = _client.auth.currentUser;
      if (user == null) throw Exception(t('سجّل الدخول أولاً.', 'Please sign in first.'));
      final row = await _client
          .from('seller_pickup_addresses')
          .select('address,landmark,contact_phone,pickup_instructions,latitude,longitude')
          .eq('user_id', user.id)
          .maybeSingle();
      if (!mounted) return;
      if (row != null) {
        _address.text = row['address'] as String? ?? '';
        _landmark.text = row['landmark'] as String? ?? '';
        _phone.text = row['contact_phone'] as String? ?? _phone.text;
        _instructions.text = row['pickup_instructions'] as String? ?? '';
        _latitude = (row['latitude'] as num?)?.toDouble();
        _longitude = (row['longitude'] as num?)?.toDouble();
      }
      setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = friendlyError(e, Localizations.localeOf(context).languageCode).replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _getCurrentLocation() async {
    setState(() { _locating = true; _error = null; _success = null; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        if (!await Geolocator.isLocationServiceEnabled()) {
          await Geolocator.openLocationSettings();
          throw Exception(t('فعّل خدمة الموقع على هاتفك أولاً.', 'Turn on location services first.', 'Activez d’abord les services de localisation.'));
        }
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(t('اسمح لكنزا باستخدام موقع الهاتف.', 'Allow Kenza to access your location.', 'Autorisez Kenza à accéder à votre position.'));
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
        _error = null;
      });
      if (_mapReady) {
        _mapController.move(LatLng(position.latitude, position.longitude), 16);
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, Localizations.localeOf(context).languageCode).replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    final user = _client.auth.currentUser;
    final phone = _phone.text.trim();
    if (user == null) return;
    if (_address.text.trim().length < 5 ||
        phone.replaceAll(RegExp(r'[^0-9+]'), '').length < 8 ||
        _latitude == null ||
        _longitude == null) {
      setState(() => _error = t(
        'اكتب عنوان الاستلام ورقم هاتف صحيح وحدد نقطة الاستلام على الخريطة.',
        'Enter a pickup address, a valid contact phone, and select the pickup point on the map.',
        'Saisissez une adresse, un téléphone valide et choisissez le point de collecte sur la carte.',
      ));
      return;
    }

    setState(() { _saving = true; _error = null; _success = null; });
    try {
      await _client.from('seller_pickup_addresses').upsert({
        'user_id': user.id,
        'address': _address.text.trim(),
        'landmark': _landmark.text.trim().isEmpty ? null : _landmark.text.trim(),
        'contact_phone': phone,
        'pickup_instructions': _instructions.text.trim().isEmpty ? null : _instructions.text.trim(),
        'latitude': _latitude,
        'longitude': _longitude,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id');
      if (!mounted) return;
      setState(() => _success = t(
        'تم حفظ عنوان الاستلام بنجاح. لن يظهر عنوانك للزوار.',
        'Pickup address saved. Your address is not visible to public visitors.',
        'Adresse de collecte enregistrée. Elle n’est pas visible publiquement.',
      ));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, Localizations.localeOf(context).languageCode));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _serviceStatusSub?.cancel();
    _address.dispose();
    _landmark.dispose();
    _phone.dispose();
    _instructions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const cairo = LatLng(30.0444, 31.2357);
    final selected = _latitude != null && _longitude != null
        ? LatLng(_latitude!, _longitude!)
        : null;

    return Scaffold(
      appBar: AppBar(title: Text(t('عناوين الاستلام', 'Pickup address', 'Adresse de collecte'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  t(
                    'أضف العنوان الذي سيستلم منه مندوب الشحن منتجاتك. هذا العنوان خاص ولا يظهر على ملفك العام.',
                    'Add the address where the courier should collect your items. It is private and never shown on your public profile.',
                    'Ajoutez l’adresse où le livreur récupérera vos articles. Elle reste privée et n’apparaît pas sur votre profil public.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _address,
                  minLines: 2,
                  maxLines: 3,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: t('عنوان الاستلام بالتفصيل', 'Full pickup address', 'Adresse complète de collecte'),
                    hintText: t('المحافظة، المنطقة، الشارع، رقم العقار، الدور والشقة', 'City, area, street, building, floor and apartment', 'Ville, quartier, rue, immeuble, étage et appartement'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _landmark,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: t('علامة مميزة (اختياري)', 'Landmark (optional)', 'Repère (facultatif)'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: t('رقم هاتف التواصل مع المندوب', 'Courier contact phone', 'Téléphone de contact du livreur'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _instructions,
                  minLines: 2,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: t('تعليمات الاستلام (اختياري)', 'Pickup instructions (optional)', 'Instructions de collecte (facultatif)'),
                    hintText: t('مواعيد مناسبة أو تفاصيل تساعد المندوب', 'Suitable pickup times or helpful directions', 'Horaires ou indications utiles au livreur'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  t('حدد نقطة الاستلام على الخريطة', 'Set the pickup point on the map', 'Définir le point de collecte sur la carte'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 270,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: selected ?? cairo,
                        initialZoom: selected == null ? 11 : 15,
                        onMapReady: () {
                          _mapReady = true;
                          if (selected != null) _mapController.move(selected, 15);
                        },
                        onTap: (_, point) => setState(() {
                          _latitude = point.latitude;
                          _longitude = point.longitude;
                          _error = null;
                        }),
                      ),
                      children: [
                        TileLayer(
                          key: ValueKey(_tileRetryKey),
                          urlTemplate: _useOsmFallback
                              ? MapTiles.osmUrlTemplate
                              : MapTiles.urlTemplate,
                          userAgentPackageName: 'com.kenza.hub',
                          errorTileCallback: (tile, error, stackTrace) {
                            _tileErrorCount++;
                            if (_tileErrorCount >= 4 && mounted) {
                              if (MapTiles.usesStadia && !_useOsmFallback) {
                                // Stadia failed: fall back to OpenStreetMap.
                                setState(() {
                                  _useOsmFallback = true;
                                  _tileErrorCount = 0;
                                  _tileRetryKey++;
                                  _mapTilesFailed = false;
                                });
                              } else if (!_mapTilesFailed) {
                                setState(() => _mapTilesFailed = true);
                              }
                            }
                          },
                        ),
                        if (selected != null)
                          MarkerLayer(markers: [
                            Marker(
                              point: selected,
                              width: 44,
                              height: 44,
                              child: const Icon(Icons.location_pin, size: 42, color: Colors.red),
                            ),
                          ]),
                        RichAttributionWidget(
                          attributions: [TextSourceAttribution(MapTiles.attribution)],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_mapTilesFailed) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t(
                            'الخريطة ما حمّلتش. تقدر تعيد المحاولة، أو تحدد موقعك بزر الموقع وتكتب العنوان بنفسك.',
                            'The map did not load. Retry, or use the location button and enter your address manually.',
                            'La carte ne s’est pas chargée. Réessayez ou utilisez votre position et saisissez l’adresse manuellement.',
                          ),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _mapTilesFailed = false;
                          _useOsmFallback = false;
                          _tileErrorCount = 0;
                          _tileRetryKey++;
                        }),
                        child: Text(t('إعادة محاولة', 'Retry', 'Réessayer')),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _locating ? null : _getCurrentLocation,
                  icon: _locating
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.my_location),
                  label: Text(t('تحديد موقعي تلقائيًا', 'Use my current location', 'Utiliser ma position actuelle')),
                ),
                if (selected != null)
                  Text(
                    t('تم تحديد موقعك على الخريطة ✓', 'Your location is set on the map ✓'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                Text(
                  t('يمكنك تحريك العلامة بالضغط على المكان الصحيح في الخريطة. لا نستخدم عنوان الاستلام لتحديد أهلية عنوان المشتري للتوصيل.', 'Tap the correct spot on the map to move the pin. The pickup address is separate from the buyer delivery coverage check.', 'Touchez la carte pour déplacer le repère. Cette adresse est distincte du contrôle de zone de livraison de l’acheteur.'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                if (_success != null) ...[
                  const SizedBox(height: 12),
                  Text(_success!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(t('حفظ عنوان الاستلام', 'Save pickup address', 'Enregistrer l’adresse')),
                ),
              ],
            ),
    );
  }
}
