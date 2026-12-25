const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {cashConfirmationKey}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/checkout/cash-confirmation.js'));

test('cash confirmation is bound to the account and exact reviewed checkout',()=>{
 const items=[
  {itemId:1,quantity:2,expected:{title:'خبز',unit:'piece',priceMinor:100,currency:'YER'}},
  {itemId:2,quantity:1,expected:{title:'حليب',unit:'bottle',priceMinor:200,currency:'YER'}}
 ];
 const choice={paymentMode:'cash',handoverMethod:'delivery',deliverySource:'bthwani',
  deliveryDestination:{serviceAreaId:7,address:'شارع',recipientName:'أحمد'}};
 const key=(scope='one',store=1,lines=items,selection=choice,total=400)=>cashConfirmationKey(scope,store,lines,selection,total);
 assert.equal(key(),key('one',1,[...items].reverse()));
 assert.notEqual(key(),key('two'));
 assert.notEqual(key(),key('one',2));
 assert.notEqual(key(),key('one',1,[{...items[0],quantity:3},items[1]]));
 assert.notEqual(key(),key('one',1,[{...items[0],expected:{...items[0].expected,priceMinor:101}},items[1]]));
 assert.notEqual(key(),key('one',1,items,{...choice,couponCode:'SAVE'}));
 assert.notEqual(key(),key('one',1,items,{...choice,deliveryDestination:{...choice.deliveryDestination,address:'عنوان آخر'}}));
 assert.notEqual(key(),key('one',1,items,choice,350));
 const mixed={...choice,paymentMode:'mixed',walletMinor:200};
 assert.notEqual(key('one',1,items,mixed),key('one',1,items,{...mixed,walletMinor:201}));
 assert.notEqual(key('one',1,items,mixed),key());
});
