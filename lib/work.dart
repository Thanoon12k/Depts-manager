import 'package:flutter/material.dart';
import 'store.dart';
import 'theme.dart';

const _heading = TextStyle(fontSize:18,fontWeight:FontWeight.w800);
const _teal = Color(0xff08766d);
const _avatars = ['📱','💻','🌐','🎯','🛒','🎨','⚙️','🎮','🔐','📊','🩺','🏪'];
const _sorts = ['الأحدث','الأقدم','الأعلى مبلغاً','الأقل مبلغاً'];
const _scopes = ['الكل','المشاريع','الشخصية'];
const _periods = ['يومي','شهري','سنوي','كل الوقت'];
String _money(int n)=>'${iqd(n)} د.ع';
Widget _line(String label,int value,[Color? color]) => Padding(
  padding:const EdgeInsets.symmetric(vertical:4),
  child:Wrap(alignment:WrapAlignment.spaceBetween,spacing:10,children:[
    Text(label),Text(_money(value),style:TextStyle(color:color??(value<0?AppColors.bad:AppColors.text),fontWeight:FontWeight.w800))]));

Widget _menu(String label,String value,List<String> values,ValueChanged<String> change) =>
  DropdownButtonFormField<String>(key:ValueKey('$label$value'),initialValue:value,isExpanded:true,
    decoration:InputDecoration(labelText:label),
    items:[for(final v in values)DropdownMenuItem(value:v,child:Text(v,overflow:TextOverflow.ellipsis))],
    onChanged:(v){if(v!=null)change(v);});

Future<DateTime?> _pick(BuildContext context,DateTime day)=>showDatePicker(
  context:context,initialDate:day,firstDate:DateTime(1900),lastDate:DateTime(2200,12,31));

class WorkPage extends StatefulWidget {
  final Book book;
  final Future<void> Function(Map<String,dynamic>) record;
  const WorkPage({super.key,required this.book,required this.record});
  @override State<WorkPage> createState()=>_WorkPageState();
}

class _WorkPageState extends State<WorkPage>{
  String? selected;
  String search='',stage='كل الحالات',sort=_sorts.first;
  int scope=0,period=1;
  DateTime day=DateTime.now();
  bool finance=false;
  WorkLedger get work=>widget.book.work;

  Future<void> edit({WorkProject? project,String? kind})async{
    final data=await showModalBottomSheet<Map<String,dynamic>>(context:context,
      isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      builder:(_)=>Directionality(textDirection:TextDirection.rtl,child:_Editor(project:project,kind:kind,received:project==null?0:work.report(project:project.id).received)));
    if(data==null||!mounted)return;
    if(kind=='receipt' && project!=null){
      final current=work.projects[project.id];
      if(current==null||work.report(project:project.id).received+(data['amount'] as int)>current.price){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تغيّر رصيد المشروع، راجع المتبقي')));
        return;
      }
    }
    try{
      await widget.record(data);
      if(mounted && kind==null)setState(()=>selected=data['project'] as String);
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذّر حفظ العملية')));
    }
  }

  @override Widget build(BuildContext context){
    final p=work.projects[selected];
    return PopScope(canPop:p==null,onPopInvokedWithResult:(popped,result){
      if(!popped)setState(()=>selected=null);
    },child:ListView(key:ValueKey(p?.id??(finance?'finance':'projects')),
      padding:const EdgeInsets.fromLTRB(16,10,16,48),children:[
      if(p!=null)...detail(p) else ...[
        Row(children:[
          Expanded(child:TextButton(onPressed:()=>setState(()=>finance=false),
            child:Text('المشاريع',style:TextStyle(color:finance?AppColors.muted:_teal,fontWeight:FontWeight.w800)))),
          Expanded(flex:2,child:TextButton(onPressed:()=>setState(()=>finance=true),
            child:Text('الأرباح والمصروفات',style:TextStyle(color:finance?_teal:AppColors.muted,fontWeight:FontWeight.w800)))),
        ]),
        Row(children:[
          Expanded(child:Container(height:3,color:finance?AppColors.line:_teal)),
          Expanded(flex:2,child:Container(height:3,color:finance?_teal:AppColors.line)),
        ]),
        const SizedBox(height:14),
        if(finance)...report() else ...projects(),
      ],
    ]));
  }

