import 'package:flutter/material.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/world/domain/world_place.dart';
import '../features/world/domain/world_place_search_repository_contract.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class AdminMapAdsScreen extends StatefulWidget {
  const AdminMapAdsScreen({super.key,required this.repository,this.placeSearchRepository,this.showBenBottomNav=true});
  final ConnectRepositoryContract repository;
  final WorldPlaceSearchRepositoryContract? placeSearchRepository;
  final bool showBenBottomNav;
  @override State<AdminMapAdsScreen> createState()=>_AdminMapAdsScreenState();
}
class _AdminMapAdsScreenState extends State<AdminMapAdsScreen>{
  final _name=TextEditingController(),_address=TextEditingController(),_description=TextEditingController();
  final _lat=TextEditingController(),_lng=TextEditingController(),_image=TextEditingController(),_website=TextEditingController();
  static const _categories=['Restoran','Kafe','Otel','Mağaza','Etkinlik','Turizm','Eğlence','Hizmet','Diğer'];
  String _category='Restoran';
  DateTime _ends=DateTime.now().add(const Duration(days:30));
  bool _loading=true,_saving=false;
  String? _error;
  List<Map<String,dynamic>> _items=[];
  @override void initState(){super.initState();_load();}
  @override void dispose(){_name.dispose();_address.dispose();_description.dispose();_lat.dispose();_lng.dispose();_image.dispose();_website.dispose();super.dispose();}
  Future<void> _load() async {
    setState(()=>_loading=true);
    _error=null;
    try{final rows=await widget.repository.listAdminMapAds();if(!mounted)return;setState(()=>_items=rows);}
    catch(e){if(!mounted)return;setState(()=>_error=e.toString());}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _searchAddress() async {
    final search = widget.placeSearchRepository;
    final query = _address.text.trim();
    if (search == null || query.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Adres araması için en az 3 karakter gir.')));
      return;
    }
    try {
      final places = await search.searchPlaces(query,limit:8);
      if (!mounted) return;
      if (places.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Bu adres için konum bulunamadı.')));
        return;
      }
      final selected = await showModalBottomSheet<WorldPlace>(
        context:context,
        builder:(context)=>SafeArea(child:ListView(
          shrinkWrap:true,
          children:[
            const ListTile(title:Text('İşletme konumunu seç',style:TextStyle(fontWeight:FontWeight.w900))),
            for(final place in places)
              ListTile(
                leading:const Icon(Icons.place_outlined),
                title:Text(place.name),
                subtitle:Text(place.displayName,maxLines:2,overflow:TextOverflow.ellipsis),
                onTap:()=>Navigator.pop(context,place),
              ),
          ],
        )),
      );
      if(selected==null||!mounted)return;
      setState((){
        _address.text=selected.displayName;
        _lat.text=selected.latitude.toStringAsFixed(6);
        _lng.text=selected.longitude.toStringAsFixed(6);
      });
    } catch(error) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Adres aranamadı: '+error.toString())));
    }
  }

