// Exercise the native coordinator with a persistent fake device and API.
// No Expo services, location permissions, or network requests are used.
const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');

function device(){
 const storage=new Map(),events=[],revoked=new Set(),sessions=new Map();
 let native=false,task,sequence=0,loseStart=false,offlineClear=false,failRead=false;
 const secure={
  AFTER_FIRST_UNLOCK_THIS_DEVICE_ONLY:1,
  async getItemAsync(k){if(failRead)throw Error('storage');return storage.get(k)??null},
  async setItemAsync(k,v){storage.set(k,v)},
  async deleteItemAsync(k){storage.delete(k)}
 };
 const location={
  Accuracy:{Balanced:1},
  async requestForegroundPermissionsAsync(){return {status:'granted'}},
  async requestBackgroundPermissionsAsync(){return {status:'granted'}},
  async hasStartedLocationUpdatesAsync(){return native},
  async startLocationUpdatesAsync(){events.push('native-start');native=true},
  async stopLocationUpdatesAsync(){events.push('native-stop');native=false}
 };
 const ids={a:7,a2:7,b:8};
 const api={
  async me(s){return {personId:ids[s.token]}},
  async startLiveLocation(s,id,key){
   events.push('start');assert.ok([...storage.values()].some(v=>v.includes(key)));
   if(revoked.has(key))throw Error('revoked');
   sessions.set(id,key);if(loseStart)throw Error('lost');
  },
  async clearLiveLocation(s,id,key){
   events.push('clear:'+s.token);
   if(offlineClear)throw Error('offline');
   revoked.add(key);if(sessions.get(id)===key)sessions.delete(id);
  },
  async writeLiveLocation(){events.push('write')}
 };
 const mocks={
  react:{useSyncExternalStore(){}},'react-native':{Platform:{OS:'android'}},
  expo:{uuid:{v4:()=>`00000000-0000-4000-8000-${String(++sequence).padStart(12,'0')}`}},
  'expo-location':location,'expo-task-manager':{defineTask(_name,fn){task=fn}},
  'expo-secure-store':secure,
  '@bthwani/api-client':{nativeSessionFromToken:t=>ids[t]?{mode:'native',token:t}:null,
   productClient:()=>api,ServiceError:class extends Error{}}
 };
 function load(file){
  const filename=path.join(__dirname,file),mod=new Module(filename,module);
  mod.filename=filename;
  mod.require=id=>id==='./stop-location'?load('stop-location.ts'):mocks[id]??require(id);
  const js=ts.transpileModule(fs.readFileSync(filename,'utf8'),{
   compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}
  }).outputText;
  mod._compile(js,filename);return mod.exports;
 }
 return {storage,events,revoked,sessions,load:()=>load('live-location.native.ts'),
  setLose:v=>{loseStart=v},setOffline:v=>{offlineClear=v},setFailRead:v=>{failRead=v},
  native:()=>native,setNative:v=>{native=v},task:()=>task};
}
function origins(){
 process.env.EXPO_PUBLIC_API_URL='https://synthetic.invalid';
 process.env.EXPO_PUBLIC_IDENTITY_URL='https://identity.invalid';
}
test('a lost start response revokes the persisted session',async()=>{
 origins();const d=device(),client=d.load();d.setLose(true);
 await assert.rejects(client.startTracking(10,'a'));
 assert.deepEqual(d.events,['start','clear:a']);
 assert.equal(d.sessions.size,0);assert.equal(d.storage.size,0);assert.equal(d.native(),false);
});
test('offline stop survives logout and restart and only the original person can recover',async()=>{
 origins();const d=device();let client=d.load();
 await client.startTracking(10,'a');d.setOffline(true);
 await assert.rejects(client.stopTracking(),/location-remote-pending/);
 assert.equal(d.native(),false);
 await client.stopTrackingForLogout();
 assert.ok([...d.storage.values()].every(v=>!v.includes('"token"')));
 client=d.load();d.setOffline(false);const clears=d.events.filter(x=>x.startsWith('clear:')).length;
 await client.reconcileTracking([10],'b');
 assert.equal(d.events.filter(x=>x.startsWith('clear:')).length,clears);
 await client.reconcileTracking([],'a2');
 assert.equal(d.sessions.size,0);assert.equal(d.storage.size,0);
 assert.ok(d.events.includes('clear:a2'));
});
test('restart stops a partially started session before recovery and never uploads it',async()=>{
 origins();const d=device();
 d.storage.set('bthwani.captain.live-location.v1',JSON.stringify({
  orderId:10,sessionId:'00000000-0000-4000-8000-000000000001',token:'a',personId:7,
  api:process.env.EXPO_PUBLIC_API_URL,identity:process.env.EXPO_PUBLIC_IDENTITY_URL,phase:'starting'
 }));
 d.setNative(true);const client=d.load();
 await d.task()({data:{locations:[{timestamp:Date.now(),coords:{latitude:15,longitude:44}}]}});
 await client.reconcileTracking([10],'a2');
 assert.equal(d.native(),false);assert.equal(d.storage.size,0);
 assert.ok(!d.events.includes('write'));assert.ok(d.events.includes('clear:a'));
});
test('changed origins quarantine without credentials and recover only at the original origin',async()=>{
 origins();const d=device();let client=d.load();
 await client.startTracking(10,'a');
 process.env.EXPO_PUBLIC_API_URL='https://other.invalid';client=d.load();
 const clears=d.events.filter(x=>x.startsWith('clear:')).length;
 await client.reconcileTracking([10],'b');
 assert.equal(d.native(),false);
 assert.equal(d.events.filter(x=>x.startsWith('clear:')).length,clears);
 assert.ok([...d.storage.values()].every(v=>!v.includes('"token"')));
 origins();await client.reconcileTracking([],'a2');
 assert.equal(d.storage.size,0);assert.equal(d.sessions.size,0);
});
test('unavailable secure storage stops native collection without discarding recovery',async()=>{
 origins();const d=device(),client=d.load();await client.startTracking(10,'a');
 d.setFailRead(true);await assert.rejects(client.reconcileTracking([10],'a'));
 assert.equal(d.native(),false);assert.equal(d.storage.size,1);
});
test('a shared task ID cannot continue collection after an account switch',async()=>{
 origins();const d=device(),client=d.load();
 await client.startTracking(10,'a');
 await client.reconcileTracking([10],'b');
 assert.equal(d.native(),false);
 assert.equal(d.sessions.size,0);
 assert.equal(d.storage.size,0);
 assert.ok(d.events.includes('clear:a'));
 assert.ok(!d.events.includes('clear:b'));
 await client.startTracking(10,'b');
 assert.equal(d.native(),true);
});
test('a rotated or missing credential stops collection even with the same task',async()=>{
 for(const token of ['a2',undefined]){
  origins();const d=device(),client=d.load();
  await client.startTracking(10,'a');
  d.setOffline(true);
  await client.reconcileTracking([10],token);
  assert.equal(d.native(),false);
  assert.ok([...d.storage.values()].some(v=>v.includes('"stopping"')));
  d.setOffline(false);
  await client.reconcileTracking([],'a2');
  assert.equal(d.storage.size,0);
 }
});
