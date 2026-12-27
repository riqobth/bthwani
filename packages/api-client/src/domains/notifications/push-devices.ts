import type { ClientContext } from '../../client-context';
import type {Session} from '../identity/contracts';
import { ServiceError } from '../../service-error';
import { record } from '../../validation/primitives';

export type PushRole = 'customer' | 'merchant' | 'captain';
const idPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export function pushDeviceOperations({api,writeHeaders,bounded}:ClientContext) {
  function validId(id:string) { return idPattern.test(id) && id !== '00000000-0000-0000-0000-000000000000'; }
  return {
    registerPushDevice:(session:Session,id:string,role:PushRole,token:string)=>bounded(async(signal)=>{
      if(session.mode!=='native'||!validId(id)||!['customer','merchant','captain'].includes(role)||
        token.length<20||token.length>4096||!/^[A-Za-z0-9_:-]+$/.test(token))throw new ServiceError(400);
      const r=await api.PUT('/me/push-devices/{id}',{signal,headers:writeHeaders(session),
        params:{path:{id}},body:{role,token}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!record(r.data)||Object.keys(r.data).length!==1||r.data.state!=='registered')throw new ServiceError(503);
    }),
    removePushDevice:(session:Session,id:string)=>bounded(async(signal)=>{
      if(session.mode!=='native'||!validId(id))throw new ServiceError(400);
      const r=await api.DELETE('/me/push-devices/{id}',{signal,headers:writeHeaders(session),params:{path:{id}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!record(r.data)||Object.keys(r.data).length!==1||r.data.state!=='removed')throw new ServiceError(503);
    })
  };
}
