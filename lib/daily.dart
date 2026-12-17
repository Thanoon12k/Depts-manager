import 'dart:async';
import 'package:flutter/material.dart';
import 'store.dart';
import 'theme.dart';

const _ink = Color(0xff243350);
const _blue = Color(0xff116bb3);
const _green = Color(0xff08765c);
const _colors = [AppColors.muted,_blue,_green,AppColors.bad];

class DailyPage extends StatefulWidget {
  final Book book;
  final Future<void> Function(Map<String,dynamic>) record;
  const DailyPage({super.key,required this.book,required this.record});

  @override
  State<DailyPage> createState()=>DailyPageState();
}

class DailyPageState extends State<DailyPage> with WidgetsBindingObserver {
  Timer? midnight;
  String day=today();
  int tab=0;
  bool busy=false;
  final scroll=ScrollController();

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshDate();
  }

  void refreshDate(){
    midnight?.cancel();
    final now=DateTime.now();
    if(day!=ymd(now))setState(()=>day=ymd(now));
    midnight=Timer(DateTime(now.year,now.month,now.day+1).difference(now),refreshDate);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed)refreshDate();
  }

  @override
  void dispose(){
    WidgetsBinding.instance.removeObserver(this);
    midnight?.cancel();
    scroll.dispose();
    super.dispose();
  }

  Future<bool> save(Map<String,dynamic> e)async{
    if(busy)return false;
    setState(()=>busy=true);
    try{
      await widget.record(e);
      return true;
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('تعذّر حفظ المهمة، حاول مرة ثانية')));
      return false;
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> add()=>edit(null);

  Future<void> edit(DayTask? task)async{
    if(busy)return;
    final form=GlobalKey<FormState>();
    var title=task?.title??'', description=task?.description??'';
    final ok=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,
      useSafeArea:true,showDragHandle:true,builder:(ctx)=>Directionality(
        textDirection:TextDirection.rtl,child:SingleChildScrollView(
        padding:EdgeInsets.fromLTRB(20,0,20,MediaQuery.viewInsetsOf(ctx).bottom+28),
        child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(task==null?'مهمة جديدة':'تعديل المهمة',
            style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),
          const SizedBox(height:16),
          TextFormField(autofocus:true,initialValue:title,maxLength:120,
            textInputAction:TextInputAction.next,decoration:const InputDecoration(labelText:'عنوان المهمة'),
            onChanged:(v)=>title=v,validator:(v)=>v!.trim().isEmpty?'اكتب عنوان المهمة':null),
          TextFormField(initialValue:description,maxLines:3,maxLength:1000,
            decoration:const InputDecoration(labelText:'الوصف (اختياري)'),onChanged:(v)=>description=v),
          FilledButton(onPressed:(){
            if(form.currentState!.validate())Navigator.pop(ctx,true);
          },child:Text(task==null?'إضافة لليوم':'حفظ التعديل')),
        ]))))));
    if(!mounted||ok!=true)return;
    final saved=await save({'t':task==null?'day_add':'day_edit','task':task?.id??newId(),
      'title':title.trim(),'description':description.trim(),'day':today()});
    if(saved&&mounted&&task==null){
      setState(()=>tab=0);
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted&&scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);
      });
    }
  }

  Future<void> change(DayTask task,DayStatus state)async{
    final before=task.statusOn(day);
    final saved=await save({'t':'day_state','task':task.id,'state':state.name,
      'day':state==DayStatus.missed?task.day:today()});
    if(!mounted||!saved)return;
    if(before==DayStatus.missed || state==DayStatus.missed || tab==1){
      final message=state==DayStatus.missed?'انتقلت للفائتة':
        state==DayStatus.done?'اكتملت المهمة':'رجعت لمهام اليوم';
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content:Text(message),duration:const Duration(seconds:2)));
    }
  }

  @override
  Widget build(BuildContext context){
    final tasks=widget.book.tasks.values;
    final current=tasks.where((t)=>t.day==day&&t.status!=DayStatus.missed).toList();
    final done=tasks.where((t)=>t.status==DayStatus.done).toList();
    final missed=tasks.where((t)=>t.statusOn(day)==DayStatus.missed).toList();
    final count=current.where((t)=>t.status==DayStatus.done).length;
    final list=[current,done,missed][tab]..sort((a,b){
      final byDay=b.day.compareTo(a.day);
      return byDay==0?a.rank.compareTo(b.rank):byDay;
    });
    final progress=current.isEmpty?0.0:count/current.length;
    return ReorderableListView.builder(
      scrollController:scroll,buildDefaultDragHandles:false,
      padding:const EdgeInsets.fromLTRB(16,8,16,32),
      header:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Container(padding:const EdgeInsets.all(18),
          decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),
            gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,
              colors:[_ink,Color(0xff384f70)])),
          child:Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(day,style:const TextStyle(color:Colors.white70)),
              const SizedBox(height:6),
              Text(current.isEmpty?'ابدأ يومك بمهمة':count==current.length?'أكملت مهام اليوم':'أنجزت $count من ${current.length}',
                style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800,color:Colors.white)),
              const SizedBox(height:8),
              FilledButton.icon(onPressed:busy?null:add,icon:const Icon(Icons.add),
                label:const Text('مهمة جديدة')),
            ])),
            SizedBox.square(dimension:72,child:Stack(fit:StackFit.expand,children:[
              CircularProgressIndicator(value:progress,strokeWidth:6,strokeCap:StrokeCap.round,
                color:const Color(0xffffb573),backgroundColor:Colors.white24),
              Center(child:Text('${(progress*100).round()}٪',
                style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.bold))),
            ])),
          ])),
        const SizedBox(height:16),
        Wrap(spacing:6,children:[
          for(final (i,label) in ['اليوم','المكتملة','الفائتة'].indexed)
            ChoiceChip(selected:tab==i,showCheckmark:false,label:Text(label),
              onSelected:(_)=>setState(()=>tab=i)),
        ]),
        const SizedBox(height:12),
        if(list.isEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:30),
          child:Text(['اضغط الزائد لإضافة أول مهمة اليوم','تظهر هنا المهام اللي أكملتها','ما عندك مهام فائتة'][tab],
            textAlign:TextAlign.center,style:const TextStyle(color:AppColors.muted))),
      ]),
      itemCount:list.length,
      onReorder:(from,to){
        if(tab!=0||busy)return;
        final ids=list.map((t)=>t.id).toList();
        if(to>from)to--;
        if(from==to)return;
        ids.insert(to,ids.removeAt(from));
        save({'t':'day_order','ids':ids});
      },
      itemBuilder:(_,i)=>card(list[i],i),
    );
  }

  Widget card(DayTask task,int index){
    final state=task.statusOn(day);
    final color=_colors[state.index];
    final done=state==DayStatus.done;
    final missed=state==DayStatus.missed;
    return Panel(key:ValueKey(task.id),edge:color,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          IconButton(tooltip:done?'إلغاء الإكمال':'إكمال المهمة',
            icon:Icon(done?Icons.check_circle_rounded:Icons.radio_button_unchecked,color:color,size:27),
            onPressed:busy?null:()=>change(task,done?DayStatus.todo:DayStatus.done)),
          Expanded(child:InkWell(onTap:()=>edit(task),child:Text(task.title,
            style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:done?_green:_ink,
              decoration:done?TextDecoration.lineThrough:null)))),
          if(tab==0)ReorderableDragStartListener(index:index,enabled:!busy,
            child:const Padding(padding:EdgeInsets.all(8),child:Icon(Icons.drag_handle,color:AppColors.muted))),
          PopupMenuButton<String>(tooltip:'خيارات المهمة',enabled:!busy,onSelected:(v)async{
            if(v=='edit'){await edit(task);return;}
            if(await confirm(context,'تحذف مهمة «${task.title}»؟')&&mounted){
              await save({'t':'day_delete','task':task.id});
            }
          },itemBuilder:(_)=>const [
            PopupMenuItem(value:'edit',child:Text('تعديل')),
            PopupMenuItem(value:'delete',child:Text('حذف')),
          ]),
        ]),
        if(task.description.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:8),
          child:Text(task.description,style:const TextStyle(color:AppColors.muted))),
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
          PopupMenuButton<DayStatus>(tooltip:'تغيير الحالة',enabled:!busy,
            onSelected:(v)=>change(task,v),itemBuilder:(_)=>[
              for(final s in DayStatus.values)if(s!=state)PopupMenuItem(value:s,child:Text(s.label))],
            child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
              decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(20)),
              child:Row(mainAxisSize:MainAxisSize.min,children:[
                Text(state.label,style:TextStyle(color:color,fontWeight:FontWeight.bold)),
                Icon(Icons.expand_more,size:18,color:color)]))),
          if(tab!=0)Text(task.day,style:const TextStyle(color:AppColors.muted,fontSize:12)),
          if(missed)TextButton(onPressed:busy?null:()=>change(task,DayStatus.todo),child:const Text('إرجاع لليوم')),
          if(!done&&!missed)TextButton(onPressed:busy?null:()=>change(task,DayStatus.missed),child:const Text('نقل للفائتة')),
        ]),
      ]));
  }
}
