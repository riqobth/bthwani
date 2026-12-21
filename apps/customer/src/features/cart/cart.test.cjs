const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {addBundleToCart,editLine,removeLine,retireReviewedCart,reviewLine,reviewCart,shortageAtLocation,draftQuantity,adoptDraftOwner,visibleDrafts,updateDraft}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/cart/cart.js'));
const pack={id:1,storeId:7,title:'Pack',unit:'عبوة 250 غ',priceMinor:300,currency:'YER',stockQty:8};
test('recovering an older checkout retires only its exact basket',()=>{
 const cart=editLine({},pack,'٣');
 const items=reviewCart(cart,[pack]).items;
 assert.deepEqual(retireReviewedCart(cart,items),{});
 for(const changed of [editLine(cart,pack,'4'),editLine(cart,pack,'invalid'),
  editLine(cart,{...pack,id:2},'1'),reviewLine(cart,{...pack,priceMinor:301})]){
  assert.equal(retireReviewedCart(changed,items),changed);
 }
});
test('exact customer quantity input retains invalid text and accepts Arabic counts',()=>{
 for(const raw of ['', '1.5','1e2','9','-1','10001','9007199254740992']){
  const draft=editLine({},pack,raw);
  assert.equal(draft[1].raw,raw);
  assert.equal(reviewCart(draft,[pack]).valid,false);
  assert.equal(reviewCart(draft,[pack]).total,null);
 }
 const draft=editLine({},pack,'٣');
 assert.equal(draftQuantity(draft[1]),3);
 assert.deepEqual(reviewCart(draft,[pack]).items,[{itemId:1,quantity:3,expected:{title:'Pack',unit:'عبوة 250 غ',priceMinor:300,currency:'YER'}}]);
 assert.equal(reviewCart(draft,[pack]).total,900);
 assert.deepEqual(editLine(draft,pack,'٠'),{});
});
test('changed title, unit, price or currency cannot silently replace reviewed values',()=>{
 const draft=editLine({},pack,'3');
 for(const changed of [{title:'New pack'},{unit:'عبوة 500 غ'},{priceMinor:301},{currency:'USD'}]){
  const current={...pack,...changed};
  assert.equal(reviewCart(draft,[current]).errors[1],'changed');
  assert.equal(reviewCart(editLine(draft,current,'4'),[current]).valid,false);
  assert.equal(reviewCart(reviewLine(draft,current),[current]).valid,true);
 }
 assert.equal(reviewCart(draft,[]).errors[1],'missing');
 assert.equal(reviewCart(draft,[{...pack,stockQty:2}]).errors[1],'quantity');
 assert.deepEqual(removeLine(draft,1),{});
});
test('mixed currencies, unsafe totals and too many lines are refused; zero-priced order remains valid',()=>{
 const other={...pack,id:2,currency:'USD'};
 const draft=editLine(editLine({},pack,'3'),other,'1');
 assert.equal(reviewCart(draft,[pack,other]).mixed,true);
 assert.equal(reviewCart(draft,[pack,other]).valid,false);
 const high={...pack,priceMinor:Number.MAX_SAFE_INTEGER};
 assert.equal(reviewCart(editLine({},high,'2'),[high]).overflow,true);
 assert.equal(reviewCart(editLine({},high,'1'),[high]).total,Number.MAX_SAFE_INTEGER);
 const free={...pack,priceMinor:0};
 assert.equal(reviewCart(editLine({},free,'3'),[free]).total,0);
 const offers=Array.from({length:51},(_,n)=>({...pack,id:n+1}));
 const many=offers.reduce((a,o)=>editLine(a,o,'1'),{});
 assert.equal(reviewCart(many,offers).tooMany,true);
 assert.equal(reviewCart(many,offers).valid,false);
});

test('draft owner survives temporary unavailability without exposing or reassigning a private draft',()=>{
 let d={owner:'verified-account-a',stores:{}};
 d=updateDraft(d,'verified-account-a',7,c=>editLine(c,pack,'٣'));
 assert.deepEqual(visibleDrafts(d,'verified-account-a',false),{});
 assert.deepEqual(visibleDrafts(d,'verified-account-b',true),{});
 assert.equal(adoptDraftOwner(d,'verified-account-a'),d);
 assert.equal(visibleDrafts(d,'verified-account-a',true)[7][1].raw,'٣');
 assert.equal(updateDraft(d,'verified-account-b',7,()=>({})),d);
 const switched=adoptDraftOwner(d,'verified-account-b');
 assert.deepEqual(switched.stores,{});
 assert.deepEqual(adoptDraftOwner(d,undefined).stores,{});
 assert.equal(updateDraft(switched,'verified-account-a',7,c=>editLine(c,pack,'4')),switched);
});

test('line amounts use reviewed offer IDs even when labels match and one price is zero',()=>{
 const free={...pack,id:2,priceMinor:0};
 const cart=editLine(editLine({},pack,'٣'),free,'١');
 const review=reviewCart(cart,[free,pack]);
 assert.deepEqual(review.lineTotals,{1:900n,2:0n});
 assert.equal(review.total,900);
 assert.deepEqual(reviewCart(cart,[free,{...pack,priceMinor:301}]).lineTotals,{2:0n});
 assert.deepEqual(reviewCart(editLine(cart,pack,'1.5'),[pack,free]).lineTotals,{2:0n});
 assert.deepEqual(reviewCart(cart,[]).lineTotals,{});
});

test('pickup stock is checked per chosen location, not pooled across lines or branches',()=>{
 const branchA='c2800000-0000-4000-8000-000000000001',branchB='c2800000-0000-4000-8000-000000000002';
 const first={...pack,stockQty:8,centralStockQty:0,pickupStock:[{branchId:branchA,stockQty:8},{branchId:branchB,stockQty:2}]};
 const second={...pack,id:2,stockQty:8,centralStockQty:8,pickupStock:[{branchId:branchB,stockQty:8}]};
 const lines=reviewCart(editLine(editLine({},first,'3'),second,'1'),[first,second]).items;
 assert.equal(lines.length,2);
 assert.equal(shortageAtLocation(lines,[first,second]),true);
 assert.equal(shortageAtLocation(lines,[first,second],branchA),true);
 assert.equal(shortageAtLocation(lines,[first,second],branchB),true);
 assert.equal(shortageAtLocation(lines.slice(0,1),[first,second],branchA),false);
 assert.equal(shortageAtLocation(lines.slice(0,1),[pack]),false);
 assert.equal(shortageAtLocation(lines.slice(0,1),[pack],branchA),true);
});

test('bundle components enter the cart together without replacing reviewed prices',()=>{
 const other={...pack,id:2,title:'Second',stockQty:5};
 const bundle={id:'bundle',name:'Bundle',maxBundles:2,components:[{offer:pack,quantity:2},{offer:other,quantity:3}]};
 const original=editLine({},pack,'2');
 const updated=addBundleToCart(original,bundle);
 assert.equal(draftQuantity(updated[1]),4);
 assert.equal(draftQuantity(updated[2]),3);
 assert.equal(draftQuantity(original[1]),2);
 assert.equal(original[2],undefined);
 assert.equal(addBundleToCart(editLine(original,{...pack,priceMinor:301},'2'),{...bundle,components:[{offer:{...pack,priceMinor:302},quantity:2}]}),null);
 assert.equal(addBundleToCart(editLine(original,other,'4'),bundle),null);
 assert.equal(addBundleToCart(editLine(original,other,'bad'),bundle),null);
 assert.equal(addBundleToCart(editLine(original,{...other,currency:'USD'},'1'),bundle),null);
});
