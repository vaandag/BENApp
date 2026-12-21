import 'dart:math' as math;
import '../../../models/memory.dart';
import '../../memories/domain/memory_map_density.dart';

final class WorldScaleDemoRegion {
  const WorldScaleDemoRegion({required this.city,required this.country,required this.latitude,required this.longitude,required this.userCount});
  final String city,country;
  final double latitude,longitude;
  final int userCount;
}

/// Bounded visual fixture: one million virtual users are city aggregates,
/// with representative sample memories. This is not a backend load test and
/// never writes to an API or database.
abstract final class WorldScaleDemoDataset {
  static const int simulatedUserCount=1000000;
  static const int samplesPerRegion=28;
  static const List<WorldScaleDemoRegion> regions=[
    WorldScaleDemoRegion(city:'İstanbul',country:'Türkiye',latitude:41.0082,longitude:28.9784,userCount:75813),
    WorldScaleDemoRegion(city:'Londra',country:'Birleşik Krallık',latitude:51.5072,longitude:-0.1276,userCount:68593),
    WorldScaleDemoRegion(city:'New York',country:'ABD',latitude:40.7128,longitude:-74.006,userCount:66788),
    WorldScaleDemoRegion(city:'Tokyo',country:'Japonya',latitude:35.6762,longitude:139.6503,userCount:64982),
    WorldScaleDemoRegion(city:'São Paulo',country:'Brezilya',latitude:-23.5505,longitude:-46.6333,userCount:61372),
    WorldScaleDemoRegion(city:'Delhi',country:'Hindistan',latitude:28.6139,longitude:77.209,userCount:58665),
    WorldScaleDemoRegion(city:'Paris',country:'Fransa',latitude:48.8566,longitude:2.3522,userCount:48737),
    WorldScaleDemoRegion(city:'Dubai',country:'BAE',latitude:25.2048,longitude:55.2708,userCount:44224),
    WorldScaleDemoRegion(city:'Seul',country:'Güney Kore',latitude:37.5665,longitude:126.978,userCount:40614),
    WorldScaleDemoRegion(city:'Berlin',country:'Almanya',latitude:52.52,longitude:13.405,userCount:37907),
    WorldScaleDemoRegion(city:'Kahire',country:'Mısır',latitude:30.0444,longitude:31.2357,userCount:32491),
    WorldScaleDemoRegion(city:'Mexico City',country:'Meksika',latitude:19.4326,longitude:-99.1332,userCount:31589),
    WorldScaleDemoRegion(city:'Singapur',country:'Singapur',latitude:1.3521,longitude:103.8198,userCount:28881),
    WorldScaleDemoRegion(city:'Lagos',country:'Nijerya',latitude:6.5244,longitude:3.3792,userCount:27076),
    WorldScaleDemoRegion(city:'Nairobi',country:'Kenya',latitude:-1.2921,longitude:36.8219,userCount:22564),
    WorldScaleDemoRegion(city:'Sydney',country:'Avustralya',latitude:-33.8688,longitude:151.2093,userCount:21661),
    WorldScaleDemoRegion(city:'Toronto',country:'Kanada',latitude:43.6532,longitude:-79.3832,userCount:19856),
    WorldScaleDemoRegion(city:'Bangkok',country:'Tayland',latitude:13.7563,longitude:100.5018,userCount:18954),
    WorldScaleDemoRegion(city:'Cakarta',country:'Endonezya',latitude:-6.2088,longitude:106.8456,userCount:18051),
    WorldScaleDemoRegion(city:'Buenos Aires',country:'Arjantin',latitude:-34.6037,longitude:-58.3816,userCount:17148),
    WorldScaleDemoRegion(city:'Madrid',country:'İspanya',latitude:40.4168,longitude:-3.7038,userCount:16245),
    WorldScaleDemoRegion(city:'Mumbai',country:'Hindistan',latitude:19.076,longitude:72.8777,userCount:15342),
    WorldScaleDemoRegion(city:'Cape Town',country:'Güney Afrika',latitude:-33.9249,longitude:18.4241,userCount:13537),
    WorldScaleDemoRegion(city:'Lizbon',country:'Portekiz',latitude:38.7223,longitude:-9.1393,userCount:11732),
    WorldScaleDemoRegion(city:'Roma',country:'İtalya',latitude:41.9028,longitude:12.4964,userCount:10830),
    WorldScaleDemoRegion(city:'Amsterdam',country:'Hollanda',latitude:52.3676,longitude:4.9041,userCount:9927),
    WorldScaleDemoRegion(city:'Kuala Lumpur',country:'Malezya',latitude:3.139,longitude:101.6869,userCount:9025),
    WorldScaleDemoRegion(city:'Vancouver',country:'Kanada',latitude:49.2827,longitude:-123.1207,userCount:8122),
    WorldScaleDemoRegion(city:'Atina',country:'Yunanistan',latitude:37.9838,longitude:23.7275,userCount:7220),
    WorldScaleDemoRegion(city:'Auckland',country:'Yeni Zelanda',latitude:-36.8509,longitude:174.7645,userCount:6317),
    WorldScaleDemoRegion(city:'Moskova',country:'Rusya',latitude:55.7558,longitude:37.6173,userCount:19855),
    WorldScaleDemoRegion(city:'Hong Kong',country:'Hong Kong',latitude:22.3193,longitude:114.1694,userCount:16245),
    WorldScaleDemoRegion(city:'Chicago',country:'ABD',latitude:41.8781,longitude:-87.6298,userCount:14440),
    WorldScaleDemoRegion(city:'Los Angeles',country:'ABD',latitude:34.0522,longitude:-118.2437,userCount:21660),
    WorldScaleDemoRegion(city:'Manila',country:'Filipinler',latitude:14.5995,longitude:120.9842,userCount:13537),
  ];

