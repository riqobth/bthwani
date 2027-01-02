import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){try{return next(specifier,context)}catch(error){if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);throw error}}});
const {storeOwnershipTransferOperations,validStoreOwnershipTransferInput}=await import('./store-ownership-transfer.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'operator-session'};
const snapshot=JSON.stringify({orders:[],cashCustody:[],unpaidInvoices:[]});
const command={requestId:'00000000-0000-4000-8000-000000000001',revision:'3',fromMerchantId:10,toMerchantId:20,operatorConfirmed:true,obligationsSnapshot:snapshot,reason:'تغيير المالك بطلب الطرفين'};
const receipt={requestId:command.requestId,storeId:7,fromMerchantId:10,toMerchantId:20,revision:'4',actorPersonId:30,recordedAt:'2027-01-02T00:00:00Z',reason:command.reason,operatorConfirmed:true,obligationsSnapshot:snapshot,fromVerificationRef:null,fromConsentRef:null,toVerificationRef:null,toConsentRef:null,obligationsReviewRef:null};
function fixture(data=receipt,status=200){
 const calls=[];const context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{calls.push({method,path,options});return {data,response:{ok:status===200,status}}};
 return {calls,operations:storeOwnershipTransferOperations({...context,api:{GET:call('GET'),POST:call('POST')}})};
}
test('direct ownership transfer uses one operator write with explicit confirmation and current obligations',async()=>{
 assert.equal(validStoreOwnershipTransferInput(command),true);
 const {operations,calls}=fixture();
 assert.deepEqual(await operations.transferStoreOwnership(session,7,command),receipt);
 assert.equal(calls.length,1);assert.equal(calls[0].method,'POST');
 assert.equal(calls[0].path,'/operator/stores/{storeId}/ownership-transfer');
 assert.deepEqual(calls[0].options.params,{path:{storeId:7}});
 assert.deepEqual(calls[0].options.headers,{'X-Session-Token':session.token});
 assert.deepEqual(calls[0].options.body,command);
});
test('direct transfer rejects missing attestation, stale snapshot shapes, extra fields and invalid owners before sending',async()=>{
 const {operations,calls}=fixture();
 for(const input of [{...command,operatorConfirmed:false},{...command,obligationsSnapshot:'{}'},{...command,toMerchantId:10},{...command,extra:true},{...command,reason:''}]){
  assert.equal(validStoreOwnershipTransferInput(input),false);
  await assert.rejects(operations.transferStoreOwnership(session,7,input),{status:400});
 }
 assert.equal(calls.length,0);
});
test('old immutable receipts remain readable while the new direct receipt is validated',async()=>{
 const old={...receipt,operatorConfirmed:null,obligationsSnapshot:null,fromVerificationRef:'00000000-0000-4000-8000-000000000002',fromConsentRef:'00000000-0000-4000-8000-000000000003',toVerificationRef:'00000000-0000-4000-8000-000000000004',toConsentRef:'00000000-0000-4000-8000-000000000005',obligationsReviewRef:'00000000-0000-4000-8000-000000000006'};
 assert.deepEqual(await fixture(old).operations.storeOwnershipTransferReceipt(session,7,old.requestId),old);
 for(const status of [401,403,404,409,503]) await assert.rejects(fixture(undefined,status).operations.transferStoreOwnership(session,7,command),{status});
});
