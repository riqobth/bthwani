const {test}=require('node:test');
const assert=require('node:assert/strict');
const {join}=require('node:path');
const {makeOrderAction,canCancelOrder,classifyOrderAction,classifyOrderPaymentAttempt,canDismissPaymentReview,
 canCancelPendingPayment,supersedePaymentWithCancellation,readOrderActions,saveOrderAction,removeOrderAction}=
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

test('payment recovery uses the original durable attempt and never attributes another hold',()=>{
 const action=makeOrderAction(order,'pay',request);
 const absent={orderId:7,requestId:request,state:'absent',terms:null,holdEntryId:null,releaseEntryId:null,settlementEntryId:null};
 const held={...absent,state:'held',terms:{revision:'3',totalMinor:125,currency:'YER'},holdEntryId:11};
 assert.equal(classifyOrderPaymentAttempt(action,order,absent),'retry');
 assert.equal(classifyOrderPaymentAttempt(action,order,undefined),'unavailable');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,paymentStatus:'held'},absent),'review');
 assert.equal(canDismissPaymentReview(action,{...order,paymentStatus:'held'},absent),true);
 assert.equal(canDismissPaymentReview(action,order,absent),false);
 assert.equal(classifyOrderPaymentAttempt(action,{...order,paymentStatus:'held'},held),'confirmed');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,status:'completed',paymentStatus:'settled'},
  {...held,state:'settled',settlementEntryId:12}),'confirmed');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,status:'cancelled',paymentStatus:'released'},
  {...held,state:'released',releaseEntryId:12}),'stopped');
 assert.equal(classifyOrderPaymentAttempt(action,order,{...held,requestId:'22222222-2222-4222-8222-222222222222'}),'review');
 assert.equal(classifyOrderPaymentAttempt(action,order,{...held,terms:{...held.terms,totalMinor:126}}),'review');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,revision:'4'},absent),'review');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,totalMinor:126},absent),'review');
 assert.equal(canDismissPaymentReview(action,{...order,totalMinor:126,paymentStatus:'held'},held),true);
 assert.equal(canDismissPaymentReview(action,{...order,totalMinor:126,paymentStatus:'held'},
  {...held,terms:{...held.terms,totalMinor:126}}),false);
});

