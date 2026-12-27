const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {shoppingSiteForUrl}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/customer/src/features/shopping/shopping-site.js'));

const sites=[
 {id:1,domain:'shein.com',active:true},
 {id:2,domain:'shop.shein.com',active:true},
 {id:3,domain:'noon.com',active:false},
];

test('recognizes only active registered domains and selects the most specific match',()=>{
 assert.equal(shoppingSiteForUrl('https://www.shein.com/item',sites)?.id,1);
 assert.equal(shoppingSiteForUrl(' https://shop.shein.com/item?x=1 ',sites)?.id,2);
 assert.equal(shoppingSiteForUrl('https://noon.com/item',sites),undefined);
 assert.equal(shoppingSiteForUrl('https://other.shein.com/item',sites),undefined);
 assert.equal(shoppingSiteForUrl('https://not-shein.com/item',sites),undefined);
 assert.equal(shoppingSiteForUrl('https://shein.com.evil.example/item',sites),undefined);
});

test('rejects malformed, insecure and credentialed URLs',()=>{
 for(const url of ['', 'shein.com/item','http://shein.com/item','https://user@shein.com/item',
  'https://shein.com:443/item','https://shein.com:8080/item','https://shein.com\\@evil.example/item'])
  assert.equal(shoppingSiteForUrl(url,sites),undefined,url);
});
