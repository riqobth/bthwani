import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {reviewPreparationNotes,updatePreparationNote,validPreparationNote}=await import('./preparation-notes.ts');
const items=[{itemId:1,quantity:2,expected:{title:'Rice',unit:'bag',priceMinor:100,currency:'YER'}},{itemId:2,quantity:1,expected:{title:'Bread',unit:'piece',priceMinor:50,currency:'YER'}}];
test('preparation notes are optional, trimmed and scoped to the account and Store',()=>{
 const draft=updatePreparationNote(undefined,'account:store',1,'  without salt  ','v1');
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v1']]),draft,'account:store'),{blocked:[],items:[{...items[0],preparationNote:{text:'without salt',identityVersion:'v1'}},items[1]]});
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v1']]),draft,'other:store'),{blocked:[],items});
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v1']]),draft,'account:other'),{blocked:[],items});
});
test('revocation and identity changes require an explicit review',()=>{
 const draft=updatePreparationNote(undefined,'owner',1,'no salt','v1');
 assert.deepEqual(reviewPreparationNotes(items,new Map(),draft,'owner'),{blocked:[1],items});
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v2']]),draft,'owner'),{blocked:[1],items});
 const edited=updatePreparationNote(draft,'owner',1,'no sugar','v2');
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v2']]),edited,'owner').blocked,[1]);
 const confirmed=updatePreparationNote(edited,'owner',1,'no sugar','v2',true);
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v2']]),confirmed,'owner').blocked,[]);
 const invalid=updatePreparationNote(draft,'owner',2,'x'.repeat(301),'v2');
 assert.deepEqual(reviewPreparationNotes(items,new Map([[1,'v1'],[2,'v2']]),invalid,'owner').blocked,[2]);
 assert.equal(validPreparationNote('🍞'.repeat(300)),true);
 assert.equal(validPreparationNote('🍞'.repeat(301)),false);
 assert.equal(validPreparationNote('line\nbreak'),false);
});
