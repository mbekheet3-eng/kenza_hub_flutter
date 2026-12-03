import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DeliveryAddressScreen extends StatefulWidget {
  const DeliveryAddressScreen({super.key});
  @override
  State<DeliveryAddressScreen> createState() => _DeliveryAddressScreenState();
}
class _DeliveryAddressScreenState extends State<DeliveryAddressScreen> {
  final _address = TextEditingController();
  final _landmark = TextEditingController();
  List<Map<String, dynamic>> _areas = [];
  String? _areaId;
  double? _lat, _lon;
  final MapController _mapController = MapController();
  bool _mapReady = false;
  static const LatLng _cairo = LatLng(30.0444, 31.2357);
  bool _loading = true, _locating = false;
  String? _error;
  bool get _ar => Localizations.localeOf(context).languageCode == 'ar';
  String t(String a, String e) => _ar ? a : e;

  @override
  void initState() { super.initState(); _loadAreas(); }
  Future<void> _loadAreas() async {
    try {
      final rows = await Supabase.instance.client.from('service_areas')
        .select('id,name_ar,name_en').eq('is_active', true).order('name_ar');
      if (!mounted) return;
      setState(() { _areas=List<Map<String,dynamic>>.from(rows); _loading=false; if(_areas.length==1) _areaId=_areas.first['id'] as String; });
    } catch(e) { if(mounted) setState((){_loading=false;_error=e.toString();}); }
  }
  Future<void> _getLocation() async {
    setState((){_locating=true;_error=null;});
    try {
      if(!await Geolocator.isLocationServiceEnabled()) throw Exception(t('فعّل خدمة الموقع على هاتفك أولاً.','Turn on location services first.'));
      var permission=await Geolocator.checkPermission();
      if(permission==LocationPermission.denied) permission=await Geolocator.requestPermission();
      if(permission==LocationPermission.denied||permission==LocationPermission.deniedForever) throw Exception(t('اسمح لكنزا باستخدام الموقع.','Allow Kenza to access your location.'));
      final p=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.high,timeLimit:Duration(seconds:20)));
      if(!mounted)return;
      setState((){_lat=p.latitude;_lon=p.longitude;});
      if (_mapReady) _mapController.move(LatLng(p.latitude,p.longitude), 16);
    } catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_locating=false);}
  }
  void _continue(){
    if(_areaId==null||_address.text.trim().length<5||_lat==null||_lon==null){
      setState(()=>_error=t('اختر منطقة التشغيل، واكتب العنوان، وحدد موقعك.','Choose an area, enter your address, and set your location.'));return;
    }
    Navigator.pop(context,{'service_area_id':_areaId,'address':_address.text.trim(),'landmark':_landmark.text.trim(),'latitude':_lat,'longitude':_lon});
  }
  @override
  void dispose(){_address.dispose();_landmark.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(t('عنوان التوصيل','Delivery address'))),
    body:_loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(20),children:[
      Text(t('حدد منطقة التشغيل الأقرب لعنوانك','Choose the operational area for your address'),style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:10),
      DropdownButtonFormField<String>(
        isExpanded: true,
        value:_areaId,decoration:InputDecoration(labelText:t('منطقة التشغيل','Operational area'),border:const OutlineInputBorder()),
        items:_areas.map((a)=>DropdownMenuItem<String>(value:a['id'] as String,child:Text((_ar?a['name_ar']:(a['name_en']??a['name_ar'])).toString()))).toList(),
        onChanged:(v)=>setState(()=>_areaId=v)),
      const SizedBox(height:18),
      TextField(controller:_address,minLines:2,maxLines:3,decoration:InputDecoration(labelText:t('العنوان بالتفصيل','Full address'),hintText:t('الشارع، رقم العقار، الدور، الشقة','Street, building, floor, apartment'),border:const OutlineInputBorder())),
      const SizedBox(height:14),
      TextField(controller:_landmark,decoration:InputDecoration(labelText:t('علامة مميزة (اختياري)','Landmark (optional)'),border:const OutlineInputBorder())),
      const SizedBox(height:18),
      const SizedBox(height:18),
      Text(t('حدد نقطة التوصيل على الخريطة','Tap the map to set your delivery point'),style:Theme.of(context).textTheme.titleSmall),
      const SizedBox(height:8),
      SizedBox(
        height:260,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: FlutterMap(
            mapController:_mapController,
            options:MapOptions(
              initialCenter:_lat==null?_cairo:LatLng(_lat!,_lon!),
              initialZoom:_lat==null?11:15,
              onMapReady:(){_mapReady=true;if(_lat!=null&&_lon!=null)_mapController.move(LatLng(_lat!,_lon!),15);},
              onTap:(tapPosition,point){setState((){_lat=point.latitude;_lon=point.longitude;});},
            ),
            children:[
              TileLayer(urlTemplate:'https://tile.openstreetmap.org/{z}/{x}/{y}.png',userAgentPackageName:'com.kenza.hub'),
              if(_lat!=null&&_lon!=null)
                MarkerLayer(markers:[Marker(point:LatLng(_lat!,_lon!),width:44,height:44,child:const Icon(Icons.location_pin,size:42,color:Colors.red))]),
              RichAttributionWidget(
                attributions:[TextSourceAttribution('© OpenStreetMap contributors')],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height:8),
      OutlinedButton.icon(onPressed:_locating?null:_getLocation,icon:_locating?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.my_location),label:Text(_lat==null?t('تحديد موقعي الحالي','Use my current location'):t('تم تحديد الموقع ✓','Location captured ✓'))),
      if(_lat!=null&&_lon!=null) Text(_lat!.toStringAsFixed(6)+' , '+_lon!.toStringAsFixed(6),textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
      if(_error!=null)...[const SizedBox(height:12),Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error))],
      const SizedBox(height:24),
      FilledButton(onPressed:_continue,child:Text(t('متابعة وفحص التغطية','Continue to coverage check'))),
      const SizedBox(height:10),
      Text(t('سيتم قياس مسافة الطريق الفعلية من مركز منطقة التشغيل. لا يتم حفظ الطلب إذا كان العنوان خارج نطاق التوصيل.','Driving distance is checked from the operational area center. No order is created outside delivery coverage.'),style:Theme.of(context).textTheme.bodySmall),
    ]),
  );
}