// The debts book (دفتر الدين): purchases on credit per shop, payments, and an archive.
//
// Each shop has an open account: purchases add to the debt, payments subtract. When a
// payment brings a shop's balance to zero (or below), its open entries move to the archive
// as one closed account; any overpayment carries into the new account as credit.
//
// A book is a log of change events; the shops, balances and archive are rebuilt by replaying
// it in time order. New events wait in a queue on the phone and are uploaded whenever there is
// internet (see sync.dart), so the same book can be kept on several phones.
//
// A PIN unlocks a book locally; a cryptographically random token is separate.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'ledger.dart';
part 'day_task.dart';

const defaultShops = ['الدكان الأول', 'الدكان الثاني', 'الدكان الثالث', 'المتجر'];
const creditNote = 'رصيد زايد من الحساب السابق';

const _dbKey = 'debts_db';
final _rand = Random.secure();

String hex(int chars) => List.generate(chars, (_) => _rand.nextInt(16).toRadixString(16)).join();
String newId() => hex(16);

String two(int n) => n.toString().padLeft(2, '0');
String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String today() => ymd(DateTime.now());
String now() {
  final d = DateTime.now();
  return '${ymd(d)} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}.${d.millisecond.toString().padLeft(3, '0')}';
}

/// Arabic and Persian digits to Latin ones.
String latinDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  return s.split('').map((c) {
    final i = ar.contains(c) ? ar.indexOf(c) : fa.indexOf(c);
    return i >= 0 ? '$i' : c;
  }).join();
}

int? parseAmount(String raw) {
  final t = latinDigits(raw).replaceAll(RegExp(r'[,٬\s]'), '');
  if (!RegExp(r'^\d{1,10}$').hasMatch(t)) return null;
  final n = int.parse(t);
  return n > 0 && n < 10000000000 ? n : null;
}

/// A new book's PIN: 6 digits. (Version 1.5 made 4-digit books; those still open.)
bool validPin(String p) => RegExp(r'^\d{6}$').hasMatch(p);

/// A shareable sync token is independent of the local PIN.
bool validSyncCode(String code) => RegExp(r'^[a-f0-9]{64}$').hasMatch(code);

