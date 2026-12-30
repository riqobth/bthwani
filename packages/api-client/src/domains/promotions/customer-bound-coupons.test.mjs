import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({
 resolve(specifier,context,nextResolve){
  if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
   return nextResolve(specifier+'.ts',context);
  return nextResolve(specifier,context);
 },
});
const {promotionsOperations}=await import('./promotions.ts');
const {ServiceError}=await import('../../service-error.ts');

function fixture(response){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return response;};
 const ops=promotionsOperations({api:{POST:request,DELETE:request},writeHeaders:s=>({'X-Session-Token':s.token}),
  bounded:run=>run(new AbortController().signal)});
 return {ops,calls};
}
test('recipient code is scoped to the authorized Store and validated before use',async()=>{
 const {ops,calls}=fixture({response:{ok:true},data:{code:'a'.repeat(64),expiresAt:'2030-01-01T00:00:00Z'}});
 assert.equal((await ops.issueStoreCouponRecipient({token:'synthetic'},1)).code.length,64);
 assert.equal(calls[0].path,'/me/stores/{id}/coupon-recipient');
 assert.equal(calls[0].options.params.path.id,1);
 assert.equal(calls[0].options.headers['X-Session-Token'],'synthetic');
 await assert.rejects(()=>ops.issueStoreCouponRecipient({token:'synthetic'},0),ServiceError);
});
test('malformed issuance and throttling fail closed; revocation is scoped',async()=>{
 const invalid=fixture({response:{ok:true},data:{code:'bad',expiresAt:'invalid'}});
 await assert.rejects(()=>invalid.ops.issueStoreCouponRecipient({},1),e=>e instanceof ServiceError&&e.status===503);
 const limited=fixture({response:{ok:false,status:429}});
 await assert.rejects(()=>limited.ops.issueStoreCouponRecipient({},1),e=>e.status===429);
 await assert.rejects(()=>limited.ops.revokeStoreCouponRecipient({},1),e=>e.status===429);
 const revoked=fixture({response:{ok:true}});
 await revoked.ops.revokeStoreCouponRecipient({},1);
 assert.equal(revoked.calls[0].path,'/me/stores/{id}/coupon-recipient');
});
