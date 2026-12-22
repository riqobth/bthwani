const {test}=require('node:test');
const equal=(actual,expected)=>{if(actual!==expected)throw new Error('Unexpected count evidence')};
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const root=path.resolve(__dirname,'../../..');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const load=name=>import(pathToFileURL(path.join(root,'packages/api-client/src/validation',name+'.ts')).href);
const id='10000000-0000-4000-8000-000000000001';
const base={requestId:id,stockId:id,expectedMovement:'1',physicalQty:3};
test('count commands preserve validated evidence and historical replay',async()=>{
 const {validStockCountInput}=await load('stock');
 const {validStockLotCountInput}=await load('stock-lot-count');
 for(const reason of ['فرق العد','مطابق للجرد']){
  equal(validStockCountInput({...base,reason}),true);
  equal(validStockLotCountInput({requestId:id,expectedMovement:'1',lotId:null,physicalQty:3,reason}),true);
 }
 equal(validStockCountInput(base),true);
 for(const reason of ['', ' ', ' سبب', 'سبب\nآخر','x'.repeat(241),null,42]){
  equal(validStockCountInput({...base,reason}),false);
  equal(validStockLotCountInput({requestId:id,expectedMovement:'1',lotId:null,physicalQty:3,reason}),false);
 }
});
test('receipts bind signed difference to the approved count',async()=>{
 const {validCountEvidence}=await load('stock');
 const receipt={physicalQty:6,availableBefore:3,reason:'فرق العد',differenceQty:'1',approvedBy:'42'};
 equal(validCountEvidence(receipt,2),true);
 for(const change of [{differenceQty:'-1'},{approvedBy:'0'},{reason:''},{approvedBy:undefined},{differenceQty:undefined}])
  equal(validCountEvidence({...receipt,...change},2),false);
 equal(validCountEvidence({physicalQty:3,availableBefore:1},2),true);
 equal(validCountEvidence({...receipt,physicalQty:4,differenceQty:'-1'},2),true);
 equal(validCountEvidence({...receipt,physicalQty:5,differenceQty:'0'},2),true);
});