  List<Widget> projects(){
    final items=work.projects.values.where((p)=>(stage=='كل الحالات'||p.stage==stage)&&
      '${p.name} ${p.description}'.toLowerCase().contains(search)).toList()
      ..sort((a,b)=>switch(_sorts.indexOf(sort)){
        0=>(b.date+b.time).compareTo(a.date+a.time),1=>(a.date+a.time).compareTo(b.date+b.time),
        2=>b.price.compareTo(a.price),_=>a.price.compareTo(b.price)});
    return [
      Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text('مشاريعي  ·  ${items.length}',style:_heading),
          FilledButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('مشروع جديد'))]),
        const SizedBox(height:12),
        TextFormField(initialValue:search,onChanged:(s)=>setState(()=>search=s.trim().toLowerCase()),
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'بحث بالاسم أو التفاصيل')),
        const SizedBox(height:14),
        Row(children:[
          Expanded(child:_menu('الحالة',stage,['كل الحالات',...stages],(s)=>setState(()=>stage=s))),
          const SizedBox(width:8),
          Expanded(child:_menu('الترتيب',sort,_sorts,(s)=>setState(()=>sort=s))),
        ]),
      ])),
      if(items.isEmpty)Center(child:Text(work.projects.isEmpty?'أضف أول مشروع حتى تسجّل دفعاته وتكاليفه':'ماكو مشروع مطابق')),
      for(final p in items) card(p,work.report(project:p.id)),
    ];
  }

  Widget card(WorkProject p,Statement totals,{bool open=false}){
    final remaining=p.price-totals.received;
    final color=[AppColors.credit,_teal,AppColors.accent,AppColors.good,AppColors.bad][stages.indexOf(p.stage)];
    return Panel(edge:color,child:InkWell(onTap:open?null:()=>setState(()=>selected=p.id),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          CircleAvatar(radius:24,backgroundColor:color.withValues(alpha:.10),child:Text(p.avatar,style:const TextStyle(fontSize:24))),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(p.name,style:_heading),
            Text('${p.stage}  •  ${p.date} ${p.time}',style:TextStyle(color:color,fontSize:13))])),
          if(!open)const Icon(Icons.chevron_right),
        ]),
        if(p.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:10),
          child:Text(p.description,maxLines:open?null:2,overflow:open?TextOverflow.visible:TextOverflow.ellipsis)),
        const Divider(height:24),
        _line('قيمة المشروع',p.price),
        _line('المستلم',totals.received,_teal),
        LinearProgressIndicator(value:p.price==0?0:(totals.received/p.price).clamp(0.0,1.0).toDouble(),
          color:_teal,backgroundColor:AppColors.panel2,minHeight:6,borderRadius:BorderRadius.circular(4)),
        _line(remaining>=0?'المتبقي':'زيادة بالمستلم',remaining.abs(),AppColors.accent),
        _line('تكاليف المشروع',totals.costs),
        if(open)_line('صافي المستلم',totals.profit),
      ])));
  }

  List<Widget> detail(WorkProject p){
    final totals=work.report(project:p.id);
    return [
      Wrap(alignment:WrapAlignment.spaceBetween,children:[
        TextButton.icon(onPressed:()=>setState(()=>selected=null),icon:const Icon(Icons.arrow_back),label:const Text('المشاريع')),
        TextButton.icon(onPressed:()=>edit(project:p),icon:const Icon(Icons.edit_outlined),label:const Text('تعديل المشروع'))]),
      card(p,totals,open:true),
      Wrap(spacing:8,children:[
        FilledButton.icon(onPressed:totals.received>=p.price?null:()=>edit(project:p,kind:'receipt'),
          icon:const Icon(Icons.add),label:const Text('دفعة مستلمة')),
        OutlinedButton(onPressed:()=>edit(project:p,kind:'cost'),child:const Text('إضافة مصروف'))]),
      const SizedBox(height:14),
      ...history(totals.entries),
    ];
  }

  List<Widget> report(){
    final key=ymd(day).substring(0,[10,7,4,0][period]);
    final total=work.report(period:key);
    final rows=total.entries.where((m)=>scope==0||(scope==2)==(m.kind=='private')).toList();
    void shift(int n)=>setState(()=>day=switch(period){
      0=>DateTime(day.year,day.month,day.day+n),
      1=>DateTime(day.year,day.month+n),
      _=>DateTime(day.year+n)});
    return [
      Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        _menu('الفترة',_periods[period],_periods,(s)=>setState(()=>period=_periods.indexOf(s))),
        if(period!=3)Wrap(alignment:WrapAlignment.spaceBetween,children:[
          IconButton(tooltip:'السابق',onPressed:()=>shift(-1),icon:const Icon(Icons.arrow_back)),
          TextButton(onPressed:()async{
            final d=await _pick(context,day);
            if(d!=null&&mounted)setState(()=>day=d);
          },child:Text(key,style:_heading)),
          IconButton(tooltip:'التالي',onPressed:()=>shift(1),icon:const Icon(Icons.arrow_forward)),
        ]),
        Wrap(spacing:6,children:[for(var i=0;i<_scopes.length;i++)
          ChoiceChip(showCheckmark:false,label:Text(_scopes[i]),selected:i==scope,onSelected:(_)=>setState(()=>scope=i))]),
        const Divider(),
        if(scope!=2)...[
          _line('المبالغ المستلمة',total.received,_teal),
          _line('مصاريف المشاريع',total.costs,AppColors.bad),
          _line('صافي المشاريع',total.profit),
        ],
        if(scope!=1)_line('مصاريف شخصية',total.personal,AppColors.bad),
        if(scope==0)...[const Divider(),_line('المتبقي بعد المصاريف',total.net,total.net<0?AppColors.bad:_teal)],
        if(scope!=1)OutlinedButton.icon(onPressed:()=>edit(kind:'private'),
          icon:const Icon(Icons.add),label:const Text('مصروف شخصي')),
      ])),
      if(scope==1)for(final p in work.projects.values)
        if(rows.any((m)=>m.project==p.id))projectSummary(p,work.report(period:key,project:p.id)),
      ...history(rows),
    ];
  }

  Widget projectSummary(WorkProject p,Statement s)=>Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('${p.avatar}  ${p.name}',style:_heading),
    _line('المستلم',s.received),_line('التكاليف',s.costs),_line('الصافي',s.profit),
  ]));

  List<Widget> history(List<Movement> rows){
    final ordered=rows.indexed.toList()..sort((a,b){
      final d=b.$2.date.compareTo(a.$2.date);
      return d==0?b.$1.compareTo(a.$1):d;
    });
    return [
      const Text('الحركات المالية',style:_heading),const SizedBox(height:10),
      if(rows.isEmpty)const Text('لا توجد حركات لهذه الفترة'),
      for(final (_,m) in ordered)Panel(child:ListTile(contentPadding:EdgeInsets.zero,
        title:Text('${cashKinds[m.kind]}  •  ${_money(m.amount)}',
          style:TextStyle(color:m.kind=='receipt'?_teal:AppColors.bad,fontWeight:FontWeight.bold)),
        subtitle:Text([if(m.project.isNotEmpty)work.projects[m.project]?.name??'مشروع',m.date,if(m.note.isNotEmpty)m.note].join(' · ')),
        trailing:IconButton(tooltip:'حذف الحركة',icon:const Icon(Icons.delete_outline),
          onPressed:()async{
            if(await confirm(context,'حذف ${cashKinds[m.kind]} بقيمة ${_money(m.amount)}؟')){
              await widget.record({'t':'cash_remove','entry':m.id});
            }
          }))),
    ];
  }
}

