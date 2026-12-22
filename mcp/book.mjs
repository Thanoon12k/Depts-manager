import { randomBytes } from 'node:crypto';

const id = () => randomBytes(8).toString('hex');
export const stamp = () => new Date(Date.now()+3*3600000).toISOString().slice(0,23).replace('T',' ');
export const stages = ['تفاوض مع العميل','جاري العمل','متوقف','مكتمل','مرفوض'];
export const states = ['todo','doing','done','missed'];
export const writable = ['shops','shop_entries','people','person_entries','tasks','projects','cash','shopping'];
export const sections = [...writable,'archive','accounts'];
export class InputError extends Error {}
export function check(ok, message='Invalid arguments') {
  if (!ok) throw new InputError(message);
}
const sum = (rows, fn) => rows.reduce((total,x)=>total+fn(x),0);
const net = rows => sum(rows,x=>['buy','receive'].includes(x.kind)?x.amount:-x.amount);
const order = (a,b) => a.at===b.at ? (a.id<b.id?-1:1) : (a.at<b.at?-1:1);

// Mirror Book.replay, including settlement, credit carry and guarded parent deletes.
export function replay(events, today=stamp().slice(0,10)) {
  const db = Object.fromEntries(sections.map(k=>[k,new Map()]));
  const {shops,shop_entries: buys,people,person_entries: debts,tasks,projects,cash,shopping,archive}=db;
  const names=new Map(), removed=new Set();
  const related=(map,key,value)=>[...map.values()].filter(x=>x[key]===value);
  function settle(e) {
    const rows=related(buys,'shop',e.shop);
    const balance=net(rows);
    if(balance>0 || !rows.some(x=>x.kind==='buy')) return;
    const closed=e.at.slice(0,10);
    const key='a'+e.id;
    archive.set(key,{id:key,shop:e.shop,name:names.get(e.shop),closed,entries:rows,
      bought:sum(rows,x=>x.kind==='buy'?x.amount:0),paid:sum(rows,x=>x.kind==='pay'?x.amount:0)});
    for(const row of rows) buys.delete(row.id);
    if(balance<0) buys.set('c'+e.id,{id:'c'+e.id,shop:e.shop,kind:'pay',date:closed,
      amount:-balance,note:'رصيد زايد من الحساب السابق',credit:true});
  }
  for(const e of [...events].sort(order)) {
    const {id,t,name,shop,person,task,project,item,amount,date,note='',kind,description,title,day}=e;
    const entry={id,amount,date,note};
    switch(t) {
      case 'shop': names.set(shop,name); shops.set(shop,{id:shop,name}); break;
      case 'unshop': if(!related(buys,'shop',shop).length) shops.delete(shop); break;
      case 'buy': case 'pay':
        if(!shops.has(shop)) shops.set(shop,{id:shop,name:names.get(shop)??'؟'});
        buys.set(id,{...entry,shop,kind:t});
        if(t==='pay') settle(e);
        break;
      case 'del': buys.delete(e.entry); break;
      case 'person': people.set(person,{id:person,name}); break;
      case 'unperson': if(!related(debts,'person',person).length) people.delete(person); break;
      case 'receive': case 'give':
        if(!people.has(person)) people.set(person,{id:person,name:'حساب خاص'});
        debts.set(id,{...entry,person,kind:t}); break;
      case 'personal_del': if(debts.get(e.entry)?.person===person) debts.delete(e.entry); break;
      case 'day_add': tasks.set(task,{id:task,title,description,day,state:'todo',rank:tasks.size}); break;
      case 'day_edit': if(tasks.has(task)) Object.assign(tasks.get(task),{title,description}); break;
      case 'day_state': if(tasks.has(task)) Object.assign(tasks.get(task),{day,state:e.state}); break;
      case 'day_order': e.ids.forEach((k,rank)=>{if(tasks.has(k)) tasks.get(k).rank=rank}); break;
      case 'day_delete': tasks.delete(task); break;
      case 'project': projects.set(project,{id:project,name,date,description,price:e.price,
        time:e.time??'',avatar:e.avatar,stage:e.stage}); break;
      case 'project_remove': if(!related(cash,'project',project).length) projects.delete(project); break;
      case 'cash': if(!removed.has(id)) cash.set(id,{...entry,project:project??'',kind}); break;
      case 'cash_remove': removed.add(e.entry); cash.delete(e.entry); break;
      case 'shop_edit': case 'personal_edit': case 'cash_edit': {
        const row=(t==='shop_edit'?buys:t==='personal_edit'?debts:cash).get(e.entry);
        if(row && row.shop===shop && row.person===person) {
          Object.assign(row,{amount,date,note});
          if(t==='shop_edit') settle(e);
        }
        break;
      }
      case 'shopping_add': shopping.set(item,{id:item,name,note,quantity:e.quantity??1,
        month:e.month,position:e.position??0,done:false}); break;
      case 'shopping_edit': case 'shopping_done':
        if(shopping.has(item)) for(const k of ['name','note','quantity','done'])
          if(e[k]!=null) shopping.get(item)[k]=e[k];
        break;
      case 'shopping_order': e.items.forEach((k,position)=>{
        if(shopping.get(k)?.month===e.month) shopping.get(k).position=position;
      }); break;
      case 'shopping_delete': shopping.delete(item); break;
    }
  }
  for(const x of tasks.values()) x.effectiveState=x.day<today&&x.state!=='done'?'missed':x.state;
  for(const x of shops.values()) x.balance=net(related(buys,'shop',x.id));
  for(const x of people.values()) x.outstanding=net(related(debts,'person',x.id));
  db.accounts.set('total',{id:'total',shopDebt:sum([...shops.values()],x=>Math.max(x.balance,0)),
    shopCredit:sum([...shops.values()],x=>Math.max(-x.balance,0)),
    personalDebt:sum([...people.values()],x=>Math.max(x.outstanding,0)),
    personalCredit:sum([...people.values()],x=>Math.max(-x.outstanding,0))});
  return db;
}

