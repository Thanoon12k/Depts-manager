import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pending.dart';
import 'accounts.dart';
import 'work.dart';
import 'daily.dart';
import 'shopping.dart';
import 'store.dart';
import 'sync.dart';
import 'theme.dart';

class HomePage extends StatefulWidget {
  final Store store;
  final String bookKey;
  final VoidCallback onLock;
  /// Uploads and downloads the book; tests pass a fake.
  final SyncFn sync;
  const HomePage({super.key, required this.store, required this.bookKey, required this.onLock, this.sync = syncBook});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const every = Duration(seconds: 30);
  late Book _b = widget.store.book(widget.bookKey);
  final _amount = TextEditingController(), _note = TextEditingController();
  final _scroll = ScrollController(), _amountFocus = FocusNode();
  String? _shop;
  String? _page = 'يومي', _person;
  final _daily = GlobalKey<DailyPageState>();

  String _date = today();
  bool _syncing = false, _offline = false;
  String? _lastSync;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(every, (_) => _sync());
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    for (final c in [_amount, _note]) {
      c.dispose();
    }
    _scroll.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _sync();
  }

  Saved get _saved => widget.store.saved(widget.bookKey)!;
  int get _pending => _saved.pending.length;

  /// Uploads the queue and pulls other phones' changes; offline just leaves the queue.
  /// With automatic upload off, only a [manual] call uploads (all, or the events in [only]);
  /// the automatic calls then just download. Returns an error message, or null.
  Future<String?> _sync({bool manual = false, Set<String>? only}) async {
    if (!mounted) return null;
    if (!_saved.consent) return 'المزامنة السحابية غير مفعلة';
    if (_syncing) return 'جاري رفع ثاني، جرب بعد شوية';
    setState(() => _syncing = true);
    String? err;
    try {
      final push = manual || _saved.auto ? only : const <String>{};
      final changed = await widget.sync(widget.store, widget.bookKey, only: push);
      if (!mounted) return null;
      if (changed) _b = widget.store.book(widget.bookKey);
      _offline = false;
      _lastSync = now().substring(11, 16);
    } catch (_) {
      _offline = true;
      err = 'ماكو إنترنت، العمليات باقية بالقائمة';
    }
    if (mounted) setState(() => _syncing = false);
    return err;
  }

  Future<void> _openPending() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PendingPage(store: widget.store, bookKey: widget.bookKey,
            push: (only) => _sync(manual: true, only: only))));
    if (mounted) setState(() {});
  }

  Future<void> _setAuto(bool on) async {
    setState(() => _saved.auto = on);
    await widget.store.save();
    if (on) _sync();
  }

  Future<void> _record(Map<String, dynamic> event) async {
    final b = await widget.store.record(widget.bookKey, event);
    if (!mounted) return;
    setState(() => _b = b);
    _sync();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Shop? _shopById(String? id) => _b.shops.where((s) => s.id == id).firstOrNull;

  Future<void> _add(String kind) async {
    final shop = _shopById(_shop);
    final amount = parseAmount(_amount.text);
    if (shop == null || amount == null) return _say('اختار الدكان واكتب المبلغ صح (أرقام بس)');
    final note = _note.text.trim();
    final closed = _b.archive.length;
    await _record({'t': kind, 'shop': shop.id, 'amount': amount, 'date': _date,
        'note': note.length > 300 ? note.substring(0, 300) : note});
    _amount.clear();
    _note.clear();
    if (mounted) FocusScope.of(context).unfocus();
    _say(_b.archive.length > closed ? '✔ حساب ${shop.name} تصفّر وانتقل للأرشيف'
        : (kind == 'buy' ? '✔ انسجل المسواك' : '✔ انسجل التسديد'));
  }

  Future<void> _payAll(Shop shop) async {
    final bal = _b.shopBalance(shop.id);
    if (bal <= 0 ||
        !await confirm(context, 'تسدد كل دين ${shop.name} (${iqd(bal)} د.ع)؟ الحساب راح يتصفر وينتقل للأرشيف.')) {
      return;
    }
    await _record({'t': 'pay', 'shop': shop.id, 'amount': bal, 'date': today(), 'note': ''});
    _say('✔ حساب ${shop.name} تصفّر وانتقل للأرشيف');
  }

  Future<void> _delete(Entry e) async {
    if (!await confirm(context, 'تحذف هذا التسجيل؟')) return;
    await _record({'t': 'del', 'entry': e.id});
  }

  void _pick(Shop shop) {
    setState(() => _shop = shop.id);
    _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    _amountFocus.requestFocus();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(_date),
        firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 365)));
    if (d != null) setState(() => _date = ymd(d));
  }

  @override
  Widget build(BuildContext context) {
    final shops = [..._b.shops]..sort((a, b) => _b.shopBalance(b.id).compareTo(_b.shopBalance(a.id)));
    final nested = _page=='قائمة المسواك'||_page=='الحسابات';
    return PopScope(canPop:!nested,onPopInvokedWithResult:(popped,result){
      if(!popped && nested)setState(()=>_page='المزيد');
    },child:Scaffold(
      appBar: AppBar(
        leading:nested?BackButton(onPressed:()=>setState(()=>_page='المزيد')):null,
        titleSpacing: 16,
        title: _page=='يومي' ? const FittedBox(fit:BoxFit.scaleDown,
          child:Text('مهام يومي إن شاء الله',style:TextStyle(fontWeight:FontWeight.w800)))
          : const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('🧾 ', style: TextStyle(fontSize: 24)),
            Text.rich(TextSpan(text: 'دفتر ', style: TextStyle(fontWeight: FontWeight.w800),
                children: [TextSpan(text: 'يومي', style: TextStyle(color: AppColors.accent))])),
          ]),
        ),
        actions: [
          _syncChip(),
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Btn('🔒 قفل', kind: BtnKind.ghost, onTap: widget.onLock),
          ),
        ],
      ),
      bottomNavigationBar: _navigation(),
      body: SafeArea(
        child: _page == 'يومي' ? DailyPage(key:_daily,book:_b,record:_record)
          : _page == 'المزيد' ? _more()
          : _page == 'أعمالي' ? WorkPage(book:_b, record:_record)
          : _page == 'الحسابات' ? AccountsSummary(book: _b)
          : _page == 'قائمة المسواك' ? ShoppingPage(book: _b, record: _record)
          : _page == 'قوائم خاصة' ? PersonalLists(book: _b, selected: _person, record: _record, select: (id) => setState(() => _person = id))
          : RefreshIndicator(
          onRefresh: () => _sync(manual: true),
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _hero(),
              const SizedBox(height: 10),
              _form(),
              for (final s in shops) _shopCard(s),
              _shopsEditor(),
              _syncEditor(),
              _archive(),
            ],
          ),
        ),
      ),
    ));
  }

  Widget _more() => ListView(padding:const EdgeInsets.all(16),children:[
    for(final (label,icon,color) in const [
      ('الحسابات',Icons.insights_rounded,AppColors.credit),
      ('قائمة المسواك',Icons.shopping_basket_rounded,AppColors.good),
    ]) Panel(child:ListTile(
      leading:CircleAvatar(backgroundColor:color.withValues(alpha:.1),child:Icon(icon,color:color)),
      title:Text(label,style:const TextStyle(fontWeight:FontWeight.bold)),
      trailing:const Icon(Icons.chevron_right),
      onTap:()=>setState(()=>_page=label))),
    Panel(child: SwitchListTile(
      title: const Text('المزامنة السحابية'),
      subtitle: const Text('اختيارية: ترفع المهام والحسابات والأسماء والمبالغ إلى السحابة عبر اتصال آمن.'),
      value: _saved.consent,
      onChanged: _syncing ? null : (on) async {
        if (on && !await confirm(context, 'توافق على إرسال بيانات هذا الدفتر (بما فيها الحسابات والمبالغ) إلى Supabase للمزامنة بين أجهزتك؟')) return;
        if (!mounted) return;
        setState(() {
          _saved.consent = on;
          if (on) _saved.everSynced = true;
        });
        await widget.store.save();
        if (on) await _sync();
      },
    )),
    if (_saved.legacySync != null) const Panel(child: Text('احتفظنا ببياناتك المحلية القديمة. قبل ربط أجهزة أخرى تأكد من اكتمال نقل سجلاتك القديمة مع الدعم.')),
    Panel(child: ListTile(
      leading: const Icon(Icons.lock_outline),
      title: const Text('نسخ رمز ربط جهاز آخر'),
      subtitle: const Text('الرمز السري يتيح الوصول الكامل إلى الدفتر؛ لا تشاركه مع أي شخص.'),
      onTap: () async {
        if (!_saved.consent) return _say('فعّل المزامنة أولاً.');
        if (!await confirm(context, 'نسخ رمز المزامنة السري؟ استخدمه على جهازك الآخر فقط.')) return;
        await Clipboard.setData(ClipboardData(text: _saved.sync));
        if (mounted) _say('تم نسخ الرمز. امسح الحافظة بعد الربط.');
      },
    )),
    Panel(child: ListTile(
      leading: const Icon(Icons.link),
      title: const Text('ربط هذا الدفتر بدفتر مزامن'),
      subtitle: const Text('ادمج سجلات هذا الجهاز مع دفتر جهازك الآخر.'),
      onTap: _syncing ? null : () async {
        if (_saved.everSynced) return _say('هذا الدفتر سبق أن تزامن. لا يمكن تغيير رمز دفتر متزامن.');
        final controller = TextEditingController();
        final entered = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('رمز المزامنة الخاص'),
            content: TextField(controller: controller, obscureText: true,
              autocorrect: false, enableSuggestions: false),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء')),
              TextButton(onPressed: () => Navigator.pop(ctx, controller.text),
                child: const Text('متابعة'))],
          ),
        );
        controller.dispose();
        if (entered == null || !mounted) return;
        final code = entered.trim().toLowerCase();
        if (!validSyncCode(code)) return _say('رمز غير صالح.');
        if (!await confirm(context, 'سيتم إرسال جميع سجلات هذا الجهاز ودمجها مع الدفتر الآخر في السحابة. هل أنت متأكد؟')) return;
        if (!mounted || _syncing) return;
        setState(() => _syncing = true);
        try {
          if (!await bookExists(code)) { if (mounted) _say('الدفتر غير موجود.'); return; }
          await widget.store.join(widget.bookKey, code);
          _saved.consent = true;
          _saved.everSynced = true;
          await widget.store.save();
        } catch (_) {
          if (mounted) _say('تعذر الربط. بقيت بياناتك المحلية.');
        } finally {
          if (mounted) setState(() => _syncing = false);
        }
        if (mounted && _saved.consent) await _sync();
      },
    )),
    Panel(child: ListTile(
      leading: const Icon(Icons.privacy_tip_outlined),
      title: const Text('الخصوصية وحذف البيانات'),
      subtitle: const SelectableText('https://thanoon12k.github.io/Depts-manager/privacy-policy.html'),
    )),
    Panel(child: ListTile(
      leading: const Icon(Icons.delete_forever_outlined),
      title: const Text('حذف الدفتر وبيانات المزامنة نهائياً'),
      onTap: _syncing ? null : () async {
        if (!await confirm(context, 'حذف كل السجلات المحلية والسحابية لهذا الدفتر نهائياً؟ الأجهزة الأخرى تحتفظ بنسخها المحلية؛ احذفها منها أيضاً.')) return;
        if (!mounted || _syncing) return;
        setState(() => _syncing = true);
        try {
          if (_saved.everSynced) await deleteRemoteBook(_saved.sync);
          await widget.store.removeLocal(widget.bookKey);
          if (mounted) widget.onLock();
        } catch (_) {
          if (mounted) _say('تعذر تأكيد الحذف. بقيت البيانات على الجهاز؛ جرّب عند توفر الإنترنت.');
        } finally {
          if (mounted) setState(() => _syncing = false);
        }
      },
    )),
    Panel(child: ListTile(
      leading: const Icon(Icons.smart_toy_outlined),
      title: const Text('ربط مساعد ذكي (MCP)'),
      onTap: !_saved.consent ? null : () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('ربط دفتر يومي'),
          content: const Text('شغّل mcp/server.mjs على حاسوبك واضبط DEBTS_BOOK_CODE في إعدادات المساعد المحلي. فعّل DEBTS_WRITE بقيمة 1 للسماح بالتعديل.\\n\\nرمز المزامنة يتيح الوصول الكامل للدفتر. لا ترسله بالمحادثة ولا تشاركه مع أحد. امسح الحافظة بعد الإعداد.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            TextButton(onPressed: () async {
              if (!mounted) { Navigator.pop(ctx); return; }
              await Clipboard.setData(ClipboardData(text: _saved.sync));
              if (ctx.mounted) Navigator.pop(ctx);
            }, child: const Text('نسخ الرمز السري')),
          ],
        ),
      ),
    )),
  ]);

  Widget _navigation() {
    const tabs = <(String?,String,IconData,Color)>[
      (null,'الدكاكين',Icons.storefront_rounded,Color(0xFFE8552A)),
      ('قوائم خاصة','الأشخاص',Icons.people_alt_rounded,Color(0xFF8658CB)),
      ('يومي','يومي',Icons.add_rounded,AppColors.accent),
      ('أعمالي','أعمالي',Icons.work_rounded,Color(0xff08766d)),
      ('المزيد','المزيد',Icons.more_horiz_rounded,AppColors.credit),
    ];
    final active = _page=='الحسابات'||_page=='قائمة المسواك'?'المزيد':_page;
    final reduce = MediaQuery.of(context).disableAnimations;
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 260);
    return SafeArea(top:false,child:Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:Container(
      padding:const EdgeInsets.symmetric(horizontal:5,vertical:8),
      decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(30),
        border:Border.all(color:AppColors.line),
        boxShadow:const [BoxShadow(color:Color(0x223A2A10),blurRadius:20,offset:Offset(0,8)),
          BoxShadow(color:Color(0x11000000),blurRadius:4,offset:Offset(0,2))]),
      child:Row(children:[for(final (page,label,icon,color) in tabs)
        Expanded(child:Semantics(selected:active==page,button:true,child:InkWell(
          borderRadius:BorderRadius.circular(22),onTap:(){
            if(page=='يومي' && _page==page){_daily.currentState?.add();return;}
            if(_page==page && _person==null)return;
            FocusScope.of(context).unfocus();HapticFeedback.selectionClick();
            setState((){_page=page;_person=null;});
          },child:Column(mainAxisSize:MainAxisSize.min,children:[
            AnimatedContainer(duration:duration,curve:Curves.easeOutCubic,
              transform:Matrix4.translationValues(0,page=='يومي'?-6:active==page?-4:0,0),
              width:page=='يومي'?54:46,height:page=='يومي'?54:40,decoration:BoxDecoration(borderRadius:BorderRadius.circular(page=='يومي'?30:16),
                gradient:LinearGradient(colors:page=='يومي'?const [AppColors.accent2,AppColors.accent]:active==page?[color,color.withValues(alpha:.72)]:[Colors.white,AppColors.panel2]),
                boxShadow:active==page?[BoxShadow(color:color.withValues(alpha:.35),blurRadius:8,offset:const Offset(0,4))]:[]),
              child:Icon(icon,color:active==page||page=='يومي'?Colors.white:AppColors.muted,size:page=='يومي'?36:23)),
            const SizedBox(height:3),
            Text(label,maxLines:1,style:TextStyle(fontSize:11,fontWeight:active==page?FontWeight.w800:FontWeight.w600,color:active==page?color:AppColors.muted)),
          ])))),
      ]),
    )));
  }

  /// "☁️" when everything is uploaded, "⏳ 3" while changes wait for the internet.
  Widget _syncChip() {
    final n = _pending;
    final (label, color) = _syncing
        ? ('↻', AppColors.muted)
        : n > 0 ? ('⏳ $n', AppColors.accent2) : ('☁️ ✔', AppColors.good);
    return InkWell(
      onTap: n > 0 ? _openPending : () => _sync(manual: true),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: AppColors.panel, borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.line)),
        child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 14)),
      ),
    );
  }

  Widget _hero() => Panel(
        child: Row(children: [
          const Text('🧾', style: TextStyle(fontSize: 44)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مجموع اللي علي هسه', style: TextStyle(color: AppColors.muted, fontSize: 13)),
              Text.rich(TextSpan(children: [
                TextSpan(text: iqd(_b.total)),
                const TextSpan(text: ' د.ع', style: TextStyle(fontSize: 16)),
              ]), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.accent, height: 1.2)),
              if (_pending > 0 && (_offline || !_saved.auto))
                Text(
                    _saved.auto
                        ? '📴 ماكو إنترنت: $_pending تسجيل محفوظ بالقائمة، يرتفع لحاله أول ما يرجع'
                        : '⏳ $_pending عملية معلقة، الرفع يدوي: دوس ⏳ فوق وارفعها',
                    style: const TextStyle(color: AppColors.accent2, fontSize: 12)),
            ]),
          ),
        ]),
      );

  Widget _label(String t) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Text(t, style: const TextStyle(color: AppColors.muted, fontSize: 13)));

  Widget _form() => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('تسجيل جديد', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          _label('الدكان'),
          DropdownButtonFormField<String>(
            key: ValueKey(_shop),
            initialValue: _shopById(_shop)?.id,
            hint: const Text('— اختار —'),
            isExpanded: true,
            dropdownColor: AppColors.panel2,
            items: [for (final s in _b.shops) DropdownMenuItem(value: s.id, child: Text(s.name))],
            onChanged: (v) => setState(() => _shop = v),
          ),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _label('المبلغ (دينار)'),
                TextField(
                  controller: _amount,
                  focusNode: _amountFocus,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹,٬]'))],
                  decoration: const InputDecoration(hintText: 'مثلاً 15000'),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _label('التاريخ'),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(12),
                  child: InputDecorator(
                    decoration: const InputDecoration(suffixIcon: Icon(Icons.event, size: 18)),
                    child: Text(_date),
                  ),
                ),
              ]),
            ),
          ]),
          _label('التفاصيل (اختياري)'),
          TextField(controller: _note, decoration: const InputDecoration(hintText: 'خبز، بيض، غاز...')),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Btn('🛒 مسواك (دين)', onTap: () => _add('buy'))),
            const SizedBox(width: 8),
            Expanded(child: Btn('💵 تسديد', kind: BtnKind.pay, onTap: () => _add('pay'))),
          ]),
        ]),
      );

  Widget _entryRow(Entry e, {bool deletable = false}) {
    final waiting = _saved.pending.contains(e.id);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${e.isBuy ? '+' : '−'}${iqd(e.amount)}',
            style: TextStyle(fontWeight: FontWeight.w700, color: e.isBuy ? AppColors.accent : AppColors.good)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e.isBuy ? 'مسواك' : 'تسديد'}${e.note.isEmpty ? '' : ' · ${e.note}'}', style: const TextStyle(fontSize: 14)),
            Text('${e.date}${waiting ? ' · ⏳ ينتظر الرفع' : ''}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ]),
        ),
        if (deletable)
          InkWell(
            onTap: () => _delete(e),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AppColors.panel2, borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.line)),
              child: const Text('✕', style: TextStyle(color: AppColors.muted, fontSize: 13)),
            ),
          ),
      ]),
    );
  }

  Widget _shopCard(Shop s) {
    final items = _b.openEntries(s.id);
    final bal = balance(items);
    final edge = bal > 0 ? AppColors.accent : (bal < 0 ? AppColors.credit : AppColors.good);
    TextSpan money(int n) => TextSpan(children: [
          TextSpan(text: iqd(n)),
          const TextSpan(text: ' د.ع', style: TextStyle(fontSize: 14, color: AppColors.muted)),
        ]);
    return Panel(
      edge: edge,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        Text.rich(bal == 0 ? const TextSpan(text: '✔ صفر') : money(bal.abs()),
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: bal > 0 ? AppColors.text : edge)),
        Text(
          bal > 0 ? 'دين من ${items.last.date} · ${items.length} تسجيل'
              : bal < 0 ? 'رصيد إلي عنده (دافع زايد)' : 'ما علي شي',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Btn('🛒 سجّل', kind: BtnKind.ghost, onTap: () => _pick(s))),
          if (bal > 0) ...[
            const SizedBox(width: 8),
            Expanded(child: Btn('💵 سدد الكل', kind: BtnKind.pay, onTap: () => _payAll(s))),
          ],
        ]),
        if (items.isNotEmpty)
          ExpansionTile(
            title: const Text('التفاصيل', style: TextStyle(color: AppColors.muted, fontSize: 14)),
            children: [for (final e in items) _entryRow(e, deletable: true)],
          ),
      ]),
    );
  }

  Widget _shopsEditor() => Panel(
        child: ExpansionTile(
          title: const Text.rich(TextSpan(children: [
            TextSpan(text: '🏪 الدكاكين ', style: TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: 'إضافة، تعديل اسم، حذف', style: TextStyle(color: AppColors.muted, fontSize: 13)),
          ])),
          children: [
            _ShopRow(key: const ValueKey('new'), name: '', hint: 'اسم الدكان الجديد', saveLabel: '➕ إضافة',
                onSave: (name) => _record({'t': 'shop', 'shop': newId(), 'name': name})),
            for (final s in _b.shops)
              _ShopRow(
                key: ValueKey(s.id),
                name: s.name,
                saveLabel: 'حفظ',
                onSave: (name) async {
                  await _record({'t': 'shop', 'shop': s.id, 'name': name});
                  _say('✔ انحفظ');
                },
                onRemove: () async {
                  if (_b.openEntries(s.id).isNotEmpty) return _say('ما ينحذف: الدكان بي حساب مفتوح، سدده أول');
                  if (!await confirm(context, 'تحذف ${s.name}؟')) return;
                  if (_shop == s.id) _shop = null;
                  await _record({'t': 'unshop', 'shop': s.id});
                },
              ),
          ],
        ),
      );

  Widget _syncEditor() {
    final n = _pending;
    return Panel(
      child: ExpansionTile(
        title: Text.rich(TextSpan(children: [
          const TextSpan(text: '☁️ المزامنة ', style: TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: n > 0 ? '$n تسجيل بالقائمة' : 'كل شي مرفوع',
              style: TextStyle(color: n > 0 ? AppColors.accent2 : AppColors.muted, fontSize: 13)),
        ])),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            n == 0
                ? '✔ كل التسجيلات مرفوعة${_lastSync == null ? '' : ' (آخر مزامنة $_lastSync)'}.'
                : !_saved.auto ? '$n عملية معلقة. الرفع يدوي: شوفها وارفعها من العمليات المعلقة.'
                : _offline ? '📴 ماكو إنترنت. التسجيلات محفوظة بالقائمة على التلفون، وترتفع لحالها أول ما يرجع الإنترنت.'
                : 'جاري رفع $n تسجيل...',
            style: const TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _saved.auto,
            onChanged: _setAuto,
            activeThumbColor: AppColors.good,
            title: const Text('⚡ رفع تلقائي', style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(_saved.auto ? 'العمليات ترتفع لحالها أول ما يكون إنترنت' : 'العمليات تبقى معلقة لحد ما ترفعها انت',
                style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ),
          Row(children: [
            Expanded(child: Btn('📋 المعلقة ($n)', kind: BtnKind.ghost, onTap: _openPending)),
            const SizedBox(width: 8),
            Expanded(child: Btn(_syncing ? '↻ جاري...' : '⬆ ارفع الكل', kind: BtnKind.ghost,
                onTap: () async {
                  final err = await _sync(manual: true);
                  if (err != null) _say(err);
                })),
          ]),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _archive() => Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text.rich(TextSpan(children: [
            TextSpan(text: '🗄️ الأرشيف ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            TextSpan(text: 'الحسابات اللي تصفرت', style: TextStyle(color: AppColors.muted, fontSize: 12)),
          ])),
          if (_b.archive.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 6),
                child: Text('لسه ماكو حساب متصفر.', style: TextStyle(color: AppColors.muted))),
          for (final a in _b.archive)
            ExpansionTile(
              title: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(a.shopName, style: const TextStyle(fontWeight: FontWeight.w800)),
                Pill('${a.from} ← ${a.to}'),
                Pill('مسواك ${iqd(a.bought)}'),
                const Pill('مسدد ✔', ok: true),
              ]),
              children: [for (final e in a.entries) _entryRow(e)],
            ),
        ]),
      );
}

class _ShopRow extends StatefulWidget {
  final String name, saveLabel;
  final String? hint;
  final Future<void> Function(String) onSave;
  final VoidCallback? onRemove;
  const _ShopRow({super.key, required this.name, required this.saveLabel, required this.onSave,
      this.hint, this.onRemove});
  @override
  State<_ShopRow> createState() => _ShopRowState();
}

class _ShopRowState extends State<_ShopRow> {
  late final _c = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: TextField(controller: _c, maxLength: 60,
              decoration: InputDecoration(hintText: widget.hint, counterText: ''))),
          const SizedBox(width: 8),
          Btn(widget.saveLabel, kind: widget.onRemove == null ? BtnKind.main : BtnKind.ghost, onTap: () async {
            final name = _c.text.trim();
            if (name.isEmpty) return;
            await widget.onSave(name);
            if (widget.onRemove == null) _c.clear();
          }),
          if (widget.onRemove != null) ...[
            const SizedBox(width: 6),
            Btn('🗑', kind: BtnKind.ghost, onTap: widget.onRemove),
          ],
        ]),
      );
}
