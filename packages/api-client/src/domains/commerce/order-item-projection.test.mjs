import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {parseOrder}=await import('./commerce-validation.ts');

const order={
 id:10,storeId:20,status:'accepted',currency:'USD',totalMinor:500,revision:'2',
 items:[{itemId:30,title:'Item',unit:'unit',unitPriceMinor:500,quantity:1,lineTotalMinor:500}],
};

test('pending item removal is scoped to active orders and is omitted otherwise',()=>{
 assert.deepEqual(parseOrder(order),order);
 assert.deepEqual(parseOrder({...order,itemRemovalPending:true}),{...order,itemRemovalPending:true});
 for(const value of [false,null,'true']){
  assert.throws(()=>parseOrder({...order,itemRemovalPending:value}),{status:503});
 }
 assert.throws(()=>parseOrder({...order,status:'completed',itemRemovalPending:true}),{status:503});
});
