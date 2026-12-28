import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {record} from '../../validation/primitives';

const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export type RecoveryFlow={id:string;csrf:string;state:'choose_method'|'sent_email'};
export type RecoverySettings={id:string;csrf:string;identityId:string;email:string};

function csrfToken(data:unknown):string{
 if(!record(data)||!record(data.ui)||!Array.isArray(data.ui.nodes))throw new ServiceError(503);
 const tokens=data.ui.nodes.filter((node:unknown)=>record(node)&&record(node.attributes)&&node.attributes.name==='csrf_token');
 const node:unknown=tokens[0];
 if(tokens.length!==1||!record(node)||!record(node.attributes)||typeof node.attributes.value!=='string'||
  !node.attributes.value||node.attributes.value.length>1024)throw new ServiceError(503);
 return node.attributes.value;
}
function browserFlow(data:unknown,id?:string):Record<string,unknown>{
 if(!record(data)||data.type!=='browser'||typeof data.id!=='string'||!uuid.test(data.id)||
  (id!==undefined&&data.id!==id))throw new ServiceError(503);
 return data;
}
function recoveryFlow(data:unknown,id?:string):RecoveryFlow{
 const flow=browserFlow(data,id);
 if(flow.state!=='choose_method'&&flow.state!=='sent_email')throw new ServiceError(503);
 return {id:flow.id as string,csrf:csrfToken(flow),state:flow.state};
}
function settingsFlow(data:unknown,id:string):RecoverySettings{
 const flow=browserFlow(data,id);
 if(flow.state!=='show_form'||!record(flow.identity)||typeof flow.identity.id!=='string'||!uuid.test(flow.identity.id)||
  !record(flow.identity.traits)||typeof flow.identity.traits.email!=='string'||
  !flow.identity.traits.email||flow.identity.traits.email.length>320)throw new ServiceError(503);
 return {id,csrf:csrfToken(flow),identityId:flow.identity.id,email:flow.identity.traits.email};
}

export function accountRecoveryOperations(context:ClientContext){
 const {mode,identityUrl,credentials,bounded}=context;
 function browser(){
  if(mode!=='browser')throw new ServiceError(400);
 }
 function validId(id:string){if(!uuid.test(id))throw new ServiceError(400)}
 async function request(path:string,signal:AbortSignal,body?:Record<string,unknown>){
  try{return await fetch(identityUrl+path,{signal,credentials,redirect:'error',method:body?'POST':'GET',
   headers:{Accept:'application/json',...(body?{'Content-Type':'application/json'}:{})},
   ...(body?{body:JSON.stringify(body)}:{})});}catch{throw new ServiceError(503)}
 }
 return {
  recoveryStart:()=>bounded(async signal=>{
   browser();
   const r=await request('/self-service/recovery/browser',signal);
   if(!r.ok)throw new ServiceError(r.status);
   return recoveryFlow(await r.json());
  }),
  recoveryRead:(id:string)=>bounded(async signal=>{
   browser();validId(id);
   const r=await request('/self-service/recovery/flows?id='+encodeURIComponent(id),signal);
   if(!r.ok)throw new ServiceError(r.status);
   return recoveryFlow(await r.json(),id);
  }),
  recoverySend:(flow:RecoveryFlow,email:string)=>bounded(async signal=>{
   browser();validId(flow.id);
   if(!flow.csrf||!email||email.length>320)throw new ServiceError(400);
   const r=await request('/self-service/recovery?flow='+encodeURIComponent(flow.id),signal,
    {method:'code',email,csrf_token:flow.csrf});
   if(!r.ok)throw new ServiceError(r.status);
   const result=recoveryFlow(await r.json(),flow.id);
   if(result.state!=='sent_email')throw new ServiceError(503);
   return result;
  }),
  recoveryVerify:(flow:RecoveryFlow,code:string)=>bounded(async signal=>{
   browser();validId(flow.id);
   if(flow.state!=='sent_email'||!flow.csrf||!/^\d{6,12}$/.test(code))throw new ServiceError(400);
   const r=await request('/self-service/recovery?flow='+encodeURIComponent(flow.id),signal,
    {method:'code',code,csrf_token:flow.csrf});
   const data:unknown=await r.json();
   // Kratos returns a browser redirect to the newly authenticated settings flow.
   // The gateway rewrites the callback to the initiating origin. Only the flow
   // identifier is used for navigation after validating the complete target.
   if(r.status===422&&record(data)&&typeof data.redirect_browser_to==='string'){
    let url:URL;
    try{url=new URL(data.redirect_browser_to)}catch{throw new ServiceError(503)}
    const id=url.searchParams.get('flow');
    if(url.origin!==identityUrl||url.username||url.password||url.hash||url.pathname!=='/settings'||
     !id||!uuid.test(id)||Array.from(url.searchParams.keys()).length!==1||url.searchParams.getAll('flow').length!==1)
     throw new ServiceError(503);
    return id;
   }
   // Invalid or used codes may be returned as a successful flow response.
   if(r.ok||r.status===400)throw new ServiceError(400);
   throw new ServiceError(r.status);
  }),
  recoverySettings:(id:string,expectedIdentityId?:string)=>bounded(async signal=>{
   browser();validId(id);
   if(expectedIdentityId!==undefined&&!uuid.test(expectedIdentityId))throw new ServiceError(400);
   const r=await request('/self-service/settings/flows?id='+encodeURIComponent(id),signal);
   if(!r.ok)throw new ServiceError(r.status);
   const settings=settingsFlow(await r.json(),id);
   if(expectedIdentityId!==undefined&&settings.identityId!==expectedIdentityId)throw new ServiceError(503);
   return settings;
  }),
  recoveryPassword:(flow:RecoverySettings,password:string)=>bounded(async signal=>{
   browser();validId(flow.id);
   if(!uuid.test(flow.identityId)||!flow.csrf||!password||password.length>1024)throw new ServiceError(400);
   const r=await request('/self-service/settings?flow='+encodeURIComponent(flow.id),signal,
    {method:'password',password,csrf_token:flow.csrf});
   if(!r.ok)throw new ServiceError(r.status);
   const data=browserFlow(await r.json(),flow.id);
   if(data.state!=='success'||!record(data.identity)||data.identity.id!==flow.identityId)
    throw new ServiceError(503);
  }),
 };
}
