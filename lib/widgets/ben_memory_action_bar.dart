import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'ben_social_icons.dart';

class BENMemoryActionBar extends StatelessWidget {
  const BENMemoryActionBar({super.key,required this.liked,required this.likeCount,required this.commentCount,required this.onLike,required this.onComment,required this.onShare,this.commentsOpen=false,this.onMap});
  final bool liked,commentsOpen;
  final int likeCount,commentCount;
  final VoidCallback onLike,onComment,onShare;
  final VoidCallback? onMap;
  String _countLabel(String label,int count){if(count<=0)return label;if(count>=1000000)return '$label '+(count/1000000).toStringAsFixed(1)+'m';if(count>=10000)return '$label '+(count/1000).toStringAsFixed(1)+'k';return '$label $count';}
  @override Widget build(BuildContext context)=>Row(children:[
    Expanded(child:_Action(icon:BENDartIcon(active:liked,size:19),tooltip:'Beğen',label:_countLabel('Beğen',likeCount),active:liked,activeColor:BenTokens.cyanBright,onTap:onLike)),
    const SizedBox(width:5),
    Expanded(child:_Action(icon:BENFeatherIcon(active:commentsOpen,size:19),tooltip:'Yorum',label:_countLabel('Yorum',commentCount),active:commentsOpen,activeColor:BenTokens.cyanBright,onTap:onComment)),
    const SizedBox(width:5),
    Expanded(child:_Action(icon:const Icon(Icons.ios_share_outlined,size:16),tooltip:'Paylaş',label:'Paylaş',onTap:onShare)),
    if(onMap!=null)...[const SizedBox(width:6),_MapAction(onTap:onMap!)],
  ]);
}
class _Action extends StatelessWidget {
  const _Action({required this.icon,required this.tooltip,required this.label,required this.onTap,this.active=false,this.activeColor=BenTokens.cyan});
  final Widget icon;final String tooltip,label;final VoidCallback onTap;final bool active;final Color activeColor;
  @override Widget build(BuildContext context){final color=active?activeColor:BenTokens.white.withValues(alpha:.78);return Tooltip(message:tooltip,child:Material(color:Colors.transparent,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(12),child:AnimatedContainer(duration:BenTokens.motionFast,curve:BenTokens.motionCurve,height:36,padding:const EdgeInsets.symmetric(horizontal:4),decoration:BoxDecoration(color:active?activeColor.withValues(alpha:.10):Colors.white.withValues(alpha:.025),borderRadius:BorderRadius.circular(12),border:Border.all(color:active?activeColor.withValues(alpha:.26):Colors.white.withValues(alpha:.06),width:.8)),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[SizedBox(width:19,height:19,child:Center(child:icon)),const SizedBox(width:4),Flexible(child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,style:TextStyle(color:color,fontSize:9,height:1,fontWeight:FontWeight.w800)))])))));}
}
class _MapAction extends StatelessWidget {
  const _MapAction({required this.onTap});final VoidCallback onTap;
  @override Widget build(BuildContext context)=>Tooltip(message:'Haritada göster',child:Material(color:BenTokens.gold.withValues(alpha:.08),shape:const CircleBorder(),child:InkWell(customBorder:const CircleBorder(),onTap:onTap,child:SizedBox(width:36,height:36,child:Stack(alignment:Alignment.center,children:[const Icon(Icons.map_outlined,size:19,color:BenTokens.goldBright),Positioned(right:7,top:7,child:Container(width:11,height:11,padding:const EdgeInsets.all(2),decoration:const BoxDecoration(color:BenTokens.goldBright,shape:BoxShape.circle),child:Image.asset('assets/branding/ben_master_logo.png',fit:BoxFit.contain)))])))));
}
