const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {suggestBudget,budgetPlanTotal,applyBudgetPlan}=require(path.join(root,'apps/customer/src/features/cart/budget-plan.js'));
const {editLine,reviewCart}=require(path.join(root,'apps/customer/src/features/cart/cart.js'));
const offer=(id,priceMinor)=>({id,storeId:7,title:'صنف '+id,unit:'قطعة',priceMinor,currency:'YER',stockQty:10});
test('budget proposals preserve reviewed terms, exact amounts and concurrent edits',()=>{
 const offers=[offer(1,125),offer(2,70),offer(3,0)];
 let cart={};
 for(const item of offers)cart=editLine(cart,item,'3');
 const items=reviewCart(cart,offers).items;
 const proposal=suggestBudget(items,400);
 assert.deepEqual(proposal,{1:'3',2:'0',3:'3'});
 assert.equal(budgetPlanTotal(items,proposal,400),375n);
 assert.equal(budgetPlanTotal(items,{1:'2',2:'2',3:'3'},400),390n);
 for(const invalid of [{1:'3',2:'1',3:'3'},{1:'4',2:'0',3:'3'},{1:'1.5',2:'0',3:'3'},{1:'3',2:'0'}])
  assert.equal(budgetPlanTotal(items,invalid,400),null);
 const next=applyBudgetPlan(cart,items,proposal,400);
 assert.equal(next[1].raw,'3');assert.equal(next[2],undefined);assert.equal(next[3].raw,'3');
 assert.equal(cart[2].raw,'3');
 assert.equal(applyBudgetPlan(editLine(cart,offers[0],'2'),items,proposal,400),null);
 assert.equal(applyBudgetPlan(cart,items,{1:'0',2:'0',3:'0'},400),null);
 assert.equal(suggestBudget(items,-1),null);
});
test('budget proposals use exact minor units at the safe integer boundary',()=>{
 const items=[{itemId:1,quantity:10000,expected:{priceMinor:Number.MAX_SAFE_INTEGER,currency:'YER'}}];
 assert.deepEqual(suggestBudget(items,Number.MAX_SAFE_INTEGER),{1:'1'});
 assert.equal(budgetPlanTotal(items,{1:'2'},Number.MAX_SAFE_INTEGER),null);
});
