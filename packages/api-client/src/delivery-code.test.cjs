const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {deliveryCodePayload,scannedDeliveryCode}=require(path.join(
 process.env.BTHWANI_CLIENT_TEST_OUTPUT,'packages/api-client/src/index.js'));

test('delivery QR round trips only for the selected order',()=>{
 const payload=deliveryCodePayload(42,'0abdc987');
 assert.equal(payload,'bthwani:handoff:v1:42:0abdc987');
 assert.equal(scannedDeliveryCode(42,payload),'0abdc987');
 assert.equal(scannedDeliveryCode(43,payload),null);
});
test('malformed or unrelated QR values cannot fill the proof',()=>{
 for(const value of ['https://example.com','0abdc987','bthwani:handoff:v1:42:0ABDC987',
  'bthwani:handoff:v1:42:0abdc987extra','bthwani:handoff:v1:042:0abdc987'])
  assert.equal(scannedDeliveryCode(42,value),null);
 assert.equal(deliveryCodePayload(0,'0abdc987'),null);
 assert.equal(deliveryCodePayload(42,'invalid'),null);
 assert.equal(scannedDeliveryCode(Number.NaN,'anything'),null);
});
