const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const out=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {startBoardPolling,partialBoardRead}=require(path.join(out,'packages/ui-expo/src/features/delivery-board/board-polling.js'));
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
 const observer={isCurrent:()=>valid,account:p=>events.push(['account',p]),rows:r=>events.push(['rows',r]),failure:(e,retrying)=>events.push(['failure',e,retrying]),recovered:()=>events.push('recovered')};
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
test('denial and nontransient errors stop polling without retries',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 for(const error of [new ServiceError(401),new ServiceError(403),new ServiceError(400),new Error('invalid data')]){
  const f=fixture(error),stop=start(t,f);
  await flush();assert.deepEqual(f.events,['profile',['failure',error,false]]);
  t.mock.timers.tick(120000);await flush();assert.equal(f.events.length,2);
  stop();
 }
});
test('transient read outage backs off, rechecks identity, recovers and resets interval',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 const f=fixture(),errors=[new ServiceError(503),new TypeError('network'),new ServiceError(502),new ServiceError(504),new ServiceError(503)];
 let attempts=0;
 const stop=start(t,f,'customer',async()=>{
  attempts++;
  if(errors.length)throw errors.shift();
  return ['restored'];
 });
 await flush();
 assert.equal(attempts,1);
 assert.equal(f.events.at(-1)[0],'failure');
 assert.equal(f.events.at(-1)[2],true);
 for(const [index,delay] of [12000,24000,48000,60000,60000].entries()){
  t.mock.timers.tick(delay-1);await flush();assert.equal(attempts,index+1);
  t.mock.timers.tick(1);await flush();assert.equal(attempts,index+2);
 }
 assert.deepEqual(f.events.slice(-2),[['rows',['restored']],'recovered']);
 assert.equal(f.events.filter(e=>e==='profile').length,6);
 t.mock.timers.tick(11999);await flush();assert.equal(attempts,6);
 t.mock.timers.tick(1);await flush();assert.equal(attempts,7);
 assert.equal(f.events.filter(e=>e==='recovered').length,1);
 stop();
});
test('a failed full board read hides previous rows until the account and data are revalidated',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 for(const role of ['captain','customer'])for(const boundary of ['account','tasks']){
  const f=fixture(),error=new ServiceError(503);
  let accountReads=0,taskReads=0;
  const readProfile=f.api.me;
  f.api.me=async s=>{
   if(++accountReads===2&&boundary==='account')throw error;
   return readProfile(s);
  };
  const stop=start(t,f,role,async()=>{
   if(++taskReads===2&&boundary==='tasks')throw error;
   return [accountReads===1?'old mission':'current mission'];
  });
  await flush();
  assert.deepEqual(f.events.at(-1),['rows',['old mission']]);
  t.mock.timers.tick(12000);await flush();
  assert.deepEqual(f.events.slice(-2),[['rows',null],['failure',error,true]]);
  t.mock.timers.tick(12000);await flush();
  assert.deepEqual(f.events.slice(-2),[['rows',['current mission']],'recovered']);
  assert.equal(accountReads,3);
  stop();
 }
});
test('partial reads publish available rows and retry before recovery',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 const f=fixture(),error=new ServiceError(503);let calls=0;
 start(t,f,'customer',async()=>++calls===1?partialBoardRead(['orders'],error):['orders','wallet']);
 await flush();assert.deepEqual(f.events.slice(-2),[['rows',['orders']],['failure',error,true]]);
 t.mock.timers.tick(12000);await flush();
 assert.deepEqual(f.events.slice(-2),[['rows',['orders','wallet']],'recovered']);
});
test('a partial Captain read cannot publish a mission',async t=>{
 const f=fixture(),error=new ServiceError(503);
 start(t,f,'captain',async()=>partialBoardRead(['unverified mission'],error));
 await flush();assert.deepEqual(f.events.slice(-2),[['rows',null],['failure',error,true]]);
});
test('retry cannot outlive an invalidated scope or stopped cycle',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 for(const cancel of ['stop','invalidate']){
  const f=fixture(new ServiceError(503)),stop=start(t,f);
  await flush();assert.equal(f.events.length,3);
  if(cancel==='stop')stop();else f.invalidate();
  t.mock.timers.tick(120000);await flush();assert.equal(f.events.length,3);
  stop();
 }
});
test('a denial after a transient error terminates recovery without publishing rows',async t=>{
 t.mock.timers.enable({apis:['setTimeout']});
 const f=fixture(),unavailable=new ServiceError(503),denied=new ServiceError(403);
 let calls=0;
 f.api.me=async()=>{throw ++calls===1?unavailable:denied};
 start(t,f);
 await flush();assert.deepEqual(f.events,[['rows',null],['failure',unavailable,true]]);
 t.mock.timers.tick(12000);await flush();assert.deepEqual(f.events,[['rows',null],['failure',unavailable,true],['failure',denied,false]]);
 t.mock.timers.tick(120000);await flush();assert.equal(calls,2);
});