  Future<void> _pickDate() async {
    final d=await showDatePicker(context:context,initialDate:_ends,firstDate:DateTime.now().add(const Duration(days:1)),lastDate:DateTime.now().add(const Duration(days:730)));
    if(d!=null)setState(()=>_ends=DateTime(d.year,d.month,d.day,23,59,59));
  }
  Future<void> _create() async {
    final lat=double.tryParse(_lat.text.trim().replaceAll(',','.')),lng=double.tryParse(_lng.text.trim().replaceAll(',','.'));
    if(_name.text.trim().isEmpty||_address.text.trim().isEmpty||_description.text.trim().isEmpty||lat==null||lng==null||lat < -90||lat>90||lng < -180||lng>180){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('İşletme, adres, açıklama ve geçerli koordinatlar gerekli.')));return;
    }
    setState(()=>_saving=true);
    try{
      final id=await widget.repository.createAdminMapAd(businessName:_name.text,category:_category,address:_address.text,description:_description.text,latitude:lat,longitude:lng,imageUrl:_image.text,websiteUrl:_website.text,endsAt:_ends);
      if(!mounted)return;
      _name.clear();_address.clear();_description.clear();_lat.clear();_lng.clear();_image.clear();_website.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Reklam #'+id.toString()+' taslak olarak kaydedildi.')));
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Kaydedilemedi: '+e.toString())));}
    finally{if(mounted)setState(()=>_saving=false);}
  }
  Future<void> _status(int id,String value) async {
    try{await widget.repository.setAdminMapAdStatus(id,value);await _load();}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  String _formatCampaignDate(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return 'Belirtilmedi';
    final normalized = raw.replaceFirst(' ', 'T');
    final hasOffset = normalized.endsWith('Z') ||
        normalized.endsWith('+00:00') ||
        RegExp(r'[+-][0-9]{2}:[0-9]{2}$').hasMatch(normalized) ||
        RegExp(r'[+-][0-9]{4}$').hasMatch(normalized);
    final timestamp = DateTime.tryParse(
      hasOffset ? normalized : '${normalized}Z',
    );
    if (timestamp == null) return raw;
    final local = timestamp.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day.$month.${local.year} · $hour:$minute';
  }

  @override Widget build(BuildContext context)=>Scaffold(
    bottomNavigationBar:widget.showBenBottomNav?const BENSecondaryBottomNav():null,
    appBar:AppBar(title:const Text('Harita reklamları',style:TextStyle(fontWeight:FontWeight.w900)),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),
    body:RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(14),children:[
      Card(child:ExpansionTile(
        leading:const Icon(Icons.add_business_rounded,color:Color(0xFF24CBBB)),
        title:const Text('Yeni kampanya oluştur',style:TextStyle(fontWeight:FontWeight.w900)),
        subtitle:const Text('İşletme, harita konumu ve yayın süresini tanımla.'),
        childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
        children:[
        TextField(controller:_name,decoration:const InputDecoration(labelText:'İşletme adı')),
        const SizedBox(height:9),
        DropdownButtonFormField<String>(value:_category,decoration:const InputDecoration(labelText:'Kategori'),items:_categories.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),onChanged:(s)=>setState(()=>_category=s??_category)),
        const SizedBox(height:9),
        TextField(controller:_address,decoration:const InputDecoration(labelText:'İşletme adresi veya adı')),
        const SizedBox(height:6),
        SizedBox(width:double.infinity,child:OutlinedButton.icon(
          onPressed:widget.placeSearchRepository==null?null:_searchAddress,
          icon:const Icon(Icons.travel_explore_rounded),
          label:const Text('Adresi haritada bul ve konumu doldur'),
        )),
        const SizedBox(height:9),Row(children:[
          Expanded(child:TextField(controller:_lat,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:const InputDecoration(labelText:'Enlem (lat)'))),
          const SizedBox(width:9),Expanded(child:TextField(controller:_lng,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:const InputDecoration(labelText:'Boylam (lng)')))]),
        const SizedBox(height:5),Text('Örnek İstanbul: 41.0082 / 28.9784',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:9),TextField(controller:_description,maxLength:500,maxLines:3,decoration:const InputDecoration(labelText:'Tanıtım metni')),
        const SizedBox(height:8),TextField(controller:_image,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Görsel URL (HTTPS, isteğe bağlı)')),
        const SizedBox(height:8),TextField(controller:_website,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Web sitesi (HTTPS, isteğe bağlı)')),
        const SizedBox(height:9),OutlinedButton.icon(onPressed:_pickDate,icon:const Icon(Icons.calendar_month),label:Text('Bitiş: '+_ends.day.toString()+'.'+_ends.month.toString()+'.'+_ends.year.toString())),
        const SizedBox(height:10),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_saving?null:_create,icon:_saving?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.save),label:const Text('Taslak kaydet'))),
      ],
      )),
      const SizedBox(height:16),
      Wrap(spacing:7,runSpacing:6,children:[
        Chip(avatar:const Icon(Icons.check_circle,color:Color(0xFF24CBBB),size:16),label:Text('Yayında '+_items.where((item)=>item['status']=='active').length.toString())),
        Chip(avatar:const Icon(Icons.edit_note,color:Color(0xFFFFC857),size:16),label:Text('Taslak '+_items.where((item)=>item['status']=='draft').length.toString())),
        Chip(avatar:const Icon(Icons.pause_circle_outline,size:16),label:Text('Duraklatıldı '+_items.where((item)=>item['status']=='paused').length.toString())),
      ]),
      const SizedBox(height:8),Text('Kampanyalar ('+_items.length.toString()+')',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
      if(_loading)const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()))
      else if(_error!=null)Text(_error!)
      else if(_items.isEmpty)const Text('Henüz kampanya yok.')
      else for(final item in _items)_card(item),
    ])),
  );
  Widget _card(Map<String,dynamic> item){
    final id=int.tryParse(item['id'].toString())??0,status=(item['status']??'draft').toString();
    return Card(child:Padding(padding:const EdgeInsets.all(13),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Icons.campaign,color:Color(0xFF24CBBB)),const SizedBox(width:8),Expanded(child:Text((item['business_name']??'İşletme').toString(),style:const TextStyle(fontWeight:FontWeight.w900))),Chip(label:Text(_label(status)))]),
      Text((item['category']??'').toString()+' · '+(item['address']??'').toString()),
      Text(item['lat'].toString()+', '+item['lng'].toString(),style:Theme.of(context).textTheme.bodySmall),
      Text('Bitiş: '+_formatCampaignDate(item['ends_at']),style:Theme.of(context).textTheme.bodySmall),
      Wrap(spacing:7,children:[
        if(status!='active')FilledButton.tonal(onPressed:()=>_status(id,'active'),child:const Text('Yayına al')),
        if(status=='active')OutlinedButton(onPressed:()=>_status(id,'paused'),child:const Text('Duraklat')),
        if(status!='ended')TextButton(onPressed:()=>_status(id,'ended'),child:const Text('Sonlandır')),
        if(status=='paused'||status=='draft')TextButton(onPressed:()=>_status(id,'draft'),child:const Text('Taslak yap')),
      ]),
    ])));
  }
}
).hasMatch(normalized)
          ? normalized
          : '${normalized}Z',
    );
    if (timestamp == null) return raw;
    final local = timestamp.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day.$month.${local.year} · $hour:$minute';
  }

  String _label(String s)=>switch(s){'active'=>'Yayında','paused'=>'Duraklatıldı','ended'=>'Sonlandırıldı',_=>'Taslak'};
  @override Widget build(BuildContext context)=>Scaffold(
    bottomNavigationBar:widget.showBenBottomNav?const BENSecondaryBottomNav():null,
    appBar:AppBar(title:const Text('Harita reklamları',style:TextStyle(fontWeight:FontWeight.w900)),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh_rounded))]),
    body:RefreshIndicator(onRefresh:_load,child:ListView(padding:const EdgeInsets.all(14),children:[
      Card(child:ExpansionTile(
        leading:const Icon(Icons.add_business_rounded,color:Color(0xFF24CBBB)),
        title:const Text('Yeni kampanya oluştur',style:TextStyle(fontWeight:FontWeight.w900)),
        subtitle:const Text('İşletme, harita konumu ve yayın süresini tanımla.'),
        childrenPadding:const EdgeInsets.fromLTRB(16,0,16,16),
        children:[
        TextField(controller:_name,decoration:const InputDecoration(labelText:'İşletme adı')),
        const SizedBox(height:9),
        DropdownButtonFormField<String>(value:_category,decoration:const InputDecoration(labelText:'Kategori'),items:_categories.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),onChanged:(s)=>setState(()=>_category=s??_category)),
        const SizedBox(height:9),
        TextField(controller:_address,decoration:const InputDecoration(labelText:'İşletme adresi veya adı')),
        const SizedBox(height:6),
        SizedBox(width:double.infinity,child:OutlinedButton.icon(
          onPressed:widget.placeSearchRepository==null?null:_searchAddress,
          icon:const Icon(Icons.travel_explore_rounded),
          label:const Text('Adresi haritada bul ve konumu doldur'),
        )),
        const SizedBox(height:9),Row(children:[
          Expanded(child:TextField(controller:_lat,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:const InputDecoration(labelText:'Enlem (lat)'))),
          const SizedBox(width:9),Expanded(child:TextField(controller:_lng,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:const InputDecoration(labelText:'Boylam (lng)')))]),
        const SizedBox(height:5),Text('Örnek İstanbul: 41.0082 / 28.9784',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:9),TextField(controller:_description,maxLength:500,maxLines:3,decoration:const InputDecoration(labelText:'Tanıtım metni')),
        const SizedBox(height:8),TextField(controller:_image,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Görsel URL (HTTPS, isteğe bağlı)')),
        const SizedBox(height:8),TextField(controller:_website,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Web sitesi (HTTPS, isteğe bağlı)')),
        const SizedBox(height:9),OutlinedButton.icon(onPressed:_pickDate,icon:const Icon(Icons.calendar_month),label:Text('Bitiş: '+_ends.day.toString()+'.'+_ends.month.toString()+'.'+_ends.year.toString())),
        const SizedBox(height:10),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:_saving?null:_create,icon:_saving?const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.save),label:const Text('Taslak kaydet'))),
      ],
      )),
      const SizedBox(height:16),
      Wrap(spacing:7,runSpacing:6,children:[
        Chip(avatar:const Icon(Icons.check_circle,color:Color(0xFF24CBBB),size:16),label:Text('Yayında '+_items.where((item)=>item['status']=='active').length.toString())),
        Chip(avatar:const Icon(Icons.edit_note,color:Color(0xFFFFC857),size:16),label:Text('Taslak '+_items.where((item)=>item['status']=='draft').length.toString())),
        Chip(avatar:const Icon(Icons.pause_circle_outline,size:16),label:Text('Duraklatıldı '+_items.where((item)=>item['status']=='paused').length.toString())),
      ]),
      const SizedBox(height:8),Text('Kampanyalar ('+_items.length.toString()+')',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)),
      if(_loading)const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()))
      else if(_error!=null)Text(_error!)
      else if(_items.isEmpty)const Text('Henüz kampanya yok.')
      else for(final item in _items)_card(item),
    ])),
  );
  Widget _card(Map<String,dynamic> item){
    final id=int.tryParse(item['id'].toString())??0,status=(item['status']??'draft').toString();
    return Card(child:Padding(padding:const EdgeInsets.all(13),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Icon(Icons.campaign,color:Color(0xFF24CBBB)),const SizedBox(width:8),Expanded(child:Text((item['business_name']??'İşletme').toString(),style:const TextStyle(fontWeight:FontWeight.w900))),Chip(label:Text(_label(status)))]),
      Text((item['category']??'').toString()+' · '+(item['address']??'').toString()),
      Text(item['lat'].toString()+', '+item['lng'].toString(),style:Theme.of(context).textTheme.bodySmall),
      Text('Bitiş: '+(item['ends_at']??'').toString(),style:Theme.of(context).textTheme.bodySmall),
      Wrap(spacing:7,children:[
        if(status!='active')FilledButton.tonal(onPressed:()=>_status(id,'active'),child:const Text('Yayına al')),
        if(status=='active')OutlinedButton(onPressed:()=>_status(id,'paused'),child:const Text('Duraklat')),
        if(status!='ended')TextButton(onPressed:()=>_status(id,'ended'),child:const Text('Sonlandır')),
        if(status=='paused'||status=='draft')TextButton(onPressed:()=>_status(id,'draft'),child:const Text('Taslak yap')),
      ]),
    ])));
  }
}
