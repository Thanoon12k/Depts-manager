import 'package:debts_book/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Cash is recognized on each movement date, independent of people and edits', () {
    final events = <Map<String,dynamic>>[];
    void add(String type, Map<String,dynamic> data) {
      events.add({'t':type,'id':'e${events.length}','at':'2026-01-01 12:00:0${events.length}.000',...data});
    }
    final project = {'project':'a','name':'إنجاز','price':800000,'stage':stages.first,
      'avatar':'📱','date':'2026-01-01','description':''};
    add('project',project);
    add('cash',{'project':'a','kind':'receipt','amount':200000,'date':'2026-01-02'});
    add('cash',{'project':'a','kind':'receipt','amount':300000,'date':'2026-02-03'});
    add('cash',{'project':'a','kind':'cost','amount':80000,'date':'2026-02-03'});
    add('cash',{'kind':'private','amount':25000,'date':'2026-02-04'});
    add('project',{...project,'stage':stages.last});
    add('receive',{'person':'a','amount':12000,'date':'2026-01-02'});
    final book=Book.replay(events.reversed);
    final work=book.work;
    expect(book.people['a']!.outstanding,12000);
    expect(work.projects['a']!.price-work.report(project:'a').received,300000);
    expect(work.report(period:'2026-02-03').net,220000);
    expect(work.report(period:'2026-02').net,195000);
    expect(work.report(period:'2026').net,395000);
    expect(work.report(project:'a').net,420000);
    add('cash_remove',{'entry':'e3'});
    expect(Book.replay(events).work.report().net,475000);
  });

  test('History sorts by date and preserves same-day order',(){
    final p=PersonalAccount()..entries.addAll([
      PersonalEntry(5,'2026-03-02',''),PersonalEntry(-12,'2026-03-01',''),PersonalEntry(8,'2026-03-02','')]);
    expect(personHistory(p).map((h)=>h.balance),[-12,-7,1]);
  });
}