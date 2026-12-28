import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {matchesBudgetOffers}=await import('./budget-plan.ts');
const items=[{itemId:7,quantity:2,expected:{title:'Rice',unit:'bag',priceMinor:100,currency:'YER'}}];
const preview={currency:'YER',items:[{itemId:7,quantity:2,title:'Rice',unit:'bag',priceMinor:100}]};

test('budget offers must match the reviewed basket before applying',()=>{
 assert.equal(matchesBudgetOffers(items,preview),true);
 for(const changed of [
  {...preview,currency:'USD'},
  {...preview,items:[]},
  ...['itemId','quantity','title','unit','priceMinor'].map(key=>({
   ...preview,items:[{...preview.items[0],[key]:key==='title'||key==='unit'?'changed':99}]
  }))
 ])assert.equal(matchesBudgetOffers(items,changed),false);
});
