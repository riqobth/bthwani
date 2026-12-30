import {validQuantityOffer} from './quantity-validation';
import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {PublicCampaignDetail,PublicCampaignPage,StoreMarketingCampaign,OperatorMarketingCampaign,FeaturedMarketingCampaign,MarketingResults,MarketingDays,CreateMarketingCampaignInput,SetMarketingCampaignStateInput} from './contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

const validTime=(v:unknown)=>typeof v==='string'&&Number.isFinite(Date.parse(v));
export function parseStoreMarketingCampaign(v:unknown):StoreMarketingCampaign {
 if(!record(v)||!storeId(v.id)||!storeId(v.storeId)||!storeId(v.couponId)||!storeId(v.revision)||
  typeof v.title!=='string'||!v.title.length||v.title.length>80||!validTime(v.startsAt)||!validTime(v.endsAt)||
  Date.parse(String(v.endsAt))<=Date.parse(String(v.startsAt))||typeof v.enabled!=='boolean'||
  typeof v.platformOptIn!=='boolean'||typeof v.featured!=='boolean'||v.featured&&!v.platformOptIn||
  !amount(v.spentMinor)||
  ((v.budgetCapMinor!==undefined)!==(v.budgetCurrency!==undefined))||
  (v.budgetCapMinor!==undefined&&(!storeId(v.budgetCapMinor)||typeof v.budgetCurrency!=='string'||!/^[A-Z]{3}$/.test(v.budgetCurrency)))||
  (v.budgetExhaustedAt!==undefined&&!validTime(v.budgetExhaustedAt)))throw new ServiceError(503);
 return v as StoreMarketingCampaign;
}
const campaign=parseStoreMarketingCampaign;
function operatorCampaign(v:unknown):OperatorMarketingCampaign {
 const c=campaign(v);
 if(!record(v)||typeof v.eligibleNow!=='boolean'||v.eligibleNow&&(!c.enabled||!c.platformOptIn)||typeof v.storeName!=='string'||!v.storeName.length)throw new ServiceError(503);
 return {...c,storeName:v.storeName,eligibleNow:v.eligibleNow};
}
function featured(v:unknown):FeaturedMarketingCampaign {
 if(!record(v)||!storeId(v.id)||!storeId(v.storeId)||typeof v.storeName!=='string'||!v.storeName.length||
  typeof v.title!=='string'||!v.title.length||typeof v.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(v.code)||
  !validTime(v.endsAt)||Object.keys(v).length!==6)throw new ServiceError(503);
 return v as FeaturedMarketingCampaign;
}
function publicDetail(v:unknown):PublicCampaignDetail {
 if(!record(v)||!storeId(v.id)||!storeId(v.storeId)||typeof v.storeName!=='string'||!v.storeName.length||
  typeof v.title!=='string'||!v.title.length||typeof v.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(v.code)||
  (v.discountType!=='fixed_minor'&&v.discountType!=='percent_bps'&&v.discountType!=='buy_x_get_y')||!storeId(v.discountValue)||
  (v.discountType==='fixed_minor'?(typeof v.currency!=='string'||!/^[A-Z]{3}$/.test(v.currency)):
   (v.currency!==null||v.discountValue>10000))||
  typeof v.minSubtotalMinor!=='number'||!Number.isSafeInteger(v.minSubtotalMinor)||v.minSubtotalMinor<0||
  !validTime(v.startsAt)||!validTime(v.endsAt)||Date.parse(String(v.endsAt))<=Date.parse(String(v.startsAt))||
  typeof v.firstOrderOnly!=='boolean'||
  ((v.fundingSource!==undefined||v.handoverScope!==undefined)&&(v.fundingSource!=='platform'||v.handoverScope!=='pickup'||!v.firstOrderOnly))||
  Object.keys(v).length!==(v.discountType==='buy_x_get_y'?13:12)+(v.fundingSource==='platform'?2:0)||
  (v.discountType==='buy_x_get_y'&&!validQuantityOffer(v.quantityOffer)))throw new ServiceError(503);
 return v as PublicCampaignDetail;
}
const amount=(n:unknown):n is number=>typeof n==='number'&&Number.isSafeInteger(n)&&n>=0;
function results(v:unknown,days:MarketingDays,operator:boolean):MarketingResults {
 if(!record(v)||v.days!==days||!validTime(v.from)||!validTime(v.until)||
  Date.parse(String(v.until))-Date.parse(String(v.from))!==days*86400000||!Array.isArray(v.rows)||
  !v.rows.every(r=>record(r)&&storeId(r.campaignId)&&typeof r.currency==='string'&&/^[A-Z]{3}$/.test(r.currency)&&
   amount(r.completedOrders)&&amount(r.salesMinor)&&amount(r.discountMinor)&&amount(r.settledOrders)&&
   amount(r.settledMinor)&&amount(r.refundedOrders)&&amount(r.refundMinor)&&
   amount(r.linkedOrders)&&amount(r.returningCustomers)&&
   (operator?amount(r.platformRevenueMinor)&&r.platformRevenueMinor<=r.settledMinor:r.platformRevenueMinor===null)&&
   r.returningCustomers<=r.completedOrders&&
   r.refundedOrders<=r.settledOrders&&r.settledOrders<=r.completedOrders&&
   r.refundMinor<=r.settledMinor&&r.settledMinor<=r.salesMinor&&
   (r.settledOrders===0)===(r.settledMinor===0)&&(r.refundedOrders===0)===(r.refundMinor===0)))throw new ServiceError(503);
 return v as MarketingResults;
}
function list<T>(v:unknown,parse:(item:unknown)=>T):T[] {
 if(!Array.isArray(v))throw new ServiceError(503);
 return v.map(parse);
}
export function marketingOperations({api,headers,bounded}:ClientContext) {
 const id=(n:number)=>{if(!storeId(n))throw new ServiceError(400)};
 const period=(d:MarketingDays)=>{if(d!==7&&d!==30)throw new ServiceError(400)};
 return {
  storeCampaigns:(s:Session,n:number)=>bounded(async signal=>{
   id(n);const r=await api.GET('/stores/{id}/marketing/campaigns',{signal,headers:headers(s),params:{path:{id:n}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=list(r.data,campaign);if(rows.some(c=>c.storeId!==n))throw new ServiceError(503);return rows;
  }),
  createStoreCampaign:(s:Session,n:number,body:CreateMarketingCampaignInput)=>bounded(async signal=>{
   id(n);id(body.couponId);
   const r=await api.POST('/stores/{id}/marketing/campaigns',{signal,headers:headers(s),params:{path:{id:n}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=campaign(r.data);if(c.storeId!==n||c.couponId!==body.couponId)throw new ServiceError(503);return c;
  }),
  setStoreCampaign:(s:Session,n:number,campaignId:number,body:SetMarketingCampaignStateInput)=>bounded(async signal=>{
   id(n);id(campaignId);id(body.revision);
   const r=await api.POST('/stores/{id}/marketing/campaigns/{campaignId}/state',{signal,headers:headers(s),params:{path:{id:n,campaignId}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=campaign(r.data);if(c.storeId!==n||c.id!==campaignId||c.revision!==body.revision+1)throw new ServiceError(503);return c;
  }),
  operatorCampaigns:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/marketing/campaigns',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return list(r.data,operatorCampaign);
  }),
  featureCampaign:(s:Session,campaignId:number,revision:number,isFeatured:boolean)=>bounded(async signal=>{
   id(campaignId);id(revision);
   const r=await api.POST('/operator/marketing/campaigns/{campaignId}/feature',{signal,headers:headers(s),params:{path:{campaignId}},body:{revision,featured:isFeatured}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const c=campaign(r.data);if(c.id!==campaignId||c.revision!==revision+1)throw new ServiceError(503);return c;
  }),
  storeMarketingResults:(s:Session,n:number,days:MarketingDays)=>bounded(async signal=>{
   id(n);period(days);
   const r=await api.GET('/stores/{id}/marketing/results',{signal,headers:headers(s),params:{path:{id:n},query:{days}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return results(r.data,days,false);
  }),
  operatorMarketingResults:(s:Session,days:MarketingDays)=>bounded(async signal=>{
   period(days);const r=await api.GET('/operator/marketing/results',{signal,headers:headers(s),params:{query:{days}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return results(r.data,days,true);
  }),
  publicCampaignPage:(before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/public/marketing/campaigns/page',{signal,params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!v||!Array.isArray(v.items)||v.items.length>24||(v.nextBefore!==null&&!storeId(v.nextBefore)))throw new ServiceError(503);
   const items=v.items.map(publicDetail);
   if(items.some((item,i)=>{const prev=items[i-1];return prev!==undefined&&item.id>=prev.id;})||(before!==undefined&&items.some(item=>item.id>=before))||
    (v.nextBefore!==null&&(items.length!==24||items.at(-1)?.id!==v.nextBefore)))throw new ServiceError(503);
   return {items,nextBefore:v.nextBefore} satisfies PublicCampaignPage;
  }),
  publicCampaignDetail:(store:number,campaignId:number,marketplace:boolean)=>bounded(async signal=>{
   id(store);id(campaignId);
   const r=await api.GET('/public/stores/{id}/marketing/campaigns/{campaignId}',{
    signal,params:{path:{id:store,campaignId},query:{marketplace}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=publicDetail(r.data);
   if(value.id!==campaignId||value.storeId!==store)throw new ServiceError(503);
   return value;
  }),
  featuredCampaigns:()=>bounded(async signal=>{
   const r=await api.GET('/public/marketing/campaigns',{signal});
   if(!r.response.ok)throw new ServiceError(r.response.status);return list(r.data,featured);
  }),
  publicStoreCampaigns:(n:number)=>bounded(async signal=>{
   id(n);const r=await api.GET('/public/stores/{id}/marketing/campaigns',{signal,params:{path:{id:n}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=list(r.data,featured);if(rows.some(c=>c.storeId!==n))throw new ServiceError(503);return rows;
  }),
 };
}
