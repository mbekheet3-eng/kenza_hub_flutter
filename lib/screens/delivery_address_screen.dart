import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/egypt_locations.dart';
import '../utils/address_format.dart';
import '../widgets/egypt_location_selector.dart';

class DeliveryAddressScreen extends StatefulWidget {
  const DeliveryAddressScreen({super.key});

  @override
  State<DeliveryAddressScreen> createState() => _DeliveryAddressScreenState();
}

class _DeliveryAddressScreenState extends State<DeliveryAddressScreen> {
  final _address = TextEditingController();
  final _addressDetails = TextEditingController();
  final _landmark = TextEditingController();
  List<Map<String, dynamic>> _areas = [];
  String? _areaId;
  // Cascading governorate/city/district view of the operational
  // area choice. Options are restricted to active service_areas,
  // and picking a district is what sets _areaId (unchanged stored
  // value: service_area_id in the popped result).
  EgyptLocationSelection _areaSelection = EgyptLocationSelection.empty;
  double? _lat;
  double? _lon;
  final MapController _mapController = MapController();
  bool _mapReady = false;
  static const LatLng _cairo = LatLng(30.0444, 31.2357);
  bool _loading = true;
  bool _locating = false;
  bool _resolvingAddress = false;
  bool _addressResolved = false;
  int _addressLookupSequence = 0;
  String? _error;

  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  bool get _fr => Localizations.localeOf(context).languageCode == 'fr';
  String t(String ar, String en, [String? fr]) => _ar ? ar : (_fr ? (fr ?? en) : en);

  @override
  void initState() {
    super.initState();
    _loadAreas();
  }

