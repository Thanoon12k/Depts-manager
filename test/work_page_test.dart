import 'package:debts_book/accounts.dart';
import 'package:debts_book/store.dart';
import 'package:debts_book/theme.dart';
import 'package:debts_book/work.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  Widget app(Widget page)=>MaterialApp(theme:appTheme(),home:Directionality(
    textDirection:TextDirection.rtl,child:Scaffold(body:page)));

  testWidgets('Project details and reports on a narrow screen',(tester)async{
    await tester.binding.setSurfaceSize(const Size(360,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final entries=<Map<String,dynamic>>[
      {'id':'p','at':now(),'t':'project','project':'p','name':'إنجاز','price':400000,
        'description':'تطبيق موبايل','date':today(),'stage':stages[1],'avatar':'📱'},
    ];
    await tester.pumpWidget(app(StatefulBuilder(builder:(context,refresh)=>WorkPage(
      book:Book.replay(entries),record:(e)async{
        refresh(()=>entries.add({'id':newId(),'at':now(),...e}));
      }))));
    Future<void> tap(String label)async{
      final item=find.text(label).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }
    await tap('إنجاز');
    await tap('دفعة مستلمة');
    await tester.enterText(find.byType(TextField).first,'١٢٥٠٠٠');
    await tap('حفظ');
    expect(find.text('275,000 د.ع'),findsOneWidget);
    await tap('المشاريع');
    await tap('الأرباح والمصروفات');
    expect(find.text('125,000 د.ع'),findsWidgets);
    await tap('مصروف شخصي');
    await tester.enterText(find.byType(TextField).first,'25000');
    await tap('حفظ');
    expect(find.text('100,000 د.ع'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('Open a person, show transactions and return',(tester)async{
    await tester.binding.setSurfaceSize(const Size(360,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final book=Book.replay([
      {'id':'1','at':now(),'t':'person','person':'a','name':'علي'},
      {'id':'2','at':now(),'t':'give','person':'a','date':today(),'amount':15000},
    ]);
    String? selected;
    await tester.pumpWidget(app(StatefulBuilder(builder:(context,refresh)=>PersonalLists(
      book:book,record:(e)async{},selected:selected,select:(s)=>refresh(()=>selected=s)))));
    await tester.tap(find.text('علي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تغيّر الرصيد'),findsOneWidget);
    await tester.tap(find.byTooltip('الأشخاص'));
    await tester.pumpAndSettle();
    expect(selected,isNull);
    expect(tester.takeException(),isNull);
  });
}