test('order projection alone never confirms payment',()=>{
 const action=makeOrderAction(order,'pay',request);
 assert.equal(classifyOrderAction(action,{...order,paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,status:'completed',paymentStatus:'settled'}),'review');
 assert.equal(classifyOrderAction(action,{...order,id:8,paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,totalMinor:126,paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,currency:'USD',paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,null),'unavailable');
 assert.equal(classifyOrderAction(action,order),'review');
 assert.equal(classifyOrderAction(action,{...order,revision:'4'}),'review');
 assert.equal(classifyOrderAction(action,{...order,status:'cancelled',paymentStatus:'released'}),'review');
 assert.equal(classifyOrderAction(action,{...order,status:'rejected',paymentStatus:'held'}),'review');
 assert.equal(classifyOrderAction(action,{...order,status:'ready',paymentStatus:'held'}),'review');
});

test('legacy hold after upgrade and reload keeps its checkpoint without a retry',()=>{
 const storage=slot(),action=makeOrderAction(order,'pay',request);
 saveOrderAction(storage,scope,partition,action);
 const [restored]=readOrderActions(storage,scope,partition);
 const absent={orderId:7,requestId:request,state:'absent',terms:null,holdEntryId:null,releaseEntryId:null,settlementEntryId:null};
 assert.equal(classifyOrderPaymentAttempt(restored,{...order,paymentStatus:'held'},absent),'review');
 assert.deepEqual(readOrderActions(storage,scope,partition),[action]);
 assert.equal(classifyOrderPaymentAttempt(restored,{...order,paymentStatus:'settled'},absent),'review');
 assert.equal(classifyOrderPaymentAttempt(restored,order,undefined),'unavailable');
 assert.deepEqual(readOrderActions(storage,scope,partition),[action]);
});

test('cancellation recovery fences changed revisions and recognizes durable cancellation',()=>{
 const action=makeOrderAction(order,'cancel',request);
 assert.equal(classifyOrderAction(action,{...order,status:'cancelled',revision:'4'}),'confirmed');
 assert.equal(classifyOrderAction(action,order),'retry');
 assert.equal(classifyOrderAction(action,{...order,revision:'4'}),'stopped');
 assert.equal(classifyOrderAction(action,{...order,status:'accepted',revision:'4'}),'stopped');
 assert.equal(classifyOrderAction(action,{...order,id:8,status:'cancelled'}),'review');
  assert.equal(classifyOrderAction(action,{...order,currency:'USD',status:'cancelled'}),'review');
  assert.equal(classifyOrderAction(action,{...order,totalMinor:126,status:'cancelled'}),'review');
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

test('payment recovery checks every identity, term and terminal reference',()=>{
 const action=makeOrderAction(order,'pay',request);
 const absent={orderId:7,requestId:request,state:'absent',terms:null,holdEntryId:null,releaseEntryId:null,settlementEntryId:null};
 const held={...absent,state:'held',terms:{revision:'3',totalMinor:125,currency:'YER'},holdEntryId:11};
 const paid={...order,paymentStatus:'held'};
 assert.equal(classifyOrderPaymentAttempt(action,null,held),'unavailable');
 assert.equal(classifyOrderPaymentAttempt(action,order,undefined),'unavailable');
 for(const attempt of [{...held,orderId:8},{...held,requestId:'22222222-2222-4222-8222-222222222222'},
  {...held,terms:null},{...held,terms:{...held.terms,revision:'4'}},
  {...held,terms:{...held.terms,totalMinor:126}},{...held,terms:{...held.terms,currency:'USD'}},
  {...held,holdEntryId:0},{...held,holdEntryId:1.5}]){
  assert.equal(classifyOrderPaymentAttempt(action,paid,attempt),'review');
  assert.equal(canDismissPaymentReview(action,paid,attempt),false);
 }
 assert.equal(classifyOrderPaymentAttempt({...action,kind:'cancel'},paid,held),'review');
 for(const projection of [{...paid,id:8},{...paid,totalMinor:126},{...paid,currency:'USD'},
  {...paid,status:'cancelled'},{...paid,status:'rejected'},{...paid,paymentStatus:'unpaid'}]){
  assert.equal(classifyOrderPaymentAttempt(action,projection,held),'review');
 }
 const released={...held,state:'released',releaseEntryId:12};
 assert.equal(classifyOrderPaymentAttempt(action,{...order,paymentStatus:'released'},released),'stopped');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,paymentStatus:'released'},{...released,releaseEntryId:null}),'review');
 assert.equal(classifyOrderPaymentAttempt(action,paid,released),'review');
 const settled={...held,state:'settled',settlementEntryId:12};
 assert.equal(classifyOrderPaymentAttempt(action,{...order,status:'completed',paymentStatus:'settled'},settled),'confirmed');
 assert.equal(classifyOrderPaymentAttempt(action,{...order,paymentStatus:'settled'},{...settled,settlementEntryId:null}),'review');
 assert.equal(canDismissPaymentReview(action,paid,held),false);
 assert.equal(canDismissPaymentReview({...action,kind:'cancel'},paid,absent),false);
 assert.equal(canDismissPaymentReview(action,{...paid,id:8},absent),false);
 assert.equal(canDismissPaymentReview(action,paid,{...absent,requestId:'other'}),false);
 assert.equal(canDismissPaymentReview(action,null,absent),false);
 assert.equal(canDismissPaymentReview(action,paid,undefined),false);
 assert.equal(canDismissPaymentReview(action,paid,absent),true);
 assert.equal(canDismissPaymentReview(action,{...order,revision:'4'},absent),false);
 assert.equal(canDismissPaymentReview(action,order,absent),false);
});