/// 1234567 -> "1,234,567"
String iqd(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class Entry {
  final String id, shop, kind, date, note, created; // kind: buy | pay
  final int amount;
  Entry({
    required this.id,
    required this.shop,
    required this.kind,
    required this.amount,
    required this.date,
    required this.note,
    required this.created,
  });
  bool get isBuy => kind == 'buy';
}

class Shop {
  final String id;
  String name;
  Shop(this.id, this.name);
}

class PersonalEntry {
  final int change; // Positive when I receive money, negative when I give it.
  final String date, note, id;
  PersonalEntry(this.change, this.date, this.note, [this.id = '']);
}

class PersonalAccount {
  String name = 'حساب خاص';
  int outstanding = 0;
  final entries = <PersonalEntry>[];
}

class ShoppingItem {
  final String id;
  String month, name, note;
  int quantity, position;
  bool done;
  ShoppingItem(this.id, this.month, this.name, this.note, this.quantity,
      this.position, this.done);
}

class MonthlyBalance {
  final String month;
  final int general, personal, credit;
  final int shopCredit;
  MonthlyBalance(this.month, this.general, this.personal, this.credit, [this.shopCredit = 0]);
}

class Closed {
  final String id, shop, shopName, from, to, closed;
  final int bought, paid;
  final List<Entry> entries;
  Closed({
    required this.id,
    required this.shop,
    required this.shopName,
    required this.from,
    required this.to,
    required this.closed,
    required this.bought,
    required this.paid,
    required this.entries,
  });
}

int balance(Iterable<Entry> entries) => entries.fold(0, (s, e) => s + (e.isBuy ? e.amount : -e.amount));

int _byDate(Entry a, Entry b) {
  final c = a.date.compareTo(b.date);
  return c != 0 ? c : a.created.compareTo(b.created);
}

/// Events in replay order: by time, then id, so every phone rebuilds the same book.
int byTime(Map a, Map b) {
  final c = (a['at'] as String).compareTo(b['at']);
  return c != 0 ? c : (a['id'] as String).compareTo(b['id']);
}

/// The events that start a new book: the default shops. They have fixed ids and the earliest
/// time, so phones that start the same book send the same events (stored once), and a rename
/// made on any phone comes after them.
List<Map<String, dynamic>> startEvents() => [
      for (var i = 0; i < defaultShops.length; i++)
        {'id': 'startd$i', 'at': '0000-00-00 00:00:00.000', 't': 'shop', 'shop': 'd$i', 'name': defaultShops[i]},
    ];

/// The state of a book: what its events add up to.
class Book {
  String name = '';
  final List<Shop> shops = [];
  final List<Entry> entries = [];
  final List<Closed> archive = []; // newest first

  final tasks = <String,DayTask>{};
  final work = WorkLedger();
  final people = <String, PersonalAccount>{};
  final months = <MonthlyBalance>[];
  final shopping = <String, ShoppingItem>{};

  Book.replay(Iterable<Map<String, dynamic>> events) {
    final names = <String, String>{}; // last known name of every shop, removed ones too
    String? month;
    void closeMonth(String label) {
      var owed = 0, credit = 0;
      for (final person in people.values) {
        owed += max(0, person.outstanding);
        credit += max(0, -person.outstanding);
      }
      months.add(MonthlyBalance(label, total, owed, credit,
          shops.fold<int>(0, (sum, sh) => sum + max(0, -shopBalance(sh.id)))));
    }
    void advance(String next) {
      if (month == null) { month = next; return; }
      var cursor = DateTime.parse('${month!}-01');
      final end = DateTime.parse('$next-01');
      while (cursor.isBefore(end)) {
        closeMonth(ymd(cursor).substring(0, 7));
        cursor = DateTime(cursor.year, cursor.month + 1);
      }
      month = next;
    }
    final current = today().substring(0, 7);
    for (final e in [...events]..sort(byTime)) {
      try {
        final stamp = e['at'] as String;
        if (stamp.length >= 7 && DateTime.tryParse('${stamp.substring(0, 7)}-01') != null &&
            !stamp.startsWith('0000') && stamp.substring(0, 7).compareTo(current) <= 0) {
          advance(stamp.substring(0, 7));
        }
        _apply(e, names);
      } on TypeError {
        // a malformed event (e.g. from a newer app version): skip it
      }
    }
    advance(current);
    closeMonth(current);
  }

  void _apply(Map<String, dynamic> e, Map<String, String> names) {
    final shopId = e['shop'] as String?;
    Shop? shop = shops.where((s) => s.id == shopId).firstOrNull;
    switch (e['t']) {
      case 'day_add' || 'day_edit' || 'day_state' || 'day_order' || 'day_delete':
        applyDayEvent(tasks,e);
      case 'project_remove' || 'cash_edit' || 'project' || 'cash' || 'cash_remove':
        work.apply(e);
      case 'person':
        final id = e['person'] as String;
        final name = e['name'] as String;
        people.putIfAbsent(id, PersonalAccount.new).name = name;
      case 'receive' || 'give':
        final id = e['person'] as String;
        final amount = e['amount'] as int;
        if (amount <= 0) return;
        final entry = PersonalEntry(e['t'] == 'receive' ? amount : -amount,
            e['date'] as String, e['note'] as String? ?? '', e['id'] as String);
        final account = people.putIfAbsent(id, PersonalAccount.new);
        account.entries.add(entry);
        account.outstanding += entry.change;
      case 'unperson':
        final id = e['person'] as String;
        if (people[id]?.entries.isEmpty == true) people.remove(id);
      case 'personal_edit':
        final account = people[e['person']];
        if (account == null) return;
        final index = account.entries.indexWhere((x) => x.id == e['entry']);
        final amount = e['amount'] as int;
        if (index < 0 || amount <= 0) return;
        final old = account.entries[index];
        final change = old.change > 0 ? amount : -amount;
        account.entries[index] = PersonalEntry(change, e['date'] as String,
            e['note'] as String, old.id);
        account.outstanding += change - old.change;
      case 'personal_del':
        final account = people[e['person']];
        if (account != null) {
          account.entries.removeWhere((x) => x.id == e['entry']);
          account.outstanding = account.entries.fold<int>(0, (sum, x) => sum + x.change);
        }
      case 'shopping_add':
        final id = e['item'] as String;
        shopping.putIfAbsent(id, () => ShoppingItem(id, e['month'] as String,
            e['name'] as String, e['note'] as String? ?? '',
            e['quantity'] as int? ?? 1,
            e['position'] as int? ?? 0, false));
      case 'shopping_edit':
        final item = shopping[e['item']];
        if (item != null) {
          item.name = e['name'] as String? ?? item.name;
          item.note = e['note'] as String? ?? item.note;
          item.quantity = e['quantity'] as int? ?? item.quantity;
        }
      case 'shopping_done':
        final item = shopping[e['item']];
        if (item != null) item.done = e['done'] as bool;
      case 'shopping_delete':
        shopping.remove(e['item']);
      case 'shopping_order':
        final ids = e['items'] as List;
        for (var i = 0; i < ids.length; i++) {
          final item = shopping[ids[i]];
          if (item != null && item.month == e['month']) item.position = i;
        }
      case 'book':
        name = e['name'];
      case 'shop':
        names[shopId!] = e['name'];
        shop == null ? shops.add(Shop(shopId, e['name'])) : shop.name = e['name'];
      case 'unshop':
        if (shop != null && openEntries(shop.id).isEmpty) shops.remove(shop);
      case 'shop_edit':
        final index = entries.indexWhere((x) => x.id == e['entry'] && x.shop == shopId);
        final amount = e['amount'] as int;
        if (index < 0 || amount <= 0 || shop == null) return;
        final old = entries[index];
        entries[index] = Entry(id: old.id, shop: old.shop, kind: old.kind,
            amount: amount, date: e['date'] as String, note: e['note'] as String,
            created: old.created);
        _settleIfZero(shop, e);
      case 'del':
        entries.removeWhere((x) => x.id == e['entry']);
      case 'buy' || 'pay':
        if (shop == null) {
          // removed on another phone meanwhile: bring it back
          shop = Shop(shopId!, names[shopId] ?? '؟');
          shops.add(shop);
        }
        entries.add(
          Entry(
            id: e['id'],
            shop: shop.id,
            kind: e['t'],
            amount: e['amount'],
            date: e['date'],
            note: e['note'] ?? '',
            created: e['at'],
          ),
        );
        if (e['t'] == 'pay') _settleIfZero(shop, e);
    }
  }

  /// The shop's open entries, newest first.
  List<Entry> openEntries(String shopId) =>
      entries.where((e) => e.shop == shopId).toList()..sort((a, b) => _byDate(b, a));

  int shopBalance(String shopId) => balance(entries.where((e) => e.shop == shopId));

  /// What I owe in total right now (credits at a shop don't lower another shop's debt).
  int get total => shops.fold(0, (s, sh) => s + max(shopBalance(sh.id), 0));

  /// Archives the shop's open account once it is paid off; keeps any overpayment as credit.
  void _settleIfZero(Shop shop, Map<String, dynamic> e) {
    final items = openEntries(shop.id)..sort(_byDate);
    final bal = balance(items);
    if (items.isEmpty || bal > 0 || !items.any((x) => x.isBuy)) return;
    final day = (e['at'] as String).substring(0, 10);
    archive.insert(
      0,
      Closed(
        id: 'a${e['id']}',
        shop: shop.id,
        shopName: shop.name,
        from: items.first.date,
        to: items.last.date,
        closed: day,
        bought: items.where((x) => x.isBuy).fold(0, (s, x) => s + x.amount),
        paid: items.where((x) => !x.isBuy).fold(0, (s, x) => s + x.amount),
        entries: items,
      ),
    );
    entries.removeWhere((x) => x.shop == shop.id);
    if (bal < 0) {
      entries.add(
        Entry(
          id: 'c${e['id']}',
          shop: shop.id,
          kind: 'pay',
          amount: -bal,
          date: day,
          note: creditNote,
          created: e['at'],
        ),
      );
    }
  }
}

/// A book on this phone: its event log, the events not uploaded yet, and where the last
/// download stopped.
class Saved {
  String sync; // the book's code on the server; the same code on two phones = the same book
  final List<Map<String, dynamic>> events;
  final Set<String> pending;
  int after;
  bool consent = false;
  bool everSynced = false;
  String? legacySync; // retained locally for recovery; never sent by the new API.
  bool auto = true; // false: queued events go up only when the person pushes them
  Saved(this.sync, this.events, this.pending, this.after);

  /// The queued events, oldest first.
  List<Map<String, dynamic>> get queue => events.where((e) => pending.contains(e['id'])).toList()..sort(byTime);

  factory Saved.fromJson(Map<String, dynamic> j) {
    if (j['events'] == null) return Saved._fromV1(j);
    return Saved(
      j['sync'],
      [for (final e in j['events']) Map<String, dynamic>.from(e)],
      {...(j['pending'] as List).cast<String>()},
      j['after'] ?? 0,
    )..auto = j['auto'] ?? true
      ..consent = j['consent'] == true
      ..everSynced = j['everSynced'] == true || j['consent'] == true
      ..legacySync = j['legacySync'] as String?;
  }
  Map<String, dynamic> toJson() => {
    'sync': sync,
    'events': events,
    'pending': [...pending],
    'after': after,
    'auto': auto,
    'consent': consent,
    'everSynced': everSynced,
    if (legacySync != null) 'legacySync': legacySync,
  };

  /// A book saved by version 1 (plain shops/entries/archive): turned into events, all queued.
  factory Saved._fromV1(Map<String, dynamic> j) {
    const at = '0000-00-00 00:00:00.000';
    final ev = <Map<String, dynamic>>[
      {'id': newId(), 'at': at, 't': 'book', 'name': j['name'] ?? ''},
      for (final s in j['shops'] ?? []) {'id': newId(), 'at': at, 't': 'shop', 'shop': s['id'], 'name': s['name']},
    ];
    final old = [for (final a in j['archive'] ?? []) ...a['entries'], ...j['entries'] ?? []];
    for (final x in old) {
      if (x['note'] == creditNote) continue; // replay makes these again
      ev.add({
        'id': newId(),
        'at': '${x['created']}.000',
        't': x['kind'],
        'shop': x['shop'],
        'amount': x['amount'],
        'date': x['date'],
        'note': x['note'] ?? '',
      });
    }
    return Saved(hex(32), ev, {for (final e in ev) e['id']}, 0);
  }
}

/// All books on this phone, keyed by a hash of their PIN.
class Store {
  final SharedPreferences _p;
  final Map<String, dynamic> _db;
  final Map<String, Saved> _books = {};
  Store._(this._p, this._db) {
    final bad = <String, dynamic>{};
    (_db['books'] as Map<String, dynamic>).forEach((k, v) {
      try {
        _books[k] = Saved.fromJson(v);
      } catch (_) {
        bad[k] = v; // unreadable: kept aside untouched instead of stopping the app
      }
    });
    if (bad.isNotEmpty) (_db['broken'] ??= <String, dynamic>{}).addAll(bad);
  }

  static Future<Store> load() async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> db;
    try {
      db = Map<String, dynamic>.from(jsonDecode(p.getString(_dbKey) ?? '{}'));
      if (db['books'] is! Map) db.remove('books');
    } catch (_) {
      final raw = p.getString(_dbKey);
      if (raw != null) await p.setString('${_dbKey}_broken', raw); // keep a copy, never lose it
      db = {};
    }
    db.putIfAbsent('salt', () => hex(32));
    db.putIfAbsent('books', () => <String, dynamic>{});
    return Store._(p, db);
  }

  bool get hasBooks => _books.isNotEmpty;

  String pinKey(String pin) => sha256.convert(utf8.encode('${_db['salt']}:$pin')).toString();

  Future<void> save() {
    _db['books'] = {for (final e in _books.entries) e.key: e.value.toJson()};
    return _p.setString(_dbKey, jsonEncode(_db));
  }

  Saved? saved(String key) => _books[key];
  Book book(String key) => Book.replay(_books[key]!.events);

  /// Records a change in the book (and queues it for upload); returns the new state.
  Future<Book> record(String key, Map<String, dynamic> event) async {
    final s = _books[key]!;
    final e = {'id': newId(), 'at': now(), ...event};
    s.events.add(e);
    s.pending.add(e['id']);
    await save();
    return book(key);
  }

  /// Adds events downloaded from the server; returns whether any were new.
  bool merge(String key, Iterable<Map<String, dynamic>> events) {
    final s = _books[key]!;
    final have = {for (final e in s.events) e['id']};
    final fresh = events.where((e) => have.add(e['id'])).toList();
    s.events.addAll(fresh);
    return fresh.isNotEmpty;
  }

  /// Points this book at another phone's book: everything here is uploaded into it.
  Future<void> join(String key, String code) {
    final s = _books[key]!;
    if (!validSyncCode(code)) throw ArgumentError('Invalid sync code');
    s.sync = code;
    s.after = 0;
    s.pending.addAll([for (final e in s.events) e['id']]);
    return save();
  }

  /// Opens a local book and safely upgrades cached history to a distinct token.
  Future<String?> unlock(String pin) async {
    final key = pinKey(pin);
    final s = _books[key];
    if (s == null) return null;
    if (!validSyncCode(s.sync)) {
      s.legacySync = s.sync;
      s.sync = hex(64);
      s.after = 0;
      s.pending.addAll(s.events.map((e) => e['id'] as String));
      s.consent = false;
      s.everSynced = false;
      await save();
    }
    return key;
  }

  /// A new book belongs to this device until the user opts in to sync.
  Future<String> create(String pin, {String? code}) async {
    final key = pinKey(pin);
    if (_books.containsKey(key)) throw StateError('PIN already in use');
    if (code != null && !validSyncCode(code)) throw ArgumentError('Invalid sync code');
    final ev = code == null ? startEvents() : <Map<String, dynamic>>[];
    _books[key] = Saved(code ?? hex(64), ev, {for (final e in ev) e['id']}, 0)
      ..consent = code != null
      ..everSynced = code != null;
    await save();
    return key;
  }

  Future<void> removeLocal(String key) async {
    _books.remove(key);
    final broken = _db['broken'];
    if (broken is Map) broken.remove(key);
    await save();
  }
}
