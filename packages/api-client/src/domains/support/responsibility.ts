import type {components} from '../../generated/api.generated';
import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isTimestamp,nonnegativeMinor,record,storeId,trimmedText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type Schemas=components['schemas'];
export type SupportResponsibilityEvidence=Schemas['SupportResponsibilityEvidence'];
export type SupportResponsibilityReview=Schemas['SupportResponsibilityReview'];
export type SupportResponsibilityPage=Schemas['SupportResponsibilityPage'];
export type SupportResponsibilityCommand=Schemas['SupportResponsibilityCommand'];
export type SupportResponsibilityQueue=Schemas['SupportResponsibilityQueue'];
export type ResponsibilityProposal=SupportResponsibilityCommand['proposal'];

const proposals:readonly ResponsibilityProposal[]=['unresolved','store','captain','platform'];
const version=(v:unknown):v is string=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
const exact=(v:unknown,keys:readonly string[]):v is Record<string,unknown>=>
 record(v)&&!Array.isArray(v)&&Object.keys(v).length===keys.length&&keys.every(k=>Object.hasOwn(v,k));
const oneOf=(v:unknown,values:readonly string[])=>typeof v==='string'&&values.includes(v);
const nullable=(v:unknown,check:(x:unknown)=>boolean)=>v===null||check(v);
const text=(v:unknown,max:number)=>{try{return !!trimmedText(v,max,503)}catch{return false}};
const invalid=():never=>{throw new ServiceError(503)};

function evidence(v:unknown,orderId:number,itemId:number|null):SupportResponsibilityEvidence {
 if(!exact(v,['commerce','fulfillment','commission']))return invalid();
 const c=v.commerce,f=v.fulfillment,t=v.commission;
 if(!exact(c,['order','report','returns','returnsTruncated'])||!exact(f,['stage','captainId','events','eventsTruncated'])||
  !exact(t,['source','agreementId']))return invalid();
 const o=c.order,r=c.report;
 if(!exact(o,['id','storeId','status','method','source','revision'])||o.id!==orderId||!storeId(o.storeId)||
  !storeId(o.revision)||!oneOf(o.status,['pending','accepted','ready','completed','cancelled','rejected'])||
  !nullable(o.method,x=>oneOf(x,['pickup','delivery']))||!nullable(o.source,x=>oneOf(x,['store','bthwani']))||
  (r!==null&&(!exact(r,['reason','submittedAt','acknowledgedAt'])||!oneOf(r.reason,['missing_item','wrong_item','damaged_item'])||
   !isTimestamp(r.submittedAt)||!nullable(r.acknowledgedAt,isTimestamp)))||
  !Array.isArray(c.returns)||c.returns.length>50||typeof c.returnsTruncated!=='boolean'||(c.returnsTruncated&&c.returns.length!==50)||
  !nullable(f.stage,x=>oneOf(x,['withdrawn','offered','assigned','authorized','picked_up','delivered']))||
  !nullable(f.captainId,storeId)||!Array.isArray(f.events)||f.events.length>100||typeof f.eventsTruncated!=='boolean'||
  (f.eventsTruncated&&f.events.length!==100)||!oneOf(t.source,['missing','preview_default','preview_configured','preview_agreement'])||
  !nullable(t.agreementId,isNonNilUuid)||(t.source==='preview_agreement')!==(t.agreementId!==null))return invalid();
 let previous=0;
 for(const row of c.returns){
  if(!exact(row,['itemId','quantity','receivedAt','receivedBy','condition','inspectedAt','inspectedBy'])||
   !storeId(row.itemId)||row.itemId<=previous||(itemId!==null&&row.itemId!==itemId)||!storeId(row.quantity)||row.quantity>10000||
   !isTimestamp(row.receivedAt)||!storeId(row.receivedBy)||!nullable(row.condition,x=>oneOf(x,['damaged','different_item','apparently_intact','inconclusive']))||
   !nullable(row.inspectedAt,isTimestamp)||!nullable(row.inspectedBy,storeId)||
   (row.condition===null)!==(row.inspectedAt===null)||(row.condition===null)!==(row.inspectedBy===null))return invalid();
  previous=row.itemId;
 }
 let last=Number.MAX_SAFE_INTEGER+1;
 for(const e of f.events){
  if(!exact(e,['revision','actorId','action','recordedAt'])||!storeId(e.revision)||e.revision>=last||
   !storeId(e.actorId)||!text(e.action,64)||!isTimestamp(e.recordedAt))return invalid();
  last=e.revision;
 }
 return v as unknown as SupportResponsibilityEvidence;
}