  Future<void> _loadAreas() async {
    try {
      final rows = await Supabase.instance.client
          .from('service_areas')
          .select('id,governorate,city,name_ar,name_en,name_fr')
          .eq('is_active', true)
          .order('name_ar');
      if (!mounted) return;
      setState(() {
        _areas = List<Map<String, dynamic>>.from(rows);
        _loading = false;
        if (_areas.length == 1) {
          _areaId = _areas.first['id'] as String;
          _areaSelection = _selectionForArea(_areas.first);
        } else {
          // Preselect governorate/city when coverage spans only one
          // of each (today: القاهرة / القاهرة), leaving the district
          // — the actual coverage choice — to the buyer.
          final options = _areas.map(_selectionForArea).toList();
          final governorates = options.map((o) => o.governorate).toSet();
          final cities = options.map((o) => o.city).toSet();
          if (governorates.length == 1 && cities.length == 1) {
            _areaSelection = EgyptLocationSelection(
              governorate: governorates.first,
              city: cities.first,
            );
          }
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      }
    }
  }

  EgyptLocationSelection _selectionForArea(Map<String, dynamic> area) =>
      EgyptLocations.selectionForServiceArea(
        governorate: area['governorate']?.toString() ?? '',
        city: area['city']?.toString() ?? '',
        nameAr: area['name_ar']?.toString() ?? '',
        exactDistrict: true,
      );

  void _onAreaSelectionChanged(EgyptLocationSelection selection) {
    setState(() {
      _areaSelection = selection;
      _areaId = null;
      for (final area in _areas) {
        if (_selectionForArea(area) == selection) {
          _areaId = area['id'] as String?;
          break;
        }
      }
    });
  }

  Future<void> _setMapPoint(LatLng point) async {
    final requestId = ++_addressLookupSequence;
    setState(() {
      _lat = point.latitude;
      _lon = point.longitude;
      _address.clear();
      _addressResolved = false;
      _error = null;
    });
    await _resolveAddress(point.latitude, point.longitude, requestId);
  }

  Future<void> _resolveAddress(double latitude, double longitude, int requestId) async {
    if (mounted) {
      setState(() {
        _resolvingAddress = true;
        _addressResolved = false;
        _error = null;
      });
    }
    try {
      await setLocaleIdentifier(_ar ? 'ar_EG' : (_fr ? 'fr_FR' : 'en_US'));
      final placemarks = await placemarkFromCoordinates(
        latitude,
        longitude,
      );
      if (!mounted || requestId != _addressLookupSequence) return;
      if (placemarks.isEmpty) {
        throw StateError('No address was returned for this map point.');
      }

      final place = placemarks.first;
      final parts = cleanGeneratedAddressParts(
        street: place.street,
        thoroughfare: place.thoroughfare,
        subThoroughfare: place.subThoroughfare,
        subLocality: place.subLocality,
        locality: place.locality,
        administrativeArea: place.administrativeArea,
        country: place.country,
      );

      if (parts.isEmpty) {
        throw StateError('The selected point has no readable address.');
      }

      final address = parts.join(_ar ? '، ' : ', ');
      String? matchedAreaId;
      for (final area in _areas) {
        final names = [
          area['name_ar']?.toString(),
          area['name_en']?.toString(),
        ].whereType<String>().map((name) => name.trim().toLowerCase());
        if (names.any((name) =>
            name.isNotEmpty && parts.any((part) => part.toLowerCase() == name))) {
          matchedAreaId = area['id'] as String?;
          break;
        }
      }

      setState(() {
        _address.text = address;
        _addressResolved = true;
        if (matchedAreaId != null) {
          _areaId = matchedAreaId;
          for (final area in _areas) {
            if (area['id'] == matchedAreaId) {
              _areaSelection = _selectionForArea(area);
              break;
            }
          }
        }
      });
    } catch (_) {
      if (mounted && requestId == _addressLookupSequence) {
        setState(() {
          _addressResolved = false;
          _error = t(
            'تعذر تحديد العنوان تلقائيًا. جرّب تحديد نقطة أخرى على الخريطة.',
            'Could not resolve this point to an address. Try another map point.',
            'Impossible de déterminer automatiquement cette adresse. Essayez un autre point sur la carte.',
          );
        });
      }
    } finally {
      if (mounted && requestId == _addressLookupSequence) {
        setState(() => _resolvingAddress = false);
      }
    }
  }

  Future<void> _getLocation() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(t(
          'فعّل خدمة الموقع على هاتفك أولاً.',
          'Turn on location services first.',
        ));
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(t(
          'اسمح لكنزا باستخدام الموقع.',
          'Allow Kenza to access your location.',
        ));
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      await _setMapPoint(point);
      if (_mapReady) _mapController.move(point, 16);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _continue() {
    if (_areaId == null ||
        !_addressResolved ||
        _address.text.trim().length < 5 ||
        _lat == null ||
        _lon == null ||
        _resolvingAddress) {
      setState(() => _error = t(
        'حدد موقعك وانتظر تعبئة العنوان تلقائيًا، ثم اختر منطقة التشغيل.',
        'Set your location, wait for the address to fill automatically, and choose the service area.',
        'Définissez votre position, attendez le remplissage automatique de l’adresse, puis choisissez la zone de service.',
      ));
      return;
    }

    final details = _addressDetails.text.trim();
    final fullAddress = details.isEmpty
        ? _address.text.trim()
        : '${_address.text.trim()}، $details';

    Navigator.pop(context, {
      'service_area_id': _areaId,
      'address': fullAddress,
      'landmark': _landmark.text.trim(),
      'latitude': _lat,
      'longitude': _lon,
    });
  }

  @override
  void dispose() {
    _address.dispose();
    _addressDetails.dispose();
    _landmark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('عنوان التوصيل', 'Delivery address'))),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    t('حدد منطقة التشغيل الأقرب لعنوانك',
                        'Choose the operational area for your address'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  if (_areas.isEmpty)
                    Text(
                      t('لا توجد مناطق توصيل مفعّلة حاليًا.',
                          'No delivery areas are active yet.'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    )
                  else
                    EgyptLocationSelector(
                    selection: _areaSelection,
                    districtOptional: false,
                    // Only covered places are offered: choosing a
                    // district here is choosing the operational
                    // area, so the full Egypt dataset would promise
                    // delivery Kenza does not cover yet.
                    restrictedOptions:
                        _areas.map(_selectionForArea).toList(),
                    helperText: t(
                      'تظهر فقط المحافظات والمدن والأحياء التي يغطيها التوصيل حاليًا.',
                      'Only governorates, cities and districts covered by delivery are shown.',
                      'Seuls les gouvernorats, villes et quartiers couverts sont affichés.',
                    ),
                    onChanged: _onAreaSelectionChanged,
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _address,
                    readOnly: true,
                    minLines: 2,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: t('العنوان المحدد تلقائيًا',
                          'Automatically detected address'),
                      helperText: _resolvingAddress
                          ? t('جارٍ تحديد العنوان...', 'Resolving address...')
                          : t('يتم تحديده من موقعك على الخريطة ولا يمكن استبداله بعنوان غير مرتبط بالموقع.',
                              'Resolved from your map location to prevent an unrelated address.'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _addressDetails,
                    minLines: 1,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: t('رقم العقار والدور والشقة (اختياري)',
                          'Building, floor and apartment (optional)'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _landmark,
                    decoration: InputDecoration(
                      labelText: t('علامة مميزة (اختياري)', 'Landmark (optional)'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    t('حدد نقطة التوصيل على الخريطة',
                        'Tap the map to set your delivery point'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 260,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: _lat == null
                              ? _cairo
                              : LatLng(_lat!, _lon!),
                          initialZoom: _lat == null ? 11 : 15,
                          onMapReady: () {
                            _mapReady = true;
                            if (_lat != null && _lon != null) {
                              _mapController.move(
                                LatLng(_lat!, _lon!),
                                15,
                              );
                            }
                          },
                          onTap: (_, point) => _setMapPoint(point),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.kenza.hub',
                          ),
                          if (_lat != null && _lon != null)
                            MarkerLayer(
                              markers: [
                                Marker(
                                  point: LatLng(_lat!, _lon!),
                                  width: 44,
                                  height: 44,
                                  child: const Icon(
                                    Icons.location_pin,
                                    size: 42,
                                    color: Colors.red,
                                  ),
                                ),
                              ],
                            ),
                          RichAttributionWidget(
                            attributions: [
                              TextSourceAttribution(
                                  '© OpenStreetMap contributors'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _locating || _resolvingAddress
                        ? null
                        : _getLocation,
                    icon: _locating || _resolvingAddress
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: Text(_locating
                        ? t('جارٍ تحديد الموقع...', 'Getting location...')
                        : _resolvingAddress
                            ? t('جارٍ تعبئة العنوان...', 'Filling address...')
                            : _lat == null
                                ? t('تحديد موقعي الحالي', 'Use my current location')
                                : t('تم تحديد الموقع ✓', 'Location captured ✓')),
                  ),
                  if (_lat != null && _lon != null)
                    Text(
                      '${_lat!.toStringAsFixed(6)} , ${_lon!.toStringAsFixed(6)}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _resolvingAddress ? null : _continue,
                    child: Text(t('متابعة وفحص التغطية',
                        'Continue to coverage check')),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    t(
                      'سيتم قياس مسافة الطريق الفعلية من مركز منطقة التشغيل. لا يتم حفظ الطلب إذا كان العنوان خارج نطاق التوصيل.',
                      'Driving distance is checked from the operational area center. No order is created outside delivery coverage.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      );
}
