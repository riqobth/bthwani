const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const root=process.env.BTHWANI_CLIENT_TEST_OUTPUT;
const {productClient,ServiceError}=require(path.join(root,'packages/api-client/src/index.js'));
const {validMeasuredStockCommand,parseMeasuredStockView,parseMeasuredStockResponse}=
 require(path.join(root,'packages/api-client/src/operations/measured-stock.js'));
const id=n=>String(n).repeat(8)+'-'+String(n).repeat(4)+'-4'+String(n).repeat(3)+'-8'+String(n).repeat(3)+'-'+String(n).repeat(12);
const requestId=id(1),stockId=id(2),branchId=id(3),lotId=id(4),branchStock=id(5);
const common={kind:'mass',requestId};
const commands=[
 {...common,action:'receive',stockId,quantity:10,reference:'ref'},
 {...common,action:'receive_lot',stockId,quantity:10,reference:'ref',code:'L1',expiresOn:'2030-01-31'},
 {...common,action:'transfer',branchId,direction:'to_branch',quantity:10,revision:'7'},
 {...common,action:'count_central',stockId,expectedMovement:'8',physicalQty:10,reason:'count'},
 {...common,action:'count_branch',stockId:branchStock,branchId,expectedMovement:'8',physicalQty:10,reason:'count'},
 {...common,action:'adjust_lot',stockId,lotId,expectedQuantity:12,quantity:3,reason:'damaged'},
 {...common,action:'count_lot',stockId,lotId,expectedMovement:'8',physicalQty:10,reason:'count'},
 {...common,action:'count_lot',stockId,lotId:null,expectedMovement:'8',physicalQty:10,reason:'count'},
];
const receipt={storeId:7,itemId:9,stockId,requestId,quantity:10,reference:'ref',unit:'غ',availableBefore:5,availableAfter:15};
const count={storeId:7,itemId:9,stockId,requestId,expectedMovement:'8',physicalQty:10,unit:'غ',
 availableBefore:5,availableAfter:8,reason:'count',differenceQty:'3',approvedBy:'1'};
const responses=[
 {action:'receive',receipt},
 {action:'receive_lot',receipt:{receipt,lot:{requestId,stockId,quantity:10,unit:'غ',code:'L1',expiresOn:'2030-01-31'}}},
 {action:'transfer',receipt:{storeId:7,itemId:9,stockId,requestId,branchId,branchName:'Branch',direction:'to_branch',
  quantity:10,revision:'8',unit:'غ',availableAfter:5,branchAvailableAfter:10}},
 {action:'count_central',receipt:{...count,heldQty:2}},
 {action:'count_branch',receipt:{...count,stockId:branchStock,branchId,heldQty:2}},
 {action:'adjust_lot',receipt:{storeId:7,itemId:9,stockId,requestId,lotId,quantity:3,reason:'damaged',remaining:9}},
 {action:'count_lot',receipt:{...count,lotId,held:2}},
 {action:'count_lot',receipt:{...count,lotId:null,held:2}},
];
const locations={storeId:7,itemId:9,stockId,unit:'غ',baseUnit:'غ',basisBase:1000,kind:'mass',availableQty:25,
 revision:'7',branches:[{id:branchId,name:'Branch',enabled:true,availableQty:10,heldQty:'2',
  countBasis:{stockId:branchStock,expectedMovement:'8'}}],lastTransfer:null};
const page={stockId,expectedMovement:'8',unit:'غ',branchId:null,blocked:false,untracked:{available:15,held:'2'},
 lots:[{lotId,code:'L1',unit:'غ',expiresOn:'2030-01-31',available:10,held:'0'}],next:null};
const view={locations,countPage:page};

