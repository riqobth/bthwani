import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {variableOfferOperations}=await import('./variable-offers.ts');
test('measured Store search forwards the query and cursor and rejects invalid input',async()=>{
 const calls=[];
 const ops=variableOfferOperations({api:{GET:async(path,options)=>{
  calls.push({path,options});return {response:{ok:true},data:[]};
 }},contexts:new WeakMap(),headers:()=>({}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await ops.publicVariableOffers(2,17,undefined,' تمر '),[]);
 assert.equal(calls[0].path,'/public/stores/{id}/variable-offers');
 assert.deepEqual(calls[0].options.params,{path:{id:2},query:{after:17,q:'تمر'}});
 for(const q of ['', '  ','a\nb','🍞'.repeat(121)])await assert.rejects(()=>ops.publicVariableOffers(2,0,undefined,q));
 assert.equal(calls.length,1);
 await ops.publicVariableOffers(2,0,'04006381333948','bread');
 assert.deepEqual(calls[1].options.params.query,{after:0,gtin:'04006381333948',q:'bread'});
});
