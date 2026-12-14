const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const out=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {startBoardPolling}=require(path.join(out,'packages/ui-expo/src/features/delivery-board/board-polling.js'));
const {ServiceError}=require(path.join(out,'packages/api-client/src/index.js'));
const session={mode:'browser'};
const active={personId:10001,merchantState:'none',captainState:'active',isOperator:false};
const flush=()=>new Promise(resolve=>setImmediate(resolve));
function deferred(){
 let resolve,reject;
 const promise=new Promise((yes,no)=>{resolve=yes;reject=no});
 return {promise,resolve,reject};
}
function fixture(profile=active){
 const events=[];
 let valid=true;
 const api={context:()=> 'verified-context',me:async s=>{
  assert.equal(s,session);events.push('profile');
  if(profile instanceof Error)throw profile;
  if(profile===null)throw new ServiceError(404);
  return profile;
 }};
 const observer={isCurrent:()=>valid,account:p=>events.push(['account',p]),rows:r=>events.push(['rows',r]),failure:e=>events.push(['failure',e])};
 const load=async(c,s)=>{assert.equal(c,api);assert.equal(s,session);events.push('load');return ['row']};
 return {api,observer,events,load,invalidate:()=>{valid=false}};
}
function start(t,f,role='customer',load=f.load){
 const stop=startBoardPolling(f.api,session,role,load,f.observer);
 t.after(stop);return stop;
}
test('read cycle is sequential and schedules only after completion; stop cancels polling',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 const f=fixture(),pending=deferred();
 let loads=0;
 const stop=start(t,f,'customer',async()=>{loads++;return pending.promise});
 await flush();
 assert.equal(loads,1);
 t.mock.timers.tick(24000);await flush();
 assert.equal(loads,1);
 pending.resolve(['first']);await flush();
 assert.deepEqual(f.events.at(-1),['rows',['first']]);
 t.mock.timers.tick(11999);await flush();assert.equal(loads,1);
 t.mock.timers.tick(1);await flush();assert.equal(loads,2);
 stop();t.mock.timers.tick(24000);await flush();assert.equal(loads,2);
});
test('missing profile and nonactive Captain never load protected board rows',async t=>{
 for(const profile of [null,...['none','pending','inactive'].map(captainState=>({...active,captainState}))]){
  const f=fixture(profile),stop=start(t,f,'captain');
  await flush();assert.deepEqual(f.events,['profile',['account',profile],['rows',null]]);
  stop();
 }
 const f=fixture({...active,captainState:'none'}),stop=start(t,f,'customer');
 await flush();assert.deepEqual(f.events.slice(-2),['load',['rows',['row']]]);
 stop();
});
test('stopped or invalidated profile read cannot publish or load rows',async t=>{
 for(const cancel of ['stop','invalidate']){
  const f=fixture(),pending=deferred();
  f.api.me=()=>pending.promise;
  const stop=start(t,f);
  if(cancel==='stop')stop();else f.invalidate();
  pending.resolve(active);await flush();
  assert.deepEqual(f.events,[]);
 }
});
test('invalidated row completion and late failure never publish',async t=>{
 for(const outcome of ['resolve','reject']){
  const f=fixture(),pending=deferred();
  const stop=start(t,f,'customer',()=>pending.promise);
  await flush();f.invalidate();
  if(outcome==='resolve')pending.resolve(['obsolete']);else pending.reject(new ServiceError(503));
  await flush();
  assert.deepEqual(f.events,['profile',['account',active]]);
  stop();
 }
});
test('denial and outage stop polling without automatic retries',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 for(const status of [401,403,503]){
  const error=new ServiceError(status),f=fixture(error),stop=start(t,f);
  await flush();assert.deepEqual(f.events,['profile',['failure',error]]);
  t.mock.timers.tick(24000);await flush();assert.equal(f.events.length,2);
  stop();
 }
});
