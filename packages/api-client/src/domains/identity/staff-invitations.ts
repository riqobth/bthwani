import type {ClientContext} from '../../client-context';
import type {Session} from './contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';
export type StaffRole=components['schemas']['StaffRole'];
export type StaffInvitation=components['schemas']['StaffInvitation'];
export type StaffPolicy=components['schemas']['StaffPolicy'];
export type StaffWorkspace=components['schemas']['StaffWorkspace'];
export type StaffInviteInput=components['schemas']['StaffInviteInput'];
export type StaffRevokeInput=components['schemas']['StaffRevokeInput'];
export type StaffClaimInput=components['schemas']['StaffClaimInput'];
export type StaffClaimPreview=components['schemas']['StaffClaimPreview'];
export type StaffInviteResult=components['schemas']['StaffInviteResult'];
export type StaffPolicyInput=components['schemas']['StaffPolicyInput'];
const roles=new Set(['manager','orders','catalog']);
const statuses=new Set(['pending','accepted','declined','revoked','expired']);
const tokenValid=(v:unknown):v is string=>typeof v==='string'&&/^[A-Za-z0-9_-]{43}$/.test(v);
const dateValid=(v:unknown)=>typeof v==='string'&&Number.isFinite(Date.parse(v));
function invitation(v:unknown):StaffInvitation{
 if(!record(v)||!isNonNilUuid(v.id)||!storeId(v.storeId)||!(v.personId===null||storeId(v.personId))||!roles.has(String(v.role))||
  !statuses.has(String(v.status))||!storeId(v.revision)||!storeId(v.accessSeconds)||!storeId(v.policyVersion)||
  !dateValid(v.issuedAt)||!dateValid(v.invitationExpiresAt)||!(v.accessExpiresAt===null||dateValid(v.accessExpiresAt)))throw new ServiceError(503);
 return v as StaffInvitation;
}
function policy(v:unknown):StaffPolicy{
 if(!record(v)||!Number.isSafeInteger(v.version)||Number(v.version)<0||!Array.isArray(v.roles)||
  v.roles.some(r=>!roles.has(String(r)))||!Number.isSafeInteger(v.maximumInvitationSeconds)||
  !Number.isSafeInteger(v.maximumAccessSeconds))throw new ServiceError(503);
 return v as StaffPolicy;
}
export function staffInvitationOperations({api,headers,contexts,bounded}:ClientContext){
 const idCheck=(id:number)=>{if(!storeId(id))throw new ServiceError(400)};
 const uuidCheck=(id:string)=>{if(!isNonNilUuid(id))throw new ServiceError(400)};
 const tokenCheck=(v:string)=>{if(!tokenValid(v))throw new ServiceError(400)};
 const read=async<T>(response:Promise<{response:Response;data?:T}>):Promise<T>=>{
  const r=await response;if(!r.response.ok)throw new ServiceError(r.response.status);
  if(r.data===undefined)throw new ServiceError(503);return r.data;
 };
 const invitations=(v:unknown)=>{if(!Array.isArray(v))throw new ServiceError(503);return v.map(invitation)};
 return {
  staffInvitations:(s:Session,id:number)=>bounded(async signal=>{
   idCheck(id);return invitations(await read(api.GET('/stores/{id}/staff-invitations',{signal,headers:headers(s),cache:'no-store',params:{path:{id}}})));
  }),
  storeStaffInvitationPolicy:(s:Session,id:number)=>bounded(async signal=>{
   idCheck(id);return policy(await read(api.GET('/stores/{id}/staff-invitation-policy',{signal,headers:headers(s),cache:'no-store',params:{path:{id}}})));
  }),
  inviteStoreStaff:(s:Session,id:number,body:StaffInviteInput)=>bounded(async signal=>{
   idCheck(id);uuidCheck(body.requestId);
   const v=await read(api.POST('/stores/{id}/staff-invitations',{signal,headers:headers(s),params:{path:{id}},body}));
   if(!record(v)||!(v.token===null||tokenValid(v.token)))throw new ServiceError(503);
   return {invitation:invitation(v.invitation),token:v.token} as StaffInviteResult;
  }),
  revokeStoreInvitation:(s:Session,id:number,invitationId:string,body:StaffRevokeInput)=>bounded(async signal=>{
   idCheck(id);uuidCheck(invitationId);uuidCheck(body.requestId);idCheck(body.expectedRevision);
   return invitation(await read(api.POST('/stores/{id}/staff-invitations/{invitationId}/revoke',{signal,headers:headers(s),params:{path:{id,invitationId}},body})));
  }),
  previewStoreInvitation:(s:Session,token:string)=>bounded(async signal=>{
   tokenCheck(token);
   const v=await read(api.POST('/identity/staff-invitations/preview',{signal,headers:headers(s),body:{token}}));
   if(!record(v)||!isNonNilUuid(v.id)||!storeId(v.storeId)||typeof v.storeName!=='string'||!roles.has(String(v.role))||
    !dateValid(v.invitationExpiresAt)||!storeId(v.accessSeconds)||!storeId(v.revision))throw new ServiceError(503);
   return v as StaffClaimPreview;
  }),
  claimStoreInvitation:(s:Session,body:StaffClaimInput)=>bounded(async signal=>{
   tokenCheck(body.token);uuidCheck(body.requestId);idCheck(body.expectedRevision);
   return invitation(await read(api.POST('/identity/staff-invitations/claim',{signal,headers:headers(s),body})));
  }),
  operatorStoreStaffPolicy:(s:Session)=>bounded(async signal=>
   policy(await read(api.GET('/operator/store-staff-policy',{signal,headers:headers(s),cache:'no-store'})))),
  publishOperatorStoreStaffPolicy:(s:Session,body:StaffPolicyInput)=>bounded(async signal=>{
   uuidCheck(body.requestId);
   return policy(await read(api.PUT('/operator/store-staff-policy',{signal,headers:headers(s),body})));
  }),
  storeWorkspaces:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/me/store-workspaces',{signal,headers:headers(s),cache:'no-store'});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const scope=r.response.headers.get('X-Merchant-Context');
   if(!scope||!/^[a-f0-9]{64}$/.test(scope)||(contexts.has(s)&&contexts.get(s)!==scope))throw new ServiceError(401);
   if(!Array.isArray(r.data)||r.data.some(v=>!storeId(v.storeId)||typeof v.name!=='string'||
    !(v.access==='owner'||roles.has(v.access))))throw new ServiceError(503);
   contexts.set(s,scope);return r.data as StaffWorkspace[];
  }),
 };
}
