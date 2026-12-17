const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery');
const {cartCheckpoint,restoreCartCheckpoint,saveCartCheckpoint}=require(path.join(root,'cart-checkpoint.js'));
const {reviewCart}=require(path.join(root,'cart.js'));
const owner='a'.repeat(64),other='b'.repeat(64),partition='preview-app';
const expected={title:'Pack',unit:'عبوة 250 غ',priceMinor:300,currency:'YER'};
const basket={owner,stores:{7:{1:{itemId:1,raw:'٣',expected}},8:{2:{itemId:2,raw:'2',expected:{...expected,priceMinor:0}}}}};
test('round trips independent Store baskets without replacing the reviewed offer or crossing owner or environment',()=>{
 const raw=cartCheckpoint(basket,partition);
 const result=restoreCartCheckpoint(raw,owner,partition);
 assert.deepEqual(result,basket.stores);
 assert.equal(restoreCartCheckpoint(raw,other,partition),null);
 assert.equal(restoreCartCheckpoint(raw,owner,'alternate'),null);
 assert.equal(reviewCart(result[7],[{id:1,...expected,stockQty:8,priceMinor:301}]).errors[1],'changed');
 assert.equal(reviewCart(result[8],[{id:2,...result[8][2].expected,stockQty:8}]).total,0);
});
test('does not persist guest data or free-form input, and rejects corrupted, duplicate and oversized snapshots',()=>{
 assert.equal(cartCheckpoint({owner:undefined,stores:basket.stores},partition),'');
 const copy=structuredClone(basket);
 copy.stores[7][1].raw='unrelated pasted input';
 const text=cartCheckpoint(copy,partition);
 assert.equal(text.includes('unrelated pasted input'),false);
 assert.equal(restoreCartCheckpoint(text,owner,partition)[7][1].raw,'');
 const original=JSON.parse(text);
 for(const lines of [
  [...original.lines,original.lines[0]],
  [[7,1,'10001','Pack','piece',0,'YER']],
  [['__proto__',1,'1','Pack','piece',0,'YER']],
  [[7,1,'1','Pack','piece',-1,'YER']],
 ]){
  assert.equal(restoreCartCheckpoint(JSON.stringify({...original,lines}),owner,partition),null);
 }
 assert.equal(restoreCartCheckpoint('a'.repeat(16_385),owner,partition),null);
 assert.equal(restoreCartCheckpoint('{not json',owner,partition),null);
});
test('clear obsolete stored state on write failure; report blocked when erasure cannot be verified',()=>{
 const old=cartCheckpoint(basket,partition);
 let stored=old;
 const newBook={owner,stores:{8:basket.stores[8]}};
 const quota={read:()=>stored,write:v=>{if(v)throw Error('quota');else stored=v}};
 assert.equal(saveCartCheckpoint(quota,newBook,partition),'memory');
 assert.equal(stored,'');
 const unavailable={read:()=>old,write:()=>{throw Error('unavailable')}};
 assert.equal(saveCartCheckpoint(unavailable,newBook,partition),'blocked');
 const ok={read:()=>stored,write:v=>{stored=v}};
 assert.equal(saveCartCheckpoint(ok,newBook,partition),'saved');
 assert.deepEqual(restoreCartCheckpoint(stored,owner,partition),newBook.stores);
});