function review(v:unknown,caseId:number,orderId:number,itemId:number|null):SupportResponsibilityReview {
 if(!exact(v,['id','caseId','revision','actorId','proposal','reason','referred','evidenceVersion','evidence','createdAt'])||
  !storeId(v.id)||v.caseId!==caseId||!storeId(v.revision)||!storeId(v.actorId)||!oneOf(v.proposal,proposals)||
  !text(v.reason,1000)||typeof v.referred!=='boolean'||!version(v.evidenceVersion)||!isTimestamp(v.createdAt))return invalid();
 evidence(v.evidence,orderId,itemId);
 return v as unknown as SupportResponsibilityReview;
}
export function supportResponsibilityOperations({api,writeHeaders,bounded}:ClientContext){
 function ids(id:number,before?:number){if(!storeId(id)||(before!==undefined&&!storeId(before)))throw new ServiceError(400)}
 return {
  supportResponsibility:(s:Session,id:number,before?:number)=>bounded(async(signal):Promise<SupportResponsibilityPage>=>{
   ids(id,before);
   const r=await api.GET('/operator/support/cases/{id}/responsibility',{signal,headers:writeHeaders(s),params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!exact(v,['caseId','orderId','itemId','evidenceVersion','evidence','currentRevision','items','more'])||v.caseId!==id||
    !storeId(v.orderId)||!nullable(v.itemId,storeId)||!version(v.evidenceVersion)||!nonnegativeMinor(v.currentRevision)||
    !Array.isArray(v.items)||v.items.length>10||typeof v.more!=='boolean'||(v.more&&v.items.length!==10))return invalid();
   const itemId=v.itemId as number|null;
   evidence(v.evidence,v.orderId,itemId);
   const rows=v.items.map(x=>review(x,id,v.orderId as number,itemId));
   if((before===undefined&&v.currentRevision>0&&rows[0]?.revision!==v.currentRevision)||
    rows.some((x,i)=>x.revision>Number(v.currentRevision)||(before!==undefined&&x.revision>=before)||(i>0&&rows[i-1]?.revision!==x.revision+1)))return invalid();
   return v as unknown as SupportResponsibilityPage;
  }),
  recordSupportResponsibility:(s:Session,id:number,orderId:number,itemId:number|null,command:SupportResponsibilityCommand)=>bounded(async(signal)=>{
   ids(id);ids(orderId);
   if((itemId!==null&&!storeId(itemId))||!isNonNilUuid(command.requestId)||command.requestId!==command.requestId.toLowerCase()||
    !nonnegativeMinor(command.expectedRevision)||command.expectedRevision===Number.MAX_SAFE_INTEGER||!version(command.evidenceVersion)||
    !proposals.includes(command.proposal)||typeof command.referred!=='boolean')throw new ServiceError(400);
   trimmedText(command.reason,1000,400);
   const r=await api.POST('/operator/support/cases/{id}/responsibility',{signal,headers:writeHeaders(s),params:{path:{id}},body:command});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const saved=review(r.data,id,orderId,itemId);
   if(saved.revision!==command.expectedRevision+1||saved.evidenceVersion!==command.evidenceVersion||
    saved.proposal!==command.proposal||saved.reason!==command.reason||saved.referred!==command.referred)return invalid();
   return saved;
  }),
  supportResponsibilityQueue:(s:Session,before?:number)=>bounded(async(signal):Promise<SupportResponsibilityQueue>=>{
   if(before!==undefined)ids(before);
   const r=await api.GET('/operator/support/responsibility-queue',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!exact(v,['items','more'])||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||(v.more&&v.items.length!==50))return invalid();
   let last=before??Number.MAX_SAFE_INTEGER+1;
   for(const row of v.items){
    if(!exact(row,['id','caseId','orderId','revision','proposal','createdAt'])||!storeId(row.id)||row.id>=last||
     !storeId(row.caseId)||!storeId(row.orderId)||!storeId(row.revision)||!oneOf(row.proposal,proposals)||!isTimestamp(row.createdAt))return invalid();
    last=row.id;
   }
   return v as unknown as SupportResponsibilityQueue;
  })
 };
}