test('action eligibility and persisted checkpoint validation reject malformed boundaries',()=>{
 assert.equal(canCancelOrder({...order,status:'pending'}),true);
 assert.equal(canCancelOrder({...order,status:'ready',handoverMethod:'delivery',deliveryStatus:'expired'}),true);
 assert.equal(canCancelOrder({...order,status:'ready',handoverMethod:'delivery',deliveryStatus:'assigned'}),false);
 assert.equal(canCancelOrder({...order,status:'ready',handoverMethod:'pickup'}),false);
 assert.equal(canCancelOrder({...order,status:'accepted'}),false);
 for(const invalid of [{...order,id:0},{...order,id:1.5},{...order,revision:'01'},{...order,revision:'0'},
  {...order,totalMinor:0},{...order,totalMinor:-1},{...order,totalMinor:Number.MAX_SAFE_INTEGER+1},
  {...order,currency:'yer'},{...order,paymentStatus:'held'},{...order,status:'cancelled'}]){
  assert.throws(()=>makeOrderAction(invalid,'pay',request));
 }
 const storage=slot(),action=makeOrderAction(order,'pay',request);
 saveOrderAction(storage,scope,partition,action);
 const key=[...storage.keys()][0],good=JSON.parse(storage.read(key));
 for(const raw of ['x'.repeat(4097),JSON.stringify(good)+' '.repeat(4097),'null','[]','{}',JSON.stringify({...good,version:2}),
  JSON.stringify({...good,partition:'elsewhere'}),JSON.stringify({...good,extra:true}),
  JSON.stringify({...good,commands:[action,action]}),JSON.stringify({...good,commands:[{...action,requestId:'invalid'}]}),
  JSON.stringify({...good,commands:Array(9).fill(action)})]){
  storage.write(key,raw);assert.throws(()=>readOrderActions(storage,scope,partition));
 }
 assert.throws(()=>readOrderActions(slot(),scope,''));
 assert.throws(()=>readOrderActions(slot(),scope,'x'.repeat(513)));
});

test('pending payment can be superseded only by an explicitly saved cancellation',()=>{
 const payment=makeOrderAction(order,'pay',request);
 const cancellation=makeOrderAction(order,'cancel','22222222-2222-4222-8222-222222222222');
 const absent={orderId:7,requestId:request,state:'absent',terms:null,holdEntryId:null,releaseEntryId:null,settlementEntryId:null};
 assert.equal(canCancelPendingPayment(payment,order,absent),true);
 assert.equal(canCancelPendingPayment(payment,{...order,revision:'4'},absent),true);
 for(const projection of [null,{...order,id:8},{...order,status:'accepted'},
  {...order,paymentStatus:'held'},{...order,status:'cancelled'}]){
  assert.equal(canCancelPendingPayment(payment,projection,absent),false);
 }
 for(const attempt of [undefined,{...absent,orderId:8},{...absent,requestId:cancellation.requestId},
  {...absent,state:'held'},{...absent,terms:{revision:'3',totalMinor:125,currency:'YER'}},
  {...absent,holdEntryId:11},{...absent,releaseEntryId:12},{...absent,settlementEntryId:13}]){
  assert.equal(canCancelPendingPayment(payment,order,attempt),false);
 }
 assert.equal(canCancelPendingPayment(cancellation,order,absent),false);
 const storage=slot();saveOrderAction(storage,scope,partition,payment);
 for(const changed of [{...payment,revision:'4'},{...payment,totalMinor:126},{...payment,currency:'USD'},
  {...payment,requestId:'33333333-3333-4333-8333-333333333333'}]){
  assert.throws(()=>supersedePaymentWithCancellation(storage,scope,partition,changed,cancellation));
  assert.deepEqual(readOrderActions(storage,scope,partition),[payment]);
 }
 assert.throws(()=>supersedePaymentWithCancellation(storage,scope,partition,payment,{...cancellation,orderId:8}));
 assert.throws(()=>supersedePaymentWithCancellation(storage,scope,partition,payment,{...cancellation,requestId:request}));
 assert.throws(()=>supersedePaymentWithCancellation(storage,other,partition,payment,cancellation));
 supersedePaymentWithCancellation(storage,scope,partition,payment,cancellation);
 assert.deepEqual(readOrderActions(storage,scope,partition),[cancellation]);
 assert.throws(()=>supersedePaymentWithCancellation(storage,scope,partition,payment,cancellation));
 assert.equal(classifyOrderAction(cancellation,{...order,status:'cancelled',revision:'4',paymentStatus:'released'}),'confirmed');
});