export function report(db,period='',project) {
  check(typeof period==='string' && /^(?:\d{4}(?:-\d\d(?:-\d\d)?)?)?$/.test(period));
  check(project===undefined || db.projects.has(project),'Unknown project');
  const rows=[...db.cash.values()].filter(x=>x.date.startsWith(period)&&(!project||x.project===project));
  const total=k=>sum(rows,x=>x.kind===k?x.amount:0);
  const received=total('receipt'), costs=total('cost'), personal=total('private');
  return {received,costs,personal,profit:received-costs,net:received-costs-personal};
}

const keys={
  shops:'name',people:'name',shop_entries:'shop kind amount date note',
  person_entries:'person kind amount date note',tasks:'title description day state',
  projects:'name description price stage avatar date time',cash:'project kind amount date note',
  shopping:'name note quantity month done'
};
export const fields=keys;
const parent={shops:'shop',people:'person',tasks:'task',projects:'project',shopping:'item'};
const deletes={shops:'unshop',people:'unperson',tasks:'day_delete',projects:'project_remove',
  shopping:'shopping_delete',shop_entries:'del',person_entries:'personal_del',cash:'cash_remove'};
const validDate=s=>typeof s==='string' && /^[1-9]\d{3}-\d\d-\d\d$/.test(s) &&
  Number.isFinite(Date.parse(s)) && new Date(s).toISOString().startsWith(s);
const money=n=>Number.isInteger(n)&&n>0&&n<1e10;
export function plan(db,{section:s,action,id:target,data={},confirm},at=stamp()) {
  check(writable.includes(s)&&['create','update','delete'].includes(action));
  const create=action==='create', old=db[s].get(target);
  check(create?target===undefined:!!old,'Check record ID');
  check(!old?.credit,'Carried credit is read-only');
  const key=parent[s], record=create?id():target;
  const link=key?{[key]:record}:{entry:record};
  const out=[];
  function emit(t,body) {
    out.push({id:!key&&create?record:id(),at,t,...body});
  }
  check(data && typeof data==='object' && !Array.isArray(data));
  const changed=Object.keys(data);
  if(action==='delete') {
    check(confirm===true&&!changed.length,'Ask the user before deleting and pass confirm=true');
    for(const [group,child,field] of [['shops','shop_entries','shop'],['people','person_entries','person'],['projects','cash','project']])
      if(s===group) check(![...db[child].values()].some(x=>x[field]===record),'Remove linked entries first');
    emit(deletes[s],s==='person_entries'?{...link,person:old.person}:link);
  } else {
    check(changed.length>0,'Supply data');
    for(const k of changed) {
      check(keys[s].split(' ').includes(k)&&(create||!['shop','person','project','kind','month'].includes(k)),'Unknown or fixed field: '+k);
      if(!['amount','quantity','price','done'].includes(k))
        check(typeof data[k]==='string' && data[k].length<=2000,'Invalid '+k);
    }
    const today=at.slice(0,10);
    const x={date:today,day:today,month:today.slice(0,7),description:'',note:'',quantity:1,done:false,
      state:'todo',avatar:'💻',stage:stages[1],time:at.slice(11,16),project:'',...old,...data};
    const {name,title,description,day,state,quantity,done,month,amount,date,note,kind,project,price,avatar,stage,time}=x;
    if(key) check((s==='tasks'?title:name)?.trim(),'Provide a title or name');
    check(validDate(date)&&validDate(day)&&validDate(month+'-01'),'Invalid date');
    if(s==='shops'||s==='people') emit(key,{...link,name});
    if(s==='projects') {
      check((money(price)||price===0)&&stages.includes(stage)&&(!time||/^([01]\d|2[0-3]):[0-5]\d$/.test(time)),'Check price, stage and time');
      emit('project',{...link,name,description,price,date,time,stage,avatar});
    }
    if(s==='tasks') {
      check(states.includes(state),'Invalid state');
      if(create||'title' in data||'description' in data) emit(create?'day_add':'day_edit',{...link,title,description,day});
      if(create?state!=='todo':('day' in data||'state' in data)) emit('day_state',{...link,state,day});
    }
    if(s==='shopping') {
      check(money(quantity)&&typeof done==='boolean','Check quantity and done');
      if(create||changed.some(k=>k!=='done')) emit(create?'shopping_add':'shopping_edit',
        {...link,name,note,quantity,month,position:db.shopping.size});
      if(create?done:'done' in data) emit('shopping_done',{...link,done});
    }
    if(!key) {
      check(money(amount),'Amount must be positive integer IQD');
      const row={amount,date,note};
      if(s==='cash') {
        check(kind==='private'?project==='':(['receipt','cost'].includes(kind)&&db.projects.has(project)),'Check cash kind and project');
        if(create) emit('cash',{...row,project,kind});
        else emit('cash_edit',{...link,...row});
      } else {
        const shop=s==='shop_entries', field=shop?'shop':'person';
        check((shop?db.shops:db.people).has(x[field])&&(shop?['buy','pay']:['receive','give']).includes(kind),'Check parent and kind');
        emit(create?kind:shop?'shop_edit':'personal_edit',{...row,[field]:x[field],...create?{}:link});
      }
    }
  }
  // Same timestamp: force add before its optional state event in Dart replay order.
  if(out.length===2 && out[0].id>out[1].id) [out[0].id,out[1].id]=[out[1].id,out[0].id];
  return {record,events:out};
}