test('measured stock command union rejects unknown, unsafe, or incomplete fields',()=>{
 for(const command of commands)assert.equal(validMeasuredStockCommand(command),true);
 for(const command of [
  {...commands[0],extra:true},{...commands[0],quantity:0},{...commands[0],quantity:1.5},
  {...commands[0],quantity:2147483648},{...commands[0],reference:' ref'},
  {...commands[1],expiresOn:'2030-02-30'},{...commands[2],revision:'01'},
  {...commands[2],revision:'9223372036854775808'},{...commands[3],physicalQty:-1},
  {...commands[4],branchId:null},{...commands[5],quantity:13},{...commands[6],kind:'area'},
  {...commands[7],lotId:undefined},
 ])assert.equal(validMeasuredStockCommand(command),false);
});

test('measured stock read binds store, location, unit, cursor, and lot evidence',()=>{
 assert.deepEqual(parseMeasuredStockView(view,7,9),view);
 const branch={...view,countPage:{...page,stockId:branchStock,branchId}};
 assert.deepEqual(parseMeasuredStockView(branch,7,9,branchStock),branch);
 for(const bad of [
  {...view,extra:true},{...view,locations:{...locations,storeId:8}},
  {...view,locations:{...locations,baseUnit:'مل'}},{...view,locations:{...locations,basisBase:1}},
  {...view,countPage:{...page,unit:'مل'}},{...view,countPage:{...page,branchId}},
  {...view,countPage:{...page,lots:[...page.lots,...page.lots]}},
 ])assert.throws(()=>parseMeasuredStockView(bad,7,9));
 assert.throws(()=>parseMeasuredStockView(view,7,9,branchStock));
 assert.throws(()=>parseMeasuredStockView(branch,7,9,id(6)));
});

test('every measured receipt is bound to its exact command and scope',()=>{
 for(let i=0;i<commands.length;i++){
  assert.deepEqual(parseMeasuredStockResponse(responses[i],7,9,commands[i]),responses[i]);
  assert.throws(()=>parseMeasuredStockResponse(responses[i],8,9,commands[i]));
  assert.throws(()=>parseMeasuredStockResponse(responses[i],7,9,{...commands[i],requestId:id(6)}));
  assert.throws(()=>parseMeasuredStockResponse({...responses[i],action:'wrong'},7,9,commands[i]));
 }
 assert.throws(()=>parseMeasuredStockResponse({action:'receive',receipt:{...receipt,availableAfter:16}},7,9,commands[0]));
 assert.throws(()=>parseMeasuredStockResponse({...responses[1],receipt:{...responses[1].receipt,
  lot:{...responses[1].receipt.lot,expiresOn:null}}},7,9,commands[1]));
 assert.throws(()=>parseMeasuredStockResponse({action:'count_central',receipt:{...responses[3].receipt,
  differenceQty:'4'}},7,9,commands[3]));
});

test('client uses scoped no-store reads and exact write payload, with no automatic retries',async()=>{
 const original=global.fetch;
 try{
  const client=productClient('http://127.0.0.1:1','http://127.0.0.1:1','native');
  const session={mode:'native',token:'synthetic-session'};
  const calls=[];
  global.fetch=async request=>{
   calls.push(request);
   return Response.json(request.method==='GET'?view:responses[0]);
  };
  assert.deepEqual(await client.measuredStock(session,7,9),view);
  assert.equal(new URL(calls[0].url).pathname,'/stores/7/variable-offers/9/stock');
  assert.equal(calls[0].cache,'no-store');
  assert.equal(calls[0].headers.get('X-Session-Token'),'synthetic-session');
  assert.deepEqual(await client.commandMeasuredStock(session,7,9,commands[0]),responses[0]);
  assert.equal(new URL(calls[1].url).pathname,'/stores/7/variable-offers/9/stock-commands');
  assert.deepEqual(await calls[1].json(),commands[0]);
  await assert.rejects(client.commandMeasuredStock(session,7,9,{...commands[0],quantity:0}),
   e=>e instanceof ServiceError&&e.status===400);
  await assert.rejects(client.measuredStock(session,7,9,undefined,lotId),e=>e instanceof ServiceError&&e.status===400);
  assert.equal(calls.length,2);
  global.fetch=async()=>{throw Error('network')};
  await assert.rejects(client.commandMeasuredStock(session,7,9,commands[0]),e=>e instanceof ServiceError&&e.status===503);
 }finally{global.fetch=original}
});
