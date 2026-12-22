part of 'store.dart';

const stages = ['تفاوض مع العميل','جاري العمل','متوقف','مكتمل','مرفوض'];
const cashKinds = {'receipt':'دفعة مستلمة','cost':'مصروف مشروع','private':'مصروف شخصي'};

class WorkProject {
  final String id, name, description, date, stage, avatar, time;
  final int price;
  WorkProject(this.id, this.name, this.description, this.date, this.stage, this.avatar, this.price, this.time);
}

class Movement {
  final String id, project, kind, date, note;
  final int amount;
  Movement(this.id, this.project, this.kind, this.date, this.note, this.amount);
}

class Statement {
  int received = 0, costs = 0, personal = 0;
  int get profit => received - costs;
  int get net => profit - personal;
  final entries = <Movement>[];

  Statement(Iterable<Movement> rows) {
    for (final row in rows) {
      entries.add(row);
      switch (row.kind) {
        case 'receipt': received += row.amount;
        case 'cost': costs += row.amount;
        case 'private': personal += row.amount;
      }
    }
  }
}

class WorkLedger {
  final projects = <String,WorkProject>{};
  final _rows = <String,Movement>{};
  final _removed = <String>{};

  Statement report({String? project, String period = ''}) => Statement(
    _rows.values.where((m) => m.date.startsWith(period) &&
      (project == null || project == m.project)));

  void apply(Map<String,dynamic> e) {
    final id = e['id'] as String;
    if (e['t'] == 'project_remove') {
      final target = e['project'] as String;
      if (!_rows.values.any((m) => m.project == target)) projects.remove(target);
      return;
    }
    if (e['t'] == 'cash_remove') {
      final target = e['entry'] as String;
      _removed.add(target);
      _rows.remove(target);
      return;
    }
    final date = e['date'] as String;
    final day = DateTime.tryParse(date);
    if (day == null || ymd(day) != date) return;
    final project = e['project'] as String? ?? '';
    if (e['t'] == 'project') {
      final price = e['price'] as int;
      final name = e['name'] as String;
      if (project.isEmpty || price < 0 || name.trim().isEmpty || !stages.contains(e['stage'])) return;
      projects[project] = WorkProject(project, name, e['description'] as String,
        date, e['stage'] as String, e['avatar'] as String, price, e['time'] as String? ?? '');
      return;
    }
    if (e['t'] == 'cash_edit') {
      final old = _rows[e['entry']];
      final amount = e['amount'] as int;
      if (old != null && amount > 0) {
        _rows[old.id] = Movement(old.id, old.project, old.kind, date,
            e['note'] as String, amount);
      }
      return;
    }
    final kind = e['kind'] as String;
    final amount = e['amount'] as int;
    if (!cashKinds.containsKey(kind) || amount <= 0 || _removed.contains(id)) return;
    if ((kind == 'private') != project.isEmpty) return;
    _rows[id] = Movement(id,project,kind,date,e['note'] as String? ?? '',amount);
  }
}

// Use the movement date, retaining replay order for multiple entries on one day.
List<({PersonalEntry entry, int balance})> personHistory(PersonalAccount person) {
  final ordered = person.entries.indexed.toList()..sort((a,b) {
    final byDate = a.$2.date.compareTo(b.$2.date);
    return byDate == 0 ? a.$1.compareTo(b.$1) : byDate;
  });
  var balance = 0;
  return [for (final pair in ordered) (entry:pair.$2, balance:balance += pair.$2.change)];
}
