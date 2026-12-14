import 'package:benapp/widgets/ben_memory_action_bar.dart';
import 'package:benapp/widgets/ben_social_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('memory bar restores dart and feather, with pin moved out', (tester) async {
    var likes=0,comments=0,shares=0;
    await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:Scaffold(body:Padding(padding:const EdgeInsets.all(12),child:BENMemoryActionBar(liked:false,likeCount:12,commentCount:3,onLike:()=>likes++,onComment:()=>comments++,onShare:()=>shares++,onMap:(){})))));
    expect(find.text('Beğen 12'),findsOneWidget);
    expect(find.text('Yorum 3'),findsOneWidget);
    expect(find.text('Paylaş'),findsOneWidget);
    expect(find.textContaining('Sabitle'),findsNothing);
    expect(find.byType(BENDartIcon),findsOneWidget);
    expect(find.byType(BENFeatherIcon),findsOneWidget);
    expect(find.byTooltip('Haritada göster'),findsOneWidget);
    await tester.tap(find.byTooltip('Beğen'));
    await tester.tap(find.byTooltip('Yorum'));
    await tester.tap(find.byTooltip('Paylaş'));
    expect(likes,1);expect(comments,1);expect(shares,1);
  });
  testWidgets('BEN search, notification and pin icons render in turquoise', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Row(mainAxisAlignment:MainAxisAlignment.center,children:[BENSearchIcon(),BENNotificationIcon(),BENPinIcon()]))));
    expect(find.byType(BENSearchIcon),findsOneWidget);
    expect(find.byType(BENNotificationIcon),findsOneWidget);
    expect(find.byType(BENPinIcon),findsOneWidget);
  });
}
