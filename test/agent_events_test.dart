import 'package:debts_book/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('agent corrections replay with stable IDs and guarded project removal', () {
    final events = <Map<String, dynamic>>[];
    void add(String t, Map<String, dynamic> fields) {
      events.add({'t': t, 'id': 'e${events.length}',
        'at': '2026-01-01 10:00:${two(events.length)}.000', ...fields});
    }
    const row = {'date': '2026-01-01', 'amount': 30, 'note': ''};
    final edit = {...row, 'amount': 20};
    add('buy', {...row, 'shop': 's'});
    add('receive', {...row, 'person': 'p'});
    add('project', {'project': 'a', 'name': 'A', 'description': '',
      'stage': stages.first, 'avatar': 'A', 'date': '2026-01-01', 'price': 100});
    add('cash', {...row, 'project': 'a', 'kind': 'receipt'});
    add('shop_edit', {...edit, 'shop': 's', 'entry': 'e0'});
    add('personal_edit', {...edit, 'person': 'p', 'entry': 'e1'});
    add('cash_edit', {...edit, 'entry': 'e3'});
    add('project_remove', {'project': 'a'});
    final book = Book.replay(events);
    expect(book.shopBalance('s'), 20);
    expect(book.people['p']!.outstanding, 20);
    expect(book.work.report().received, 20);
    expect(book.work.projects.containsKey('a'), isTrue);
    add('cash_remove', {'entry': 'e3'});
    add('project_remove', {'project': 'a'});
    add('pay', {...row, 'shop': 's'});
    final after = Book.replay(events);
    expect(after.work.projects, isEmpty);
    expect(after.archive.single.bought, 20);
    expect(after.shopBalance('s'), -10);
  });
}