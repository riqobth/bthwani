const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {stockTransferSlot,nativeStockTransferEnvironment}=require(path.join(
 process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/merchant/src/features/inventory/stock-transfer-slot.js'));
const env=nativeStockTransferEnvironment('https://api.example.test/v1','https://id.example.test');
const identity='a'.repeat(64);
const stock='ae66ac00-9b97-417e-8b33-7b07b0f42976';
const command={storeId:42,itemId:12,input:{
 requestId:'c8595ee2-a42b-4fba-aa67-0be5c4b00f27',branchId:'0e845418-701b-4b8c-931a-ada3ec083afe',
 direction:'to_branch',quantity:4,revision:'9',
}};
function fixture(){
 const disk=new Map();
 return {disk,storage:{read:key=>disk.get(key)??null,write:(key,value)=>disk.set(key,value),clear:key=>disk.delete(key)}};
}
test('fresh native slot finds only the exact intent in its own origin, account and stock',()=>{
 const {disk,storage}=fixture();
 assert.equal(stockTransferSlot(identity,stock,storage,env).write(command),true);
 assert.deepEqual(stockTransferSlot(identity,stock,storage,env).read(),command);
 assert.equal(stockTransferSlot('b'.repeat(64),stock,storage,env).read(),null);
 assert.equal(stockTransferSlot(identity,'another-stock',storage,env).read(),null);
 assert.equal(stockTransferSlot(identity,stock,storage,nativeStockTransferEnvironment('https://api.example.test','https://other.example.test')).read(),null);
 assert.equal(stockTransferSlot(identity,stock,storage).read(),null);
 assert.match([...disk.keys()][0],/^[A-Za-z0-9._-]+$/);
});
test('stale cleanup cannot clear a newer intent and missing or damaged storage fails closed',()=>{
 const {disk,storage}=fixture();
 const slot=stockTransferSlot(identity,stock,storage,env);
 assert.equal(slot.write({...command,input:{...command.input,quantity:-1}}),false);
 assert.equal(slot.read(),null);
 assert.equal(slot.write(command),true);
 slot.remove('another-command');
 assert.deepEqual(slot.read(),command);
 const blocked=stockTransferSlot(identity,stock,{...storage,write(){throw Error('locked')},read(){throw Error('locked')}},env);
 assert.equal(blocked.write(command),false);
 assert.equal(blocked.read(),'unavailable');
 slot.remove(command.input.requestId);
 assert.equal(slot.read(),null);
 assert.equal(slot.write(command),true);
 disk.set([...disk.keys()][0],'invalid');
 assert.equal(slot.read(),'unavailable');
});