class _Editor extends StatefulWidget{
  final WorkProject? project;
  final String? kind;
  final int received;
  const _Editor({this.project,this.kind,required this.received});
  @override State<_Editor> createState()=>_EditorState();
}

class _EditorState extends State<_Editor>{
  final form=GlobalKey<FormState>();
  WorkProject? get p=>widget.project;
  bool get project=>widget.kind==null;
  late String name=p?.name??'', note=project?p?.description??'':'',
    avatar=p?.avatar??_avatars.first, stage=p?.stage??stages[1];
  late DateTime day=project&&p!=null?DateTime.parse(p!.date):DateTime.now();
  late String time=p?.time??now().substring(11,16);
  int amount=0;

  void submit(){
    if(!form.currentState!.validate())return;
    form.currentState!.save();
    Navigator.pop(context,<String,dynamic>{
      'date':ymd(day),
      if(project)...{
        't':'project','project':p?.id??newId(),'name':name,'stage':stage,
        'description':note,'time':time,'avatar':avatar,'price':amount,
      }else ...{
        't':'cash','kind':widget.kind,if(p!=null)'project':p!.id,
        'amount':amount,'note':note,
      }
    });
  }

  @override Widget build(BuildContext context)=>SingleChildScrollView(
    padding:EdgeInsets.fromLTRB(20,0,20,MediaQuery.viewInsetsOf(context).bottom+28),
    child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(project?(p==null?'مشروع جديد':'تعديل المشروع'):cashKinds[widget.kind]!,style:_heading),
      if(project)...[
        Wrap(spacing:3,children:[for(final icon in _avatars)
          ChoiceChip(label:Text(icon,style:const TextStyle(fontSize:20)),showCheckmark:false,
            selected:avatar==icon,onSelected:(_)=>setState(()=>avatar=icon))]),
        TextFormField(initialValue:name,maxLength:90,decoration:const InputDecoration(labelText:'اسم المشروع'),
          validator:(v)=>v!.trim().isEmpty?'اكتب اسم المشروع':null,onSaved:(v)=>name=v!.trim()),
        _menu('حالة المشروع',stage,stages,(s)=>setState(()=>stage=s)),
      ],
      const SizedBox(height:14),
      TextFormField(initialValue:project?p?.price.toString():null,keyboardType:TextInputType.number,
        decoration:InputDecoration(labelText:project?'قيمة المشروع بالدينار':'المبلغ بالدينار',
          helperText:widget.kind=='receipt'?'المتبقي ${_money(p!.price-widget.received)}':null),
        validator:(v){
          final n=project&&latinDigits(v!.trim())=='0'?0:parseAmount(v??'');
          if(n==null)return 'اكتب مبلغ صحيح بالدينار';
          if(project&&n<widget.received)return 'القيمة أقل من الدفعات المستلمة';
          if(widget.kind=='receipt'&&n>p!.price-widget.received)return 'الدفعة أكبر من المتبقي';
          amount=n;
          return null;
        }),
      TextButton.icon(icon:const Icon(Icons.event_outlined),
        label:Text('${project?"تاريخ استلام المشروع":"تاريخ الحركة"}  •  ${ymd(day)}'),onPressed:()async{
          final d=await _pick(context,day);
          if(mounted&&d!=null)setState(()=>day=d);
        }),
      if(project)TextButton.icon(icon:const Icon(Icons.schedule),
        label:Text('وقت الاستلام  •  ${time.isEmpty?"تحديد":time}'),onPressed:()async{
          final t=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(
            DateTime.tryParse('2000-01-01 $time')??DateTime.now()));
          if(t!=null&&mounted)setState(()=>time='${two(t.hour)}:${two(t.minute)}');
        }),
      TextFormField(initialValue:note,maxLines:3,maxLength:project?1200:300,
        decoration:InputDecoration(labelText:project?'تفاصيل المشروع':'تفاصيل الحركة'),
        onSaved:(v)=>note=v!.trim()),
      FilledButton(onPressed:submit,child:const Text('حفظ')),
    ])));
}
