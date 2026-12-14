import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'ben_social_icons.dart';

enum BenHeaderActionType { notifications, search, more }

class BenHeaderAction extends StatelessWidget {
  final BenHeaderActionType type;
  final VoidCallback onTap;
  const BenHeaderAction({super.key,required this.type,required this.onTap});
  String get _tooltip=>switch(type){BenHeaderActionType.notifications=>'Bildirimler',BenHeaderActionType.search=>'Ara',BenHeaderActionType.more=>'Daha fazla'};
  Widget _icon()=>switch(type){BenHeaderActionType.search=>const BENSearchIcon(size:22,color:BenTokens.cyanBright,accentColor:BenTokens.cyan),BenHeaderActionType.notifications=>const BENNotificationIcon(size:22,color:BenTokens.cyanBright,accentColor:BenTokens.cyan),BenHeaderActionType.more=>const Icon(Icons.more_horiz_rounded,size:23,color:BenTokens.cyanBright)};
  @override Widget build(BuildContext context){final foreground=BenTokens.cyanBright;return Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Tooltip(message:_tooltip,child:Container(decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[BenTokens.panel2,BenTokens.navy,BenTokens.night2]),border:Border.all(color:BenTokens.cyan.withValues(alpha:.17)),boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.22),blurRadius:12,offset:const Offset(0,4)),BoxShadow(color:BenTokens.cyan.withValues(alpha:.035),blurRadius:9,offset:const Offset(0,-1))]),child:Material(color:Colors.transparent,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),child:InkWell(customBorder:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)),onTap:onTap,splashColor:BenTokens.cyan.withValues(alpha:.10),highlightColor:BenTokens.cyan.withValues(alpha:.035),child:SizedBox(width:42,height:42,child:Center(child:_icon())))))));}
}
