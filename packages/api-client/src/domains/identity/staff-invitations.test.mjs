import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {staffInvitationOperations}=await import('./staff-invitations.ts');
const code='11111111-1111-4111-8111-111111111111';
test('workspace read binds the verified session scope and preserves an empty inbox',async()=>{
 const session={mode:'browser'},contexts=new WeakMap(),scope='a'.repeat(64);
 let header=scope;
 const ops=staffInvitationOperations({contexts,headers:()=>({}),bounded:run=>run(new AbortController().signal),
  api:{GET:async path=>({response:{ok:true,headers:new Headers({'X-Merchant-Context':header})},data:[]})}});
 assert.deepEqual(await ops.storeWorkspaces(session),[]);
 assert.equal(contexts.get(session),scope);
 header='b'.repeat(64);
 await assert.rejects(()=>ops.storeWorkspaces(session));
 assert.equal(contexts.get(session),scope);
});
test('recipient code is obtained through the authenticated command',async()=>{
 const calls=[];
 const ops=staffInvitationOperations({contexts:new WeakMap(),headers:()=>({'X-Session-Token':'test'}),
  bounded:run=>run(new AbortController().signal),api:{POST:async(path,options)=>{
   calls.push({path,options});return {response:{ok:true},data:{code}};
  }}});
 assert.deepEqual(await ops.myStaffInvitationCode({mode:'browser'}),{code});
 assert.equal(calls[0].path,'/me/staff-invitation-code');
});
