const test=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {lowestBarcodePrices}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/discovery/barcode-comparison.js'));

test('barcode prices compare available quantities only within a currency and sale unit',()=>{
 const offer=(id,storeId,priceMinor,stockQty=5,currency='YER',unit='قطعة')=>({id,storeId,priceMinor,stockQty,currency,unit});
 const offers=[offer(1,1,100),offer(2,2,100),offer(3,3,80,1),offer(4,4,1,5,'USD'),
  offer(5,5,1,5,'YER','صندوق'),offer(6,1,90)];
 assert.deepEqual([...lowestBarcodePrices(offers,2)].sort(),[6]);
 assert.deepEqual([...lowestBarcodePrices(offers.slice(0,2),2)].sort(),[1,2]);
 assert.equal(lowestBarcodePrices(offers,6).size,0);
 assert.equal(lowestBarcodePrices(offers,null).size,0);
 assert.equal(lowestBarcodePrices([offer(1,1,10),offer(2,1,20)],1).size,0);
});
