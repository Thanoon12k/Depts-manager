part of 'store.dart';

enum DayStatus {
  todo('لم تبدأ'), doing('قيد التنفيذ'), done('مكتملة'), missed('فائتة');
  final String label;
  const DayStatus(this.label);
}

class DayTask {
  final String id;
  String title, description, day;
  int rank;
  DayStatus status = DayStatus.todo;

  DayTask(this.id, this.title, this.description, this.day, this.rank);

  // Derive overdue tasks without scheduling background writes on each phone.
  DayStatus statusOn(String date) =>
      day.compareTo(date)<0 && status!=DayStatus.done ? DayStatus.missed : status;
}

void applyDayEvent(Map<String,DayTask> tasks, Map<String,dynamic> e) {
  if(e['t']=='day_order'){
    final ids=e['ids'];
    if(ids is! List) return;
    for(final (i,id) in ids.indexed){
      tasks[id]?.rank=i;
    }
    return;
  }
  final id=e['task'] as String;
  final task=tasks[id];
  switch(e['t']){
    case 'day_add':
      tasks.putIfAbsent(id,()=>DayTask(id,e['title'] as String,
        e['description'] as String,e['day'] as String,tasks.length));
    case 'day_edit':
      if(task==null)return;
      final title=e['title'] as String, description=e['description'] as String;
      task.title=title;
      task.description=description;
    case 'day_state':
      final state=DayStatus.values.where((s)=>s.name==e['state']).firstOrNull;
      if(task==null||state==null)return;
      task.day=e['day'] as String;
      task.status=state;
    case 'day_delete':
      tasks.remove(id);
  }
}
