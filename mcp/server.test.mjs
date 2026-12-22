import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { run, tools } from './server.mjs';
import { plan, replay, report } from './book.mjs';

const seed={id:'startd0',t:'shop',at:'0000-00-00 00:00:00.000',shop:'d0',name:'test'};
function setup(){
  const events=[seed];
  const read=()=>replay(events,'2026-10-01');
  function write(section,action,data,id,confirm=true) {
    const change=plan(read(),{section,action,data,id,confirm},'2026-10-01 11:00:'+String(events.length).padStart(2,'0')+'.000');
    events.push(...change.events);
    return change.record;
  }
  return {read,write};
}
test('CRUD across all editable sections, guarded links and reports',()=>{
  const {read,write}=setup();
  const shop=write('shops','create',{name:'دكان'});
  const person=write('people','create',{name:'فلان'});
  const project=write('projects','create',{name:'تطبيق',price:500});
  const cases=[
    ['shop_entries',{shop,kind:'buy',amount:20},{amount:30}],
    ['person_entries',{person,kind:'receive',amount:20},{amount:30}],
    ['cash',{project,kind:'receipt',amount:20},{amount:30}],
    ['cash',{project,kind:'cost',amount:3},{amount:5}],
    ['cash',{kind:'private',amount:2},{amount:4}],
    ['shopping',{name:'رز',done:true},{quantity:2,done:false}],
    ['tasks',{title:'عمل',state:'doing'},{description:'تسليم',state:'done'}]
  ];
  const records=cases.map(([s,data,patch])=>{
    const id=write(s,'create',data);
    for(const k in data) assert.equal(read()[s].get(id)[k],data[k]);
    write(s,'update',patch,id);
    for(const k in patch) assert.equal(read()[s].get(id)[k],patch[k]);
    return [s,id];
  });
  assert.equal(read().shops.get(shop).balance,30);
  assert.equal(read().people.get(person).outstanding,30);
  assert.equal(report(read(),'2026-10').net,21);
  assert.equal(report(read(),'',project).profit,25);
  for(const [s,id] of [['shops',shop],['people',person],['projects',project]]) {
    assert.throws(()=>write(s,'delete',{},id),/linked/);
    write(s,'update',{name:'changed'},id);
    assert.equal(read()[s].get(id).name,'changed');
    records.push([s,id]);
  }
  for(const [s,id] of records) {
    assert.throws(()=>write(s,'delete',{},id,false));
    write(s,'delete',{},id);
    assert(!read()[s].has(id));
  }
});
test('settlement on correction preserves archive and credit',()=>{
  const {read,write}=setup();
  const id=write('shop_entries','create',{shop:'d0',kind:'buy',amount:50});
  write('shop_entries','create',{shop:'d0',kind:'pay',amount:30});
  write('shop_entries','update',{amount:20},id);
  assert.equal(read().archive.size,1);
  assert.equal(read().shops.get('d0').balance,-10);
  assert.throws(()=>write('shop_entries','delete',{},[...read().shop_entries.keys()][0]));
});
test('validation rejects invalid inputs',()=>{
  const {write}=setup();
  for(const data of [{amount:-1},{date:'2026-02-30'},{shop:'missing'},{t:'del'},{amount:1.2}])
    assert.throws(()=>write('shop_entries','create',{amount:10,shop:'d0',kind:'buy',...data}));
  assert.throws(()=>write('archive','create',{}));
});
test('sync pagination, stale revisions, write verification and read-only default',async()=>{
  const events=Array.from({length:1000},(_,i)=>({...seed,id:String(i)}));
  const rpc=async(fn,args)=>{
    if(fn==='debts_push') { events.push(...args.p_events); return true; }
    const page=events.slice(args.p_after,args.p_after+1000);
    return {events:page,seq:args.p_after+page.length};
  };
  const args={section:'tasks',action:'create',revision:1000,data:{title:'task'}};
  assert.equal(tools(false).length,2);
  await assert.rejects(run('book_write',args,rpc,false));
  const saved=await run('book_write',args,rpc,true);
  assert.equal(saved.revision,1001);
  assert.equal((await run('book_read',{section:'tasks'},rpc)).rows[0].id,saved.id);
  await assert.rejects(run('book_write',args,rpc,true),/changed/);
});
test('stdio handshake and discovery',()=>{
  const input=['initialize','notifications/initialized','tools/list','ping'].map((method,i)=>
    JSON.stringify({jsonrpc:'2.0',method,id:i===1?undefined:i})).join('\n')+'\n';
  const r=spawnSync(process.execPath,['mcp/server.mjs'],{input,encoding:'utf8',env:{DEBTS_WRITE:'1'}});
  assert.equal(r.status,0);
  const rows=r.stdout.trim().split('\n').map(x=>JSON.parse(x));
  assert.equal(rows.length,3);
  assert.equal(rows[1].result.tools.length,3);
});