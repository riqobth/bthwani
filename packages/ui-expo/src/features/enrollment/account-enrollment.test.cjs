const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {readAccount,enrollmentAction,performEnrollment}=require(path.resolve(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/ui-expo/src/features/enrollment/account-enrollment.js'));
const {ServiceError}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));
const session={mode:'browser'};
const profile={personId:10001,merchantState:'none',captainState:'none',isOperator:false};
function fixture(initial,scoped=true){
 let current=initial;
 const calls=[];
 return {
  calls,context:()=>scoped?'verified-context':undefined,
  me:async s=>{assert.equal(s,session);calls.push('read');if(current instanceof Error)throw current;if(current===null)throw new ServiceError(404);return current},
  registerPerson:async()=>{calls.push('register');current=profile;return current},
  applyMerchant:async()=>{calls.push('merchant');current={...current,merchantState:'pending'};return current},
  applyCaptain:async()=>{calls.push('captain');current={...current,captainState:'pending'};return current},
 };
}
test('only scoped missing profile is enrollment-ready; outage or denial is not absence',async()=>{
 assert.equal(await readAccount(fixture(null),session),null);
 assert.deepEqual(await readAccount(fixture(profile),session),profile);
 for(const api of [fixture(null,false),fixture(profile,false),fixture(new ServiceError(401)),fixture(new ServiceError(403)),fixture(new ServiceError(503))]){
  await assert.rejects(readAccount(api,session),ServiceError);
  assert.deepEqual(api.calls,['read']);
 }
});
test('role enrollment requires an explicit appropriate action',()=>{
 for(const role of ['customer','merchant','captain']){
  assert.equal(enrollmentAction(undefined,role),null);
  assert.equal(enrollmentAction(null,role),'register');
 }
 assert.equal(enrollmentAction(profile,'customer'),null);
 assert.equal(enrollmentAction(profile,'merchant'),'apply');
 assert.equal(enrollmentAction(profile,'captain'),'apply');
 for(const merchantState of ['pending','active','suspended'])assert.equal(enrollmentAction({...profile,merchantState},'merchant'),null);
 for(const captainState of ['pending','active','inactive'])assert.equal(enrollmentAction({...profile,captainState},'captain'),null);
});
test('registration never submits an implicit role application',async()=>{
 for(const role of ['merchant','captain','customer']){
  const api=fixture(null);
  assert.deepEqual(await performEnrollment(api,session,role,'register'),profile);
  assert.deepEqual(api.calls,['read','register','read']);
 }
});
test('each application only affects its intended role and requires durable readback',async()=>{
 for(const role of ['merchant','captain']){
  const api=fixture(profile);
  assert.deepEqual(await performEnrollment(api,session,role,'apply'),{...profile,[role+'State']:'pending'});
  assert.deepEqual(api.calls,['read',role,'read']);
  await performEnrollment(api,session,role,'apply');
  assert.deepEqual(api.calls,['read',role,'read','read']);
 }
});
test('stale action is not converted into a different operation',async()=>{
 for(const [initial,role,action] of [[profile,'merchant','register'],[null,'captain','apply'],[profile,'customer','apply'],[{...profile,merchantState:'suspended'},'merchant','apply'],[{...profile,captainState:'inactive'},'captain','apply']]){
  const api=fixture(initial);
  assert.deepEqual(await performEnrollment(api,session,role,action),initial);
  assert.deepEqual(api.calls,['read']);
 }
});
test('unknown result does not automatically retry or grant role',async()=>{
 const api=fixture(profile);
 api.applyMerchant=async()=>{api.calls.push('merchant');throw new ServiceError(503)};
 await assert.rejects(performEnrollment(api,session,'merchant','apply'),ServiceError);
 assert.deepEqual(api.calls,['read','merchant']);
});
test('mismatched person acknowledgement fails closed',async()=>{
 const api=fixture(profile);
 api.applyCaptain=async()=>({...profile,personId:10002,captainState:'pending'});
 await assert.rejects(performEnrollment(api,session,'captain','apply'),ServiceError);
});
