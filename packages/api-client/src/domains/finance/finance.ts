import {parseMerchantPayout,parseMerchantPayouts,parseMerchantPayoutDestinations,parseMerchantPayoutCancellation,validMerchantPayoutInput,validPayoutRequestId,validPayoutReview} from './payouts-validation';
import {accountingPeriodOperations} from './accounting-periods';
import {providerReconciliationOperations} from './provider-reconciliation';
import {serviceSubscriptionOperations} from './service-subscriptions';
import {captainTipOperations} from './captain-tips';
import {codDiscrepancyOperations,codReferralOperations} from './cod-discrepancies';
import type { ClientContext } from "../../client-context";
import type {SyntheticTopupInput,SyntheticWalletChangeInput,SyntheticWalletChangeReview,SyntheticMerchantPayoutInput,SyntheticPayoutReview,SyntheticProvider,ReturnPaymentEvidence,SetStoreCommissionPolicyInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import {
isValidBps,
parseAgreementConsentReceipt,
parseLedgerAccounts,
parseLedgerAccountReconciliation,
parseLedgerEntryReconciliation,
parseLedgerEntrySummaries,
parseLedgerEntrySummary,
parseSyntheticTopupReceipt,
parseSyntheticWalletChange,
parseSyntheticMerchantWalletChange,
parseMerchantAgreementVersions,
parseSyntheticAgreementPreviews,
parseCaptainCodCustodySummary,
parseCodCustodyRecord,
parseCodCustodyRecords,
parseReturnEvidenceAttestation,
parseReturnPaymentEvidence,
parseStoreCommissions,
parseStoreCommissionPolicy,
parseStoreCommissionPolicies,
parseUnsettledOrders,
parseWallets,
validReturnEvidenceVersion,
} from "./finance-validation";
import { parseMeasuredQuantity } from "../catalog/measured-quantity";
import { isNonNilUuid,storeId } from "../../validation/primitives";
import { parseMerchantStoreAgreementReadiness } from "./payment-readiness-validation";
import {parsePickupCommissionBalances,parsePickupCommissionReceipt,validPickupCommissionRequest} from './pickup-commission-validation';
import type {MerchantPickupCommissionRequest} from './contracts';
import {parseShoppingFinanceEvidence} from './shopping-finance-validation';
function validSyntheticInput(provider: unknown, reference: unknown): reference is string {
  return (provider === "synthetic-a" || provider === "synthetic-b") && isNonNilUuid(reference) && reference === reference.toLowerCase();
}
function validWalletReview(body:SyntheticWalletChangeReview & {requestId:string}):boolean {
  return !!body&&isNonNilUuid(body.requestId)&&body.requestId===body.requestId.toLowerCase()&&
    ['approve','reject'].includes(body.decision)&&typeof body.reason==='string'&&!!body.reason&&
    body.reason===body.reason.trim()&&Array.from(body.reason).length<=500&&!/\p{Cc}/u.test(body.reason);
}
export function financeOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  function shoppingPolicy(v:unknown) {
    if(!v||typeof v!=='object')throw new ServiceError(503);
    const p=v as {revision:number;initialBps:number;canPublish:boolean};
    if(!storeId(p.revision)||!Number.isInteger(p.initialBps)||p.initialBps<1||p.initialBps>10000||typeof p.canPublish!=='boolean')
      throw new ServiceError(503);
    return p;
  }
  return {
    operatorShoppingPaymentPolicy:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/operator/finance/shopping-payment-policy',{signal,headers:headers(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return shoppingPolicy(r.data);
    }),
    setShoppingPaymentPolicy:(s:Session,body:{revision:number;initialBps:number;requestId:string})=>bounded(async signal=>{
      if(!storeId(body.revision)||!Number.isInteger(body.initialBps)||body.initialBps<1||body.initialBps>10000||!isNonNilUuid(body.requestId))
        throw new ServiceError(400);
      const r=await api.PUT('/operator/finance/shopping-payment-policy',{signal,headers:writeHeaders(s),body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return shoppingPolicy(r.data);
    }),
    clearShoppingDelivery:(s:Session,id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.POST('/operator/finance/shopping-evidence/{id}/clear',{signal,headers:writeHeaders(s),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const receipt=r.data;
      if(!receipt||receipt.evidenceId!==id||!storeId(receipt.entryId))throw new ServiceError(503);
      return receipt;
    }),
    operatorShoppingFinanceEvidence:(s:Session,before?:number,state?:'policy_required')=>bounded(async signal=>{
      if((before!==undefined&&!storeId(before))||(state!==undefined&&state!=='policy_required'))throw new ServiceError(400);
      const r=await api.GET('/operator/finance/shopping-evidence',{
        signal,headers:headers(s),params:{query:{...(before===undefined?{}:{before}),...(state===undefined?{}:{state})}},
      });
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseShoppingFinanceEvidence(r.data,before,state);
    }),
    operatorLedgerEntryReconciliation:(s:Session,id:number)=>bounded(async signal=>{
      if(!storeId(id))throw new ServiceError(400);
      const r=await api.GET('/operator/ledger/entries/{id}/reconciliation',{
        signal,headers:writeHeaders(s),params:{path:{id}}
      });
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseLedgerEntryReconciliation(r.data,id);
    }),
    operatorAgreementPreview: (s:Session,id:number,totalMinor:number) =>
      bounded(async signal=>{
        if(!storeId(id)||!Number.isSafeInteger(totalMinor)||totalMinor<0)throw new ServiceError(400);
        const r=await api.GET('/operator/stores/{id}/agreement-preview',{
          signal,headers:writeHeaders(s),params:{path:{id},query:{totalMinor}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parseSyntheticAgreementPreviews(r.data,id,totalMinor);
      }),
    wallet: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/wallet", {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseWallets(r.data);
      }),
    merchantPickupCommission: (s: Session) =>
      bounded(async signal => {
        const r=await api.GET("/merchant/pickup-commission",{signal,cache:"no-store",headers:writeHeaders(s)});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parsePickupCommissionBalances(r.data);
      }),
    remitMerchantPickupCommission: (s:Session,body:MerchantPickupCommissionRequest) =>
      bounded(async signal => {
        if(!validPickupCommissionRequest(body))throw new ServiceError(400);
        const r=await api.POST("/merchant/pickup-commission",{signal,headers:writeHeaders(s),body});
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parsePickupCommissionReceipt(r.data,body);
      }),
    merchantWallets: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/merchant/wallets", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseWallets(r.data);
      }),
    merchantStoreAgreementReadiness: (s: Session, id: number) =>
      bounded(async signal => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/agreement-readiness", {
          signal, cache: "no-store", headers: writeHeaders(s), params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMerchantStoreAgreementReadiness(r.data, id);
      }),
    merchantAgreementVersions: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/agreement-versions", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMerchantAgreementVersions(r.data, id);
      }),
    consentMerchantAgreementVersion: (
      s: Session,
      id: number,
      versionId: string,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !isNonNilUuid(versionId))
          throw new ServiceError(400);
        const r = await api.POST(
          "/stores/{id}/agreement-versions/{versionId}/consent",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, versionId } },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAgreementConsentReceipt(r.data, versionId);
      }),
    merchantPayoutDestinations:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/merchant/payout-destinations',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayoutDestinations(r.data);
    }),
    merchantPayouts:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/merchant/payouts',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayouts(r.data,true);
    }),
    cancelMerchantPayout:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!validPayoutRequestId(requestId))throw new ServiceError(400);
      const r=await api.POST('/merchant/payouts/{requestId}/cancel',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayoutCancellation(r.data,requestId);
    }),
    merchantPayout:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!validPayoutRequestId(requestId))throw new ServiceError(400);
      const r=await api.GET('/merchant/payouts/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayout(r.data,requestId);
    }),
    requestMerchantPayout:(s:Session,body:SyntheticMerchantPayoutInput)=>bounded(async signal=>{
      if(!validMerchantPayoutInput(body))throw new ServiceError(400);
      const r=await api.POST('/merchant/payouts',{signal,headers:writeHeaders(s),body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseMerchantPayout(r.data,body.requestId);
      if(saved.provider!==body.provider||saved.currency!==body.currency||saved.amountMinor!==body.amountMinor||saved.bindingVersion!==body.bindingVersion)throw new ServiceError(503);
      return saved;
    }),
    operatorPayouts:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/operator/payouts',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayouts(r.data,false);
    }),
    operatorPayout:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!validPayoutRequestId(requestId))throw new ServiceError(400);
      const r=await api.GET('/operator/payouts/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseMerchantPayout(r.data,requestId);
    }),
    reviewPayout:(s:Session,requestId:string,body:SyntheticPayoutReview)=>bounded(async signal=>{
      if(!validPayoutRequestId(requestId)||!validPayoutReview(body))throw new ServiceError(400);
      const r=await api.POST('/operator/payouts/{requestId}/review',{signal,headers:writeHeaders(s),params:{path:{requestId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseMerchantPayout(r.data,requestId);
      if(saved.reason!==body.reason||(body.decision==='reject'?saved.status!=='rejected':
        !['approved','confirmed','failed'].includes(saved.status)))throw new ServiceError(503);
      return saved;
    }),
    reconcilePayout:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!validPayoutRequestId(requestId))throw new ServiceError(400);
      const r=await api.POST('/operator/payouts/{requestId}/reconcile',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseMerchantPayout(r.data,requestId);
      if(!['approved','confirmed','failed'].includes(saved.status))throw new ServiceError(503);
      return saved;
    }),
    requestWalletChange: (s:Session, body:SyntheticWalletChangeInput) => bounded(async signal=>{
      if(!body||!validSyntheticInput(body.provider,body.requestId)||!validSyntheticInput(body.provider,body.walletReference))
        throw new ServiceError(400);
      const r=await api.POST('/me/wallet-changes',{signal,headers:writeHeaders(s),body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticWalletChange(r.data,body.requestId);
      if(saved.provider!==body.provider||saved.walletReference!==body.walletReference)throw new ServiceError(503);
      return saved;
    }),
    customerWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/me/wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticWalletChange(r.data,requestId);
    }),
    customerWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/me/wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticWalletChange(v));
      if(rows.length>2||new Set(rows.map(v=>v.provider)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    operatorWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/operator/wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticWalletChange(v));
      if(rows.some(v=>v.status!=='pending')||new Set(rows.map(v=>v.requestId)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    operatorWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/operator/wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticWalletChange(r.data,requestId);
    }),
    reviewWalletChange:(s:Session,body:SyntheticWalletChangeReview & {requestId:string})=>bounded(async signal=>{
      if(!validWalletReview(body))throw new ServiceError(400);
      const r=await api.POST('/operator/wallet-changes/{requestId}/review',{
       signal,headers:writeHeaders(s),params:{path:{requestId:body.requestId}},body:{decision:body.decision,reason:body.reason}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticWalletChange(r.data,body.requestId);
      if(saved.status!==(body.decision==='approve'?'approved':'rejected')||saved.reason!==body.reason)throw new ServiceError(503);
      return saved;
    }),
    requestMerchantWalletChange:(s:Session,body:SyntheticWalletChangeInput)=>bounded(async signal=>{
      if(!body||!validSyntheticInput(body.provider,body.requestId)||!validSyntheticInput(body.provider,body.walletReference))throw new ServiceError(400);
      const r=await api.POST('/merchant/wallet-changes',{signal,headers:writeHeaders(s),body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticMerchantWalletChange(r.data,body.requestId);
      if(saved.provider!==body.provider||saved.walletReference!==body.walletReference)throw new ServiceError(503);
      return saved;
    }),
    merchantWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/merchant/wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticMerchantWalletChange(r.data,requestId);
    }),
    merchantWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/merchant/wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticMerchantWalletChange(v));
      if(rows.length>2||new Set(rows.map(v=>v.provider)).size!==rows.length||new Set(rows.map(v=>v.merchantId)).size>1)throw new ServiceError(503);
      return rows;
    }),
    operatorMerchantWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/operator/merchant-wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticMerchantWalletChange(v));
      if(rows.some(v=>v.status!=='pending')||new Set(rows.map(v=>v.requestId)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    operatorMerchantWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/operator/merchant-wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticMerchantWalletChange(r.data,requestId);
    }),
    reviewMerchantWalletChange:(s:Session,body:SyntheticWalletChangeReview & {requestId:string})=>bounded(async signal=>{
      if(!validWalletReview(body))throw new ServiceError(400);
      const r=await api.POST('/operator/merchant-wallet-changes/{requestId}/review',{
       signal,headers:writeHeaders(s),params:{path:{requestId:body.requestId}},body:{decision:body.decision,reason:body.reason}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticMerchantWalletChange(r.data,body.requestId);
      if(saved.status!==(body.decision==='approve'?'approved':'rejected')||saved.reason!==body.reason)throw new ServiceError(503);
      return saved;
    }),
    requestCaptainWalletChange:(s:Session,body:SyntheticWalletChangeInput)=>bounded(async signal=>{
      if(!body||!validSyntheticInput(body.provider,body.requestId)||!validSyntheticInput(body.provider,body.walletReference))throw new ServiceError(400);
      const r=await api.POST('/captain/wallet-changes',{signal,headers:writeHeaders(s),body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticWalletChange(r.data,body.requestId);
      if(saved.provider!==body.provider||saved.walletReference!==body.walletReference)throw new ServiceError(503);
      return saved;
    }),
    captainWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/captain/wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticWalletChange(r.data,requestId);
    }),
    captainWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/captain/wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticWalletChange(v));
      if(rows.length>2||new Set(rows.map(v=>v.provider)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    operatorCaptainWalletChanges:(s:Session)=>bounded(async signal=>{
      const r=await api.GET('/operator/captain-wallet-changes',{signal,headers:writeHeaders(s)});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data))throw new ServiceError(503);
      const rows=r.data.map(v=>parseSyntheticWalletChange(v));
      if(rows.some(v=>v.status!=='pending')||new Set(rows.map(v=>v.requestId)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    operatorCaptainWalletChange:(s:Session,requestId:string)=>bounded(async signal=>{
      if(!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase())throw new ServiceError(400);
      const r=await api.GET('/operator/captain-wallet-changes/{requestId}',{signal,headers:writeHeaders(s),params:{path:{requestId}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      return parseSyntheticWalletChange(r.data,requestId);
    }),
    reviewCaptainWalletChange:(s:Session,body:SyntheticWalletChangeReview & {requestId:string})=>bounded(async signal=>{
      if(!validWalletReview(body))throw new ServiceError(400);
      const r=await api.POST('/operator/captain-wallet-changes/{requestId}/review',{
       signal,headers:writeHeaders(s),params:{path:{requestId:body.requestId}},body:{decision:body.decision,reason:body.reason}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const saved=parseSyntheticWalletChange(r.data,body.requestId);
      if(saved.status!==(body.decision==='approve'?'approved':'rejected')||saved.reason!==body.reason)throw new ServiceError(503);
      return saved;
    }),
    reconcileSyntheticTopup: (s: Session, body: SyntheticTopupInput) =>
      bounded(async signal => {
        if (!body || !validSyntheticInput(body.provider, body.reference)) throw new ServiceError(400);
        const r = await api.POST("/operator/wallets/reconcile", {
          signal, headers: writeHeaders(s), body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseSyntheticTopupReceipt(r.data, body.provider, body.reference);
      }),
    customerSyntheticTopup: (s: Session, provider: SyntheticProvider, reference: string) =>
      bounded(async signal => {
        if (!validSyntheticInput(provider, reference)) throw new ServiceError(400);
        const r = await api.GET("/me/wallet-topups/{provider}/{reference}", {
          signal, headers: writeHeaders(s), params: {path: {provider, reference}},
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseSyntheticTopupReceipt(r.data, provider, reference);
      }),
    operatorLedgerAccountReconciliation: (s: Session, id:number) =>
      bounded(async(signal)=>{
        if(!storeId(id))throw new ServiceError(400);
        const r=await api.GET("/operator/ledger/accounts/{id}/reconciliation",{
          signal,headers:headers(s),params:{path:{id}},
        });
        if(!r.response.ok)throw new ServiceError(r.response.status);
        return parseLedgerAccountReconciliation(r.data,id);
      }),
    operatorLedgerAccounts: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/ledger/accounts", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseLedgerAccounts(r.data);
      }),
    operatorLedgerEntries: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/ledger/entries", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseLedgerEntrySummaries(r.data);
      }),
    operatorStoreCommissions: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/commissions", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreCommissions(r.data);
      }),
    operatorCommissionPolicies: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/commission-policies", {signal, headers: writeHeaders(s)});
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStoreCommissionPolicies(r.data);
      }),
    setStoreCommissionPolicy: (
      s: Session,
      id: number,
      body: SetStoreCommissionPolicyInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !body || !isValidBps(body.commissionBps) ||
          !Number.isSafeInteger(body.revision) || body.revision < 0 ||
          !isNonNilUuid(body.requestId) || body.requestId !== body.requestId.toLowerCase())
          throw new ServiceError(400);
        const r = await api.PUT("/operator/stores/{id}/commission-policy", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseStoreCommissionPolicy(r.data);
        if (saved.storeId !== id || saved.commissionBps !== body.commissionBps || !saved.canManage ||
          (saved.revision !== body.revision && saved.revision !== body.revision + 1))
          throw new ServiceError(503);
        return saved;
      }),
    operatorReturnPaymentEvidence: (
      s: Session,
      before?: { orderId: number; itemId: number },
      includeAttestation = false,
    ) =>
      bounded(async (signal) => {
        if (before && (!storeId(before.orderId) || !storeId(before.itemId)))
          throw new ServiceError(400);
        const r = await api.GET("/operator/returns/payment-evidence", {
          signal,
          headers: headers(s),
          params: {
            query: {
              ...(before ? { beforeOrder: before.orderId, beforeItem: before.itemId } : {}),
              ...(includeAttestation ? { includeAttestation: true } : {}),
              includeCoupon: true,
            },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseReturnPaymentEvidence(r.data, true);
        if (
          before &&
          page.items.some(
            (row) =>
              row.orderId === before.orderId && row.itemId === before.itemId,
          )
        )
          throw new ServiceError(503);
        return page;
      }),
    attestReturnPaymentEvidence: (
      s: Session,
      id: number,
      itemId: number,
      version: string,
      couponReviewed = false,
      measuredQuantity?: NonNullable<ReturnPaymentEvidence["measuredQuantity"]>,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          (couponReviewed && measuredQuantity !== undefined) ||
          !validReturnEvidenceVersion(version)
        )
          throw new ServiceError(400);
        const r = await api.PUT(
          "/operator/returns/{id}/items/{itemId}/evidence-attestation",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, itemId } },
            body: { version, ...(couponReviewed ? { couponReviewed: true as const } : {}),
              ...(measuredQuantity === undefined ? {} : { measuredQuantity: parseMeasuredQuantity(measuredQuantity,400) }) },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseReturnEvidenceAttestation(r.data);
        if (receipt.version !== version || receipt.state !== "recorded")
          throw new ServiceError(503);
        return receipt;
      }),
    operatorUnsettledOrders: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/orders/unsettled", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseUnsettledOrders(r.data);
      }),
    operatorSettlementReceipt: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/operator/orders/{id}/settle", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseLedgerEntrySummary(r.data);
        if (saved.referenceType !== "order_settle" || saved.referenceId !== id)
          throw new ServiceError(503);
        return saved;
      }),
    settleOperatorOrder: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.POST("/operator/orders/{id}/settle", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseLedgerEntrySummary(r.data);
        if (saved.referenceType !== "order_settle" || saved.referenceId !== id)
          throw new ServiceError(503);
        return saved;
      }),
    captainCodCustody: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/captain/cod-custody", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainCodCustodySummary(r.data);
      }),
    recordCaptainCodCollection: (s: Session, id: number, requestId: string, netCashMinor: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !isNonNilUuid(requestId) || !storeId(netCashMinor)) throw new ServiceError(400);
        const r = await api.POST("/captain/deliveries/{id}/cod-collect", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: { requestId, netCashMinor },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCodCustodyRecord(r.data);
        if (saved.orderId !== id || saved.amountMinor !== netCashMinor) throw new ServiceError(503);
        return saved;
      }),
    operatorCodCustody: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/cod-custody", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCodCustodyRecords(r.data);
      }),
    settleOperatorCodHandover: (s: Session, id: number, requestId: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !isNonNilUuid(requestId)) throw new ServiceError(400);
        const r = await api.POST("/operator/cod-custody/{id}/handover", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: { requestId },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCodCustodyRecord(r.data);
        if (saved.orderId !== id || saved.status !== "handed_over")
          throw new ServiceError(503);
        return saved;
      }),
    ...accountingPeriodOperations(context),
    ...providerReconciliationOperations(context),
    ...serviceSubscriptionOperations(context),
    ...captainTipOperations(context),
    ...codDiscrepancyOperations(context),
    ...codReferralOperations(context),
  };
}
