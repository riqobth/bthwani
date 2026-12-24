const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {makeOrderAction,classifyOrderAction,readOrderActions,saveOrderAction,removeOrderAction}=
 require(process.env.BTHWANI_CLIENT_TEST_OUTPUT
  ?join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,'apps/customer/src/features/orders/order-action.js')
  :'./order-action.ts');

const scope='a'.repeat(64),other='b'.repeat(64),partition='test';
const request='11111111-1111-4111-8111-111111111111';
const order={id:7,revision:'3',status:'pending',paymentStatus:'unpaid',totalMinor:125,currency:'YER'};
const slot=()=>{const values=new Map();return {
 read:key=>values.get(key)??null,write:(key,value)=>value===null?values.delete(key):values.set(key,value),
 keys:()=>values.keys()
}};

test('payment recovery confirms only the same order and exact amount',()=>{
 const action=makeOrderAction(order,'pay',request);
 assert.equal(classifyOrderAction(action,{...order,paymentStatus:'held'}),'confirmed');
 assert.equal(classifyOrderAction(action,{...order,status:'completed',paymentStatus:'settled'}),'confirmed');
 assert.equal(classifyOrderAction(action,{...order,id:8,paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,totalMinor:126,paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,currency:'USD',paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,null),'unavailable');
 assert.equal(classifyOrderAction(action,order),'retry');
 assert.equal(classifyOrderAction(action,{...order,revision:'4'}),'review');
 assert.equal(classifyOrderAction(action,{...order,status:'cancelled',paymentStatus:'released'}),'stopped');
 assert.equal(classifyOrderAction(action,{...order,status:'rejected',paymentStatus:'held'}),'stopped');
 assert.equal(classifyOrderAction(action,{...order,status:'ready',paymentStatus:'held'}),'confirmed');
});

test('cancellation recovery fences changed revisions and recognizes durable cancellation',()=>{
 const action=makeOrderAction(order,'cancel',request);
 assert.equal(classifyOrderAction(action,{...order,status:'cancelled',revision:'4'}),'confirmed');
 assert.equal(classifyOrderAction(action,order),'retry');
 assert.equal(classifyOrderAction(action,{...order,status:'accepted',revision:'4'}),'stopped');
 assert.equal(classifyOrderAction(action,{...order,id:8,status:'cancelled'}),'review');
});

test('checkpoints are account and environment scoped and cannot be overwritten by a new intent',()=>{
 const storage=slot(),action=makeOrderAction(order,'pay',request);
 saveOrderAction(storage,scope,partition,action);
 assert.deepEqual([...storage.keys()],[`bthwani.customer.order-actions.v1.${scope}.0074006500730074`]);
 assert.deepEqual(readOrderActions(storage,scope,partition),[action]);
 assert.deepEqual(readOrderActions(storage,other,partition),[]);
 assert.deepEqual(readOrderActions(storage,scope,'different'),[]);
 saveOrderAction(storage,scope,'different',action);
 removeOrderAction(storage,scope,'different',action);
 assert.deepEqual(readOrderActions(storage,scope,partition),[action]);
 assert.throws(()=>saveOrderAction(storage,scope,partition,
  makeOrderAction(order,'cancel','22222222-2222-4222-8222-222222222222')));
 removeOrderAction(storage,scope,partition,{...action,requestId:'22222222-2222-4222-8222-222222222222'});
 assert.deepEqual(readOrderActions(storage,scope,partition),[action]);
 removeOrderAction(storage,scope,partition,action);
 assert.deepEqual(readOrderActions(storage,scope,partition),[]);
});

test('checkpoint capacity preserves existing commands and rejects the next one',()=>{
 const storage=slot();
 for(let i=1;i<=8;i++){
  const id=`11111111-1111-4111-8111-${String(i).padStart(12,'0')}`;
  saveOrderAction(storage,scope,partition,makeOrderAction({...order,id:i},'pay',id));
 }
 assert.throws(()=>saveOrderAction(storage,scope,partition,
  makeOrderAction({...order,id:9},'pay','11111111-1111-4111-8111-000000000009')));
 assert.equal(readOrderActions(storage,scope,partition).length,8);
});

test('invalid checkpoint storage fails closed',()=>{
 const storage=slot();
 assert.throws(()=>makeOrderAction(order,'pay','00000000-0000-0000-0000-000000000000'));
 assert.throws(()=>makeOrderAction({...order,status:'accepted'},'cancel',request));
 assert.throws(()=>makeOrderAction({...order,status:'ready',handoverMethod:'pickup'},'cancel',request));
 assert.throws(()=>readOrderActions(storage,'invalid',partition));
 saveOrderAction(storage,scope,partition,makeOrderAction(order,'pay',request));
 const key=[...storage.keys()][0];
 storage.write(key,'{"version":1,"commands":[{}]}');
 assert.throws(()=>readOrderActions(storage,scope,partition));
});
