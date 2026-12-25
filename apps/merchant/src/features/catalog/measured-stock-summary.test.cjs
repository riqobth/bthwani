const {test}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {measuredStockSummary}=require(path.join(process.env.BTHWANI_CLIENT_TEST_OUTPUT,
 'apps/merchant/src/features/catalog/measured-stock-summary.js'));
const base={kind:'mass',requestId:'11111111-1111-4111-8111-111111111111'};
const stockId='22222222-2222-4222-8222-222222222222',branchId='33333333-3333-4333-8333-333333333333';
const lotId='44444444-4444-4444-8444-444444444444';
test('pending measured stock summaries retain the original command evidence',()=>{
 const cases=[
  [{...base,action:'receive',stockId,quantity:20,reference:'INV-12'},[stockId,'20 غ','INV-12']],
  [{...base,action:'receive_lot',stockId,quantity:20,reference:'INV-12',code:'LOT-7',expiresOn:'2030-01-31'},
   [stockId,'20 غ','INV-12','LOT-7','2030-01-31']],
  [{...base,kind:'volume',action:'transfer',branchId,direction:'from_branch',quantity:5,revision:'9223372036854775807'},
   [branchId,'5 مل','من الفرع','9223372036854775807']],
  [{...base,action:'count_central',stockId,expectedMovement:'8',physicalQty:0,reason:'count'},[stockId,'0 غ','8','count']],
  [{...base,action:'count_branch',stockId,branchId,expectedMovement:'8',physicalQty:9,reason:'count'},
   [stockId,branchId,'9 غ','8','count']],
  [{...base,action:'count_lot',stockId,lotId:null,expectedMovement:'8',physicalQty:4,reason:'count'},
   [stockId,'رصيد غير متتبع','4 غ','8','count']],
  [{...base,action:'adjust_lot',stockId,lotId,expectedQuantity:12,quantity:3,reason:'damaged'},
   [stockId,lotId,'12 غ','3 غ','تلف']],
 ];
 for(const [command,expected] of cases){
  const summary=measuredStockSummary(command).join('\n');
  assert.ok(summary.includes(base.requestId));
  for(const value of expected)assert.ok(summary.includes(value),value);
 }
});
