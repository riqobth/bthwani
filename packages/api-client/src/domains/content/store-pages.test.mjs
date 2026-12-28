import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){try{return next(specifier,context)}catch(error){
 if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);throw error;
}}});
const {storePolicyRevisions,parseStorePolicies,parseStorePolicyRevisions}=await import('./store-pages.ts');
const page={storeId:7,kind:'returns',revision:3,status:'published',arabic:'إرجاع',english:'Returns',effectiveAt:'2026-01-01T00:00:00Z'};
test('binds only published Store policies and validates revisions',()=>{
 assert.deepEqual(storePolicyRevisions([page,{...page,kind:'about'}]),{returns:3,warranty:0,privacy:0,terms:0});
 assert.deepEqual(parseStorePolicies([page],7),[page]);
 for(const rows of [[page,page],[{...page,storeId:8}],[{...page,status:'withdrawn',arabic:'',english:''}],[{...page,kind:'about'}]]){
  assert.throws(()=>parseStorePolicies(rows,7));
 }
 const revisions={returns:3,warranty:0,privacy:0,terms:1};
 assert.deepEqual(parseStorePolicyRevisions(revisions),revisions);
 for(const invalid of [null,{}, {...revisions,terms:-1},{...revisions,extra:0},{...revisions,returns:1.1}]){
  assert.throws(()=>parseStorePolicyRevisions(invalid));
 }
});
