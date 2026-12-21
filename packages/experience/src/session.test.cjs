const {test}=require('node:test');
const assert=require('node:assert/strict');
test('session changes remain local and reset independently',async()=>{
 const {createExperience,updateExperience}=await import('./session.ts');
 const initial=createExperience('home');
 const changed=updateExperience(initial,{type:'quantity',id:1,quantity:2,available:3});
 assert.deepEqual(initial.quantities,{});
 assert.deepEqual(changed.quantities,{1:2});
 assert.equal(updateExperience(changed,{type:'quantity',id:1,quantity:4,available:3}),changed);
 assert.deepEqual(updateExperience(changed,{type:'reset',screen:'home'}),initial);
});
