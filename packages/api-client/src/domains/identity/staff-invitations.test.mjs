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
const id='11111111-1111-4111-8111-111111111111', token='A'.repeat(43);
const date='2027-01-01T00:00:00Z';
const invitation={id,storeId:1,personId:null,role:'manager',status:'pending',revision:1,
 issuedAt:date,invitationExpiresAt:date,accessSeconds:3600,accessExpiresAt:null,policyVersion:1};
test('workspace read binds the verified session scope',async()=>{
 const session={mode:'browser'},contexts=new WeakMap(),scope='a'.repeat(64);
 let header=scope;
 const ops=staffInvitationOperations({contexts,headers:()=>({}),bounded:run=>run(new AbortController().signal),
  api:{GET:async()=>({response:{ok:true,headers:new Headers({'X-Merchant-Context':header})},data:[]})}});
 assert.deepEqual(await ops.storeWorkspaces(session),[]);
 header='b'.repeat(64);
 await assert.rejects(()=>ops.storeWorkspaces(session));
 assert.equal(contexts.get(session),scope);
});
test('issue, preview and claim keep the secret in request bodies',async()=>{
 const calls=[];
 const ops=staffInvitationOperations({contexts:new WeakMap(),headers:()=>({}),bounded:run=>run(new AbortController().signal),
  api:{POST:async(path,options)=>{
   calls.push({path,options});
   const data=path.endsWith('/preview')?{id,storeId:1,storeName:'Store',role:'manager',invitationExpiresAt:date,accessSeconds:3600,revision:1}
    :path.endsWith('/claim')?{...invitation,personId:2,status:'accepted',revision:2}:{invitation,token};
   return {response:{ok:true},data};
  }}});
 const session={mode:'browser'};
 assert.equal((await ops.inviteStoreStaff(session,1,{requestId:id,role:'manager',invitationSeconds:600,accessSeconds:3600})).token,token);
 assert.equal((await ops.previewStoreInvitation(session,token)).storeName,'Store');
 assert.equal((await ops.claimStoreInvitation(session,{requestId:id,token,expectedRevision:1,accept:true})).status,'accepted');
 assert.ok(calls.every(c=>!c.path.includes(token)));
 await assert.rejects(()=>ops.previewStoreInvitation(session,'invalid'));
 assert.equal(calls.length,3);
});
