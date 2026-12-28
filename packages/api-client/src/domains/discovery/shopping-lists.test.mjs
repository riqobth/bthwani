import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {parseShoppingLists,savedShoppingListOperations}=await import('./shopping-lists.ts');
const id='00000000-0000-4000-8000-000000000001';
const value={revision:'3',lists:[{id,name:'Weekly',items:[{storeId:4,itemId:8,quantity:2}]}]};
test('validates and copies the private list document without accepting extra fields',()=>{
 assert.deepEqual(parseShoppingLists(value),value);
 for(const changed of [
  {...value,revision:'03'},{...value,revision:'9007199254740992'},{...value,owner:1},
  {...value,lists:[...value.lists,...value.lists]},
  {...value,lists:[{...value.lists[0],name:' Weekly'}]},
  {...value,lists:[{...value.lists[0],items:[{storeId:4,itemId:8,quantity:0}]}]},
  {...value,lists:[{...value.lists[0],items:[{storeId:4,itemId:8,quantity:2,price:3}]}]},
  {...value,lists:[{...value.lists[0],items:[...value.lists[0].items,...value.lists[0].items]}]},
 ])assert.throws(()=>parseShoppingLists(changed));
});
test('scopes requests and rejects mismatched write readback',async()=>{
 let response={revision:'4',lists:value.lists},seen;
 const operations=savedShoppingListOperations({
  api:{PUT:async(path,options)=>{seen={path,options};return {response:{ok:true},data:response}}},
  writeHeaders:session=>({'X-Session-Token':session.token}),bounded:run=>run(new AbortController().signal)
 });
 const result=await operations.saveShoppingLists({token:'test'},value);
 assert.equal(result.revision,'4');assert.equal(seen.path,'/me/shopping-lists');
 assert.equal(seen.options.headers['X-Session-Token'],'test');
 response={revision:'5',lists:value.lists};
 await assert.rejects(()=>operations.saveShoppingLists({token:'test'},value));
});