  /// Two Istanbul placements intentionally share a coordinate for pin testing.
  static const List<Map<String,dynamic>> sponsoredPlacements=[
    {'id':'demo-ad-istanbul-cafe','business_name':'DEMO · Galata Coffee','category':'Kafe','address':'Galata, İstanbul, Türkiye','description':'Sanal sponsorlu yerleşim; gerçek kampanya değildir.','lat':41.0082,'lng':28.9784,'image_url':'','website_url':''},
    {'id':'demo-ad-istanbul-bookshop','business_name':'DEMO · Galata Kitap','category':'Kitapçı','address':'Galata, İstanbul, Türkiye','description':'Aynı koordinattaki ikinci sanal reklam pini.','lat':41.0082,'lng':28.9784,'image_url':'','website_url':''},
    {'id':'demo-ad-london','business_name':'DEMO · London Studio','category':'Tasarım mağazası','address':'Soho, London, UK','description':'Sanal sponsorlu yerleşim; gerçek kampanya değildir.','lat':51.5072,'lng':-0.1276,'image_url':'','website_url':''},
    {'id':'demo-ad-new-york','business_name':'DEMO · Brooklyn Market','category':'Yerel market','address':'Brooklyn, New York, USA','description':'Sanal sponsorlu yerleşim; gerçek kampanya değildir.','lat':40.7128,'lng':-74.0060,'image_url':'','website_url':''},
    {'id':'demo-ad-tokyo','business_name':'DEMO · Tokyo Camera','category':'Fotoğraf mağazası','address':'Shibuya, Tokyo, Japan','description':'Sanal sponsorlu yerleşim; gerçek kampanya değildir.','lat':35.6762,'lng':139.6503,'image_url':'','website_url':''},
    {'id':'demo-ad-dubai','business_name':'DEMO · Dubai Market','category':'Keşif mağazası','address':'Downtown Dubai, UAE','description':'Sanal sponsorlu yerleşim; gerçek kampanya değildir.','lat':25.2048,'lng':55.2708,'image_url':'','website_url':''},
  ];

  static final List<MemoryMapDensityCell> densityCells=List.unmodifiable(regions.map((r)=>MemoryMapDensityCell(latitude:r.latitude,longitude:r.longitude,count:r.userCount)));
  static final List<Memory> mapMemories=List.unmodifiable(_buildMemories());
  static final List<Memory> feedMemories=List.unmodifiable([
    for(var i=0;i<regions.length;i++) ...[
      mapMemories[i*samplesPerRegion],mapMemories[i*samplesPerRegion+1],
    ],
  ]..sort((a,b)=>b.createdAt.compareTo(a.createdAt)));

  static List<Memory> _buildMemories(){
    const handles=['atlas.m','mira_y','denizblue','urban.nomad','luna.frames','kaan.roams','sora.days','elifnotes','northbound','mert.works','aya_world','leo.travels','nora.jpg','emirhere','city.echo','sena.story','kai.moves','arda.works','mila.days','onur.frames'];
    const captions=['Bugün bu sokakta küçük bir an biriktirdim.','Şehrin sesi bazen en güzel hikâye.','Aynı gökyüzünün altında, başka bir yerde.','Buraya tekrar gelmek için bir sebebim var.','A moment worth keeping.','Yeni bir rota, yeni bir hatıra.','Bu manzara günün bütün yorgunluğunu aldı.','Somewhere in the world, life is happening.','Bir kahve molası ve biraz şehir keşfi.','Küçük anlar, büyük bir dünya.','Bugünün ışığı tam da böyleydi.','Found a quiet corner in a busy city.'];
    final now=DateTime.now(); final result=<Memory>[]; var index=0;
    for(var regionIndex=0;regionIndex<regions.length;regionIndex++){
      final region=regions[regionIndex];
      final random=math.Random(0xB3A000+regionIndex*7919);
      final lonScale=1/math.max(.25,math.cos(region.latitude*math.pi/180));
      for(var local=0;local<samplesPerRegion;local++){
        final lat=(region.latitude+(random.nextDouble()-.5)*.20).clamp(-89.8,89.8).toDouble();
        final lonOffset=(random.nextDouble()-.5)*.24*lonScale;
        final lon=((region.longitude+lonOffset+540)%360)-180;
        final story=local%6==0;
        final created=now.subtract(Duration(minutes:(index*23+regionIndex*41)%4320));
        result.add(Memory(
          id:'demo-world-$index',ownerId:2000000+index,
          ownerUsername:handles[(index*7+regionIndex)%handles.length],
          type:MemoryType.text,text:captions[(index+regionIndex)%captions.length],
          latitude:lat,longitude:lon,locationAccuracy:12,
          locationCapturedAt:created,title:'${region.city} · dünya demosu',
          description:'${region.city}, ${region.country} konumundan örnek BEN paylaşımı.',
          tags:['BENWorld','Demo',region.country],privacy:'public',
          postType:story?'story':'memory',
          expiresAt:story?now.add(const Duration(hours:24)):null,createdAt:created,
        ));
        index++;
      }
    }
    return result;
  }
}
