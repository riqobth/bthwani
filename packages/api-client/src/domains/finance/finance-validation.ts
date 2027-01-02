import { ServiceError } from '../../service-error';
import {parseCodDiscrepancies} from './cod-discrepancies';
import { parseMeasuredQuantity } from '../catalog/measured-quantity';
import type {SyntheticWalletChangeReceipt,SyntheticProvider,SyntheticTopupReceipt,ReturnEvidenceAttestation,ReturnPaymentEvidence,ReturnPaymentEvidencePage,WalletBalance,LedgerEntrySummary,LedgerAccount,StoreCommission,UnsettledOrder,MerchantAgreementVersion,SyntheticAgreementPreview,AgreementConsentReceipt,CodCustodyRecord,CodPendingOrder,CodCurrencyBalance,CaptainCodCustodySummary} from './contracts';
import { record,storeId,trimmedText,isNonNilUuid,nonnegativeMinor } from '../../validation/primitives';
import type {SyntheticMerchantWalletChangeReceipt,StoreCommissionPolicy} from './contracts';

const ledgerReferenceTypes=new Set(['topup','order_hold','order_release','order_settle','cod_collect','cod_handover','payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment']);
export function parseLedgerEntrySummary(value:unknown):LedgerEntrySummary{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !storeId(value.entryId)||
  typeof value.referenceType!=='string'||!ledgerReferenceTypes.has(value.referenceType)||
  typeof value.referenceId!=='number'||!Number.isSafeInteger(value.referenceId)||value.referenceId<0||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.amountMinor))throw new ServiceError(503);
 return {
  entryId:value.entryId,
  referenceType:value.referenceType as LedgerEntrySummary['referenceType'],
  referenceId:value.referenceId,
  currency:value.currency,
  amountMinor:value.amountMinor
 };
}
const ledgerOwnerTypes=new Set(['platform','customer','merchant','captain']);
const ledgerAccountKinds=new Set(['available','escrow','clearing','revenue','expense','payout_escrow','earned']);
function parseLedgerAccount(value:unknown):LedgerAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==6||
  !storeId(value.id)||
  typeof value.ownerType!=='string'||!ledgerOwnerTypes.has(value.ownerType)||
  typeof value.ownerId!=='number'||!Number.isSafeInteger(value.ownerId)||value.ownerId<0||
  typeof value.accountKind!=='string'||!ledgerAccountKinds.has(value.accountKind)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.balanceMinor!=='number'||!Number.isSafeInteger(value.balanceMinor))throw new ServiceError(503);
 return {
  id:value.id,
  ownerType:value.ownerType as LedgerAccount['ownerType'],
  ownerId:value.ownerId,
  accountKind:value.accountKind as LedgerAccount['accountKind'],
  currency:value.currency,
  balanceMinor:value.balanceMinor
 };
}
export function parseLedgerAccounts(value:unknown):LedgerAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseLedgerAccount);
 if(new Set(rows.map(a=>a.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function parseLedgerEntrySummaries(value:unknown):LedgerEntrySummary[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseLedgerEntrySummary);
 if(new Set(rows.map(e=>e.entryId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function isValidBps(v:unknown):v is number{
 return typeof v==='number'&&Number.isInteger(v)&&v>=0&&v<=5000;
}
function parseStoreCommission(value:unknown):StoreCommission{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.storeId)||!isValidBps(value.commissionBps))throw new ServiceError(503);
 return {
  storeId:value.storeId,
  storeName:trimmedText(value.storeName,100,503),
  commissionBps:value.commissionBps
 };
}
export function parseStoreCommissions(value:unknown):StoreCommission[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreCommission);
 if(new Set(rows.map(c=>c.storeId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseStoreCommissionPolicy(value:unknown):StoreCommissionPolicy{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !nonnegativeMinor(value.revision)||typeof value.canManage!=='boolean')throw new ServiceError(503);
 const commission=parseStoreCommission({storeId:value.storeId,storeName:value.storeName,commissionBps:value.commissionBps});
 return {...commission,revision:value.revision,canManage:value.canManage};
}
export function parseStoreCommissionPolicies(value:unknown):StoreCommissionPolicy[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreCommissionPolicy);
 if(new Set(rows.map(row=>row.storeId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export {parseStoreCommissionPolicy};
function parseUnsettledOrder(value:unknown):UnsettledOrder{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !storeId(value.orderId)||!storeId(value.storeId)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.totalMinor)||(value.commissionBps!==null&&!isValidBps(value.commissionBps)))throw new ServiceError(503);
 return {
  orderId:value.orderId,
  storeId:value.storeId,
  currency:value.currency,
  totalMinor:value.totalMinor,
  commissionBps:value.commissionBps
 };
}
export function parseUnsettledOrders(value:unknown):UnsettledOrder[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseUnsettledOrder);
 if(new Set(rows.map(o=>o.orderId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
function parseWalletBalance(value:unknown):WalletBalance{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.accountId)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  typeof value.balanceMinor!=='number'||!Number.isSafeInteger(value.balanceMinor)||value.balanceMinor<0)throw new ServiceError(503);
 return {accountId:value.accountId,currency:value.currency,balanceMinor:value.balanceMinor};
}
export function parseWallets(value:unknown):WalletBalance[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 return value.map(parseWalletBalance);
}

export function parseMerchantAgreementVersions(value:unknown,id:number):MerchantAgreementVersion[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map((v:unknown)=>{
  if(!record(v)||Array.isArray(v)||Object.keys(v).length!==14||
   !isNonNilUuid(v.versionId)||v.storeId!==id||
   typeof v.currency!=='string'||!/^[A-Z]{3}$/.test(v.currency)||!isValidBps(v.commissionBps)||
   v.commissionBasis!=='order_total'||(v.collector!=='platform'&&!(v.collector==='store'&&(v.paymentMode==='cash'||v.paymentMode==='choice')))||(v.paymentMode!=='wallet'&&v.paymentMode!=='cash'&&v.paymentMode!=='mixed'&&v.paymentMode!=='choice')||
   v.rounding!=='truncate_minor'||v.scope!=='synthetic_preview'||
   typeof v.effectiveFrom!=='string'||typeof v.effectiveUntil!=='string'||
   !Number.isFinite(Date.parse(v.effectiveFrom))||!Number.isFinite(Date.parse(v.effectiveUntil))||
   Date.parse(v.effectiveFrom)>=Date.parse(v.effectiveUntil)||
   typeof v.consented!=='boolean'||typeof v.reviewed!=='boolean'||typeof v.scheduled!=='boolean'||
   (v.reviewed&&!v.consented)||(v.scheduled&&!v.reviewed))throw new ServiceError(503);
  return v as MerchantAgreementVersion;
 });
 if(new Set(rows.map(v=>v.versionId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function parseAgreementConsentReceipt(value:unknown,versionId:string):AgreementConsentReceipt{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  value.versionId!==versionId||!isNonNilUuid(value.evidenceRef))throw new ServiceError(503);
 return {versionId,evidenceRef:value.evidenceRef};
}

export function parseSyntheticAgreementPreviews(value:unknown,id:number,total:number):SyntheticAgreementPreview[]{
 if(!Array.isArray(value)||!nonnegativeMinor(total))throw new ServiceError(503);
 const versions=parseMerchantAgreementVersions(value.map(row=>record(row)?row.version:undefined),id);
 return value.map((row:unknown,index)=>{
  if(!record(row)||Object.keys(row).length!==4||row.totalMinor!==total||
   !nonnegativeMinor(row.commissionMinor)||!nonnegativeMinor(row.merchantMinor))throw new ServiceError(503);
  const version=versions[index];
  if(!version)throw new ServiceError(503);
  const fee=Number(BigInt(total)*BigInt(version.commissionBps)/10000n);
  if(row.commissionMinor!==fee||row.merchantMinor!==total-fee)throw new ServiceError(503);
  return {version,totalMinor:total,commissionMinor:fee,merchantMinor:total-fee};
 });
}


export function validReturnEvidenceVersion(value:unknown):value is string{
 return typeof value==='string'&&/^[a-f0-9]{64}$/.test(value);
}
export function parseReturnEvidenceAttestation(value:unknown):ReturnEvidenceAttestation{
 if(!record(value)||Object.keys(value).length!==3||!validReturnEvidenceVersion(value.version)||
  (value.state!=='pending'&&value.state!=='changed'&&value.state!=='recorded')||
  (value.state==='recorded'?(typeof value.recordedAt!=='string'||!Number.isFinite(Date.parse(value.recordedAt))):value.recordedAt!==null))throw new ServiceError(503);
 return value as unknown as ReturnEvidenceAttestation;
}

function validateReturnCapturedCoupon(value:unknown,item:Record<string,unknown>):void{
 if(!record(value)||Object.keys(value).length!==(value.discountType==='buy_x_get_y'?17:15)||!storeId(value.orderId)||value.orderId!==item.orderId||
  !storeId(value.storeId)||value.storeId!==item.storeId||!storeId(value.couponId)||
  typeof value.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(value.code)||(value.fundingSource!=='merchant'&&value.fundingSource!=='platform')||
  typeof value.redeemedAt!=='string'||!Number.isFinite(Date.parse(value.redeemedAt))||
  value.currency!==item.currency||!storeId(value.discountValue)||!storeId(value.lineCount)||value.lineCount>50||
  !Array.isArray(value.lines)||value.lines.length!==value.lineCount||
  !nonnegativeMinor(value.subtotalMinor)||!nonnegativeMinor(value.discountMinor)||!nonnegativeMinor(value.finalTotalMinor)||
  !nonnegativeMinor(item.lineTotalMinor)||!nonnegativeMinor(item.orderTotalMinor)||
  value.finalTotalMinor!==item.orderTotalMinor)throw new ServiceError(503);
 trimmedText(value.title,80,503);
 let sum=0n,previous=0,matched=false;
 for(const line of value.lines){
  if(!record(line)||Object.keys(line).length!==6||!storeId(line.itemId)||line.itemId<=previous||
   !storeId(line.quantity)||line.quantity>10000||!nonnegativeMinor(line.unitPriceMinor)||
   !nonnegativeMinor(line.lineTotalMinor)||BigInt(line.unitPriceMinor)*BigInt(line.quantity)!==BigInt(line.lineTotalMinor))
   throw new ServiceError(503);
  trimmedText(line.title,120,503);trimmedText(line.unit,40,503);
  previous=line.itemId;sum+=BigInt(line.lineTotalMinor);
  if(line.itemId===item.itemId){
   if(line.title!==item.title||line.unit!==item.unit||line.quantity!==item.soldQuantity||line.lineTotalMinor!==item.lineTotalMinor)
    throw new ServiceError(503);
   matched=true;
  }
 }
 if(!matched||sum!==BigInt(value.subtotalMinor))throw new ServiceError(503);
 const subtotal=BigInt(value.subtotalMinor), discountValue=BigInt(value.discountValue);
 let calculated:bigint;
 if(value.discountType==='fixed_minor')calculated=discountValue;
 else if(value.discountType==='percent_bps'&&discountValue<=10000n)calculated=subtotal*discountValue/10000n;
 else if(value.discountType==='buy_x_get_y'&&discountValue<=10000n){
  if(typeof value.quantityFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(value.quantityFingerprint)||
   !Array.isArray(value.quantityAllocations)||!value.quantityAllocations.length||value.quantityAllocations.length>50)throw new ServiceError(503);
  calculated=0n;let last=0;
  for(const a of value.quantityAllocations){
   if(!record(a)||!storeId(a.itemId)||a.itemId<=last||!storeId(a.quantity)||a.quantity>10000||
    !nonnegativeMinor(a.unitPriceMinor)||!nonnegativeMinor(a.qualifyingQuantity)||!nonnegativeMinor(a.rewardQuantity)||
    a.qualifyingQuantity+a.rewardQuantity>a.quantity||typeof a.identityVersion!=='string'||!/^[a-f0-9]{64}$/.test(a.identityVersion)||
    !nonnegativeMinor(a.unitDiscountMinor)||!nonnegativeMinor(a.discountMinor)||
    BigInt(a.unitDiscountMinor)!==BigInt(a.unitPriceMinor)*discountValue/10000n||
    BigInt(a.discountMinor)!==BigInt(a.unitDiscountMinor)*BigInt(a.rewardQuantity))throw new ServiceError(503);
   const line=value.lines.find(l=>record(l)&&l.itemId===a.itemId);
   if(!record(line)||line.quantity!==a.quantity||line.unitPriceMinor!==a.unitPriceMinor)throw new ServiceError(503);
   calculated+=BigInt(a.discountMinor);last=a.itemId;
  }
 } else throw new ServiceError(503);
 if(calculated>subtotal)calculated=subtotal;
 if(BigInt(value.discountMinor)!==calculated||subtotal-calculated!==BigInt(value.finalTotalMinor))throw new ServiceError(503);
}

export function parseReturnPaymentEvidence(value:unknown,requireCouponEvidence=false):ReturnPaymentEvidencePage{
 if(!record(value)||Object.keys(value).length!==2+Number(value.couponEvidenceIncluded!==undefined)||
  (value.couponEvidenceIncluded!==undefined&&value.couponEvidenceIncluded!==true)||
  (requireCouponEvidence&&value.couponEvidenceIncluded!==true)||!Array.isArray(value.items)||value.items.length>20||
  typeof value.more!=='boolean'||value.more&&value.items.length!==20)throw new ServiceError(503);
 const ids=new Set<string>();
 const items=value.items.map(item=>{
  if(!record(item)||Object.keys(item).length!==17+Number(item.attestation!==undefined)+Number(item.coupon!==undefined)+Number(item.measuredQuantity!==undefined)+Number(item.paymentAllocation!==undefined)+Number(item.refundAllocationPreview!==undefined)||!storeId(item.orderId)||!storeId(item.storeId)||!storeId(item.itemId)||
   !storeId(item.soldQuantity)||item.soldQuantity>10000||!storeId(item.returnedQuantity)||item.returnedQuantity>item.soldQuantity||
   typeof item.currency!=='string'||!/^[A-Z]{3}$/.test(item.currency)||!nonnegativeMinor(item.orderTotalMinor)||
   !nonnegativeMinor(item.lineTotalMinor)||
   typeof item.inspectedAt!=='string'||!Number.isFinite(Date.parse(item.inspectedAt))||
   typeof item.reason!=='string'||!['wrong_item','damaged_item'].includes(item.reason)||
   typeof item.condition!=='string'||!['damaged','different_item','apparently_intact','inconclusive'].includes(item.condition)||
   typeof item.paymentState!=='string'||!['not_required','no_evidence','held','collected','released','settled','evidence_conflict'].includes(item.paymentState))throw new ServiceError(503);
  if(item.paymentAllocation!==undefined){
   const allocation=item.paymentAllocation;
   if(!record(allocation)||Array.isArray(allocation)||Object.keys(allocation).length!==3||
    !nonnegativeMinor(allocation.walletMinor)||!storeId(allocation.cashMinor)||
    BigInt(allocation.walletMinor)+BigInt(allocation.cashMinor)!==BigInt(item.orderTotalMinor)||
    (allocation.collectionEntryId!==null&&!storeId(allocation.collectionEntryId))||
    (item.paymentState==='settled'&&allocation.collectionEntryId===null))throw new ServiceError(503);
  }
  if(item.refundAllocationPreview!==undefined){
   const preview=item.refundAllocationPreview, allocation=item.paymentAllocation;
   if(!record(preview)||Object.keys(preview).length!==3||!record(allocation)||
    item.paymentState!=='settled'||!storeId(allocation.walletMinor)||
    !storeId(preview.amountMinor)||!nonnegativeMinor(preview.walletMinor)||!nonnegativeMinor(preview.cashMinor)||
    BigInt(preview.walletMinor)+BigInt(preview.cashMinor)!==BigInt(preview.amountMinor)||
    preview.walletMinor>allocation.walletMinor||!storeId(allocation.cashMinor)||preview.cashMinor>allocation.cashMinor||
    BigInt(preview.walletMinor)*BigInt(item.orderTotalMinor)!==BigInt(preview.amountMinor)*BigInt(allocation.walletMinor))
    throw new ServiceError(503);
  }
  if(item.measuredQuantity!==undefined){
   const m=parseMeasuredQuantity(item.measuredQuantity);
   if(item.soldQuantity!==1||item.returnedQuantity!==1||item.coupon!==undefined||
    item.currency!==m.currency||item.lineTotalMinor!==m.amountMinor||item.orderTotalMinor!==m.amountMinor)throw new ServiceError(503);
  }
  if(item.coupon!==undefined){
   if(value.couponEvidenceIncluded!==true)throw new ServiceError(503);
   validateReturnCapturedCoupon(item.coupon,item);
  }else if(item.lineTotalMinor>item.orderTotalMinor)throw new ServiceError(503);
  trimmedText(item.title,120,503);trimmedText(item.unit,40,503);
  if([item.holdEntryId,item.releaseEntryId,item.settlementEntryId].some(id=>id!==null&&!storeId(id)))throw new ServiceError(503);
  const entries=[item.holdEntryId,item.releaseEntryId,item.settlementEntryId].filter(id=>id!==null);
  if(new Set(entries).size!==entries.length)throw new ServiceError(503);
  const [hold,release,settle]=[item.holdEntryId!==null,item.releaseEntryId!==null,item.settlementEntryId!==null];
  const paymentAllocation=record(item.paymentAllocation)?item.paymentAllocation:undefined;
  switch(item.paymentState){
   case 'not_required':if(item.orderTotalMinor!==0||hold||release||settle)throw new ServiceError(503);break;
   case 'no_evidence':if(item.orderTotalMinor===0||hold||release||settle)throw new ServiceError(503);break;
   case 'held':if(item.orderTotalMinor===0||!hold||release||settle)throw new ServiceError(503);break;
   case 'released':if(item.orderTotalMinor===0||!hold||!release||settle)throw new ServiceError(503);break;
   case 'collected':if(paymentAllocation?.walletMinor!==0||
    !storeId(paymentAllocation.collectionEntryId)||hold||release||settle)throw new ServiceError(503);break;
   case 'settled':if(item.orderTotalMinor===0||(paymentAllocation?.walletMinor===0?hold:!hold)||release||!settle)throw new ServiceError(503);break;
  }
  if(item.attestation!==undefined)parseReturnEvidenceAttestation(item.attestation);
  const id=item.orderId+':'+item.itemId;
  if(ids.has(id))throw new ServiceError(503);
  ids.add(id);
  return item as unknown as ReturnPaymentEvidence;
 });
 return {items,more:value.more};
}

export function parseCodCustodyRecord(value:unknown):CodCustodyRecord{
 if(!record(value)||Array.isArray(value)||
  !storeId(value.orderId)||!storeId(value.captainPersonId)||!storeId(value.storeId)||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency)||
  !storeId(value.amountMinor)||!storeId(value.collectEntryId)||
  (value.status!=='collected'&&value.status!=='handed_over')||
  typeof value.collectedAt!=='string'||!Number.isFinite(Date.parse(value.collectedAt)))throw new ServiceError(503);
 if(value.collectionMode!==undefined&&(value.collectionMode!=='retain'||value.status!=='collected'))throw new ServiceError(503);
 const handoverEntryId=value.handoverEntryId===undefined?null:value.handoverEntryId;
 const handedOverAt=value.handedOverAt===undefined?null:value.handedOverAt;
 if(value.status==='handed_over'){
  if(!storeId(handoverEntryId)||typeof handedOverAt!=='string'||!Number.isFinite(Date.parse(handedOverAt)))throw new ServiceError(503);
 }else if(handoverEntryId!==null||handedOverAt!==null){
  throw new ServiceError(503);
 }
 return {
  ...(value.collectionMode==='retain'?{collectionMode:'retain' as const}:{}),
  orderId:value.orderId,
  captainPersonId:value.captainPersonId,
  storeId:value.storeId,
  currency:value.currency,
  amountMinor:value.amountMinor,
  status:value.status,
  collectEntryId:value.collectEntryId,
  collectedAt:value.collectedAt,
  handoverEntryId:handoverEntryId as number|null,
  handedOverAt:handedOverAt as string|null,
 };
}

export function parseCodCustodyRecords(value:unknown):CodCustodyRecord[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCodCustodyRecord);
 if(new Set(rows.map(r=>r.orderId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}

export function parseCaptainCodCustodySummary(value:unknown):CaptainCodCustodySummary{
 if(!record(value)||Array.isArray(value)||
  !Array.isArray(value.balances)||!Array.isArray(value.pendingOrders)||!Array.isArray(value.records))throw new ServiceError(503);
 const discrepancies=parseCodDiscrepancies(value.discrepancies);
 const balances:CodCurrencyBalance[]=value.balances.map(b=>{
  if(!record(b)||Array.isArray(b)||typeof b.currency!=='string'||!/^[A-Z]{3}$/.test(b.currency)||!nonnegativeMinor(b.balanceMinor))throw new ServiceError(503);
  return {currency:b.currency,balanceMinor:b.balanceMinor};
 });
 const pendingOrders:CodPendingOrder[]=value.pendingOrders.map(p=>{
  if(!record(p)||Array.isArray(p)||!storeId(p.orderId)||!storeId(p.storeId)||typeof p.currency!=='string'||!/^[A-Z]{3}$/.test(p.currency)||!storeId(p.totalMinor))throw new ServiceError(503);
  return {orderId:p.orderId,storeId:p.storeId,currency:p.currency,totalMinor:p.totalMinor};
 });
 const records=parseCodCustodyRecords(value.records);
 if(value.coverage===undefined)return {balances,pendingOrders,records,discrepancies};
 if(!Array.isArray(value.coverage))throw new ServiceError(503);
 const coverage=value.coverage.map(b=>{
  if(!record(b)||Array.isArray(b)||typeof b.currency!=='string'||!/^[A-Z]{3}$/.test(b.currency)||
   !nonnegativeMinor(b.availableMinor)||!nonnegativeMinor(b.reservedMinor))throw new ServiceError(503);
  return {currency:b.currency,availableMinor:b.availableMinor,reservedMinor:b.reservedMinor};
 });
 if(new Set(coverage.map(b=>b.currency)).size!==coverage.length)throw new ServiceError(503);
 return {balances,pendingOrders,records,coverage,discrepancies};
}

export function parseLedgerAccountReconciliation(value:unknown,id:number):import('./contracts').LedgerAccountReconciliation {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==7||value.accountId!==id||
    typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency))throw new ServiceError(503);
 const integer=(v:unknown):bigint=>{
  if(typeof v!=='string'||v.length>100||!/^(0|-?[1-9][0-9]*)$/.test(v))throw new ServiceError(503);
  return BigInt(v);
 };
 const recorded=integer(value.recordedMinor),posted=integer(value.postedMinor),difference=integer(value.differenceMinor);
 const mismatches=integer(value.currencyMismatchCount);
 const status=mismatches>0n?'currency_mismatch':difference!==0n?'balance_mismatch':'matched';
 if(mismatches<0n||recorded-posted!==difference||value.status!==status)throw new ServiceError(503);
 return {accountId:id,currency:value.currency,recordedMinor:String(recorded),postedMinor:String(posted),
  differenceMinor:String(difference),currencyMismatchCount:String(mismatches),status};
}

export function parseLedgerEntryReconciliation(value:unknown,id:number):import('./contracts').LedgerEntryReconciliation {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==7||value.entryId!==id||
  typeof value.currency!=='string'||!/^[A-Z]{3}$/.test(value.currency))throw new ServiceError(503);
 const integer=(v:unknown):bigint=>{
  if(typeof v!=='string'||v.length>100||!/^(0|[1-9][0-9]*)$/.test(v))throw new ServiceError(503);
  return BigInt(v);
 };
 const debit=integer(value.debitMinor),credit=integer(value.creditMinor),count=integer(value.postingCount);
 const mismatches=integer(value.currencyMismatchCount);
 const status=mismatches>0n?'currency_mismatch':count<2n?'missing_postings':debit!==credit||debit===0n?'unbalanced':'balanced';
 if(mismatches>count||value.status!==status)throw new ServiceError(503);
 return {entryId:id,currency:value.currency,debitMinor:String(debit),creditMinor:String(credit),
  postingCount:String(count),currencyMismatchCount:String(mismatches),status};
}

export function parseSyntheticTopupReceipt(value:unknown, provider:SyntheticProvider, reference:string):SyntheticTopupReceipt {
 if (!record(value) || Array.isArray(value) || Object.keys(value).length!==9 ||
  value.provider!==provider || value.reference!==reference || !isNonNilUuid(value.reference) ||
  !storeId(value.personId) || typeof value.currency!=='string' || !/^[A-Z]{3}$/.test(value.currency) ||
  !storeId(value.grossMinor) || !nonnegativeMinor(value.feeMinor) || !storeId(value.netMinor) ||
  value.grossMinor-value.feeMinor!==value.netMinor ||
  typeof value.status!=='string' || !['pending','failed','confirmed'].includes(value.status) ||
  (value.status==='confirmed' ? !storeId(value.entryId) : value.entryId!==null)) throw new ServiceError(503);
 return value as SyntheticTopupReceipt;
}

export function parseSyntheticWalletChange(value:unknown, requestId?:string):SyntheticWalletChangeReceipt {
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==9||
  !isNonNilUuid(value.requestId)||value.requestId!==value.requestId.toLowerCase()||
  (requestId!==undefined&&value.requestId!==requestId)||!storeId(value.personId)||
  (value.provider!=='synthetic-a'&&value.provider!=='synthetic-b')||!isNonNilUuid(value.walletReference)||
  value.walletReference!==value.walletReference.toLowerCase()||
  (value.status!=='pending'&&value.status!=='approved'&&value.status!=='rejected')||
  typeof value.reason!=='string'||Array.from(value.reason).length>500||!nonnegativeMinor(value.expectedVersion)||
  (value.status==='pending' ? value.reason!==''||value.version!==null||value.reviewedAt!==null :
   !value.reason.trim()||typeof value.reviewedAt!=='string'||!Number.isFinite(Date.parse(value.reviewedAt))||
   (value.status==='approved' ? !storeId(value.version)||value.version!==value.expectedVersion+1 : value.version!==null)))
  throw new ServiceError(503);
 return value as SyntheticWalletChangeReceipt;
}

export function parseSyntheticMerchantWalletChange(value:unknown,requestId?:string):SyntheticMerchantWalletChangeReceipt {
 if(!record(value)||Array.isArray(value)||!storeId(value.merchantId))throw new ServiceError(503);
 const {merchantId,...receipt}=value;
 return {...parseSyntheticWalletChange(receipt,requestId),merchantId};
}
