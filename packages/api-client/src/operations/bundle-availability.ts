import type { ClientContext } from '../client-context';
import type { Session } from '../contracts';
import { ServiceError } from '../service-error';
import { storeId } from '../validation/primitives';

export function bundleAvailabilityOperations({api,writeHeaders,bounded}:ClientContext) {
  return {
    previewBundleAvailability:(s:Session,id:number,components:{itemId:number;quantity:number}[])=>bounded(async signal=>{
      if(!storeId(id)||!Array.isArray(components)||components.length<1||components.length>50||
        components.some(c=>!c||!storeId(c.itemId)||!Number.isInteger(c.quantity)||c.quantity<1||c.quantity>10000)||
        new Set(components.map(c=>c.itemId)).size!==components.length)throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/bundle-availability/preview',{
        signal,headers:writeHeaders(s),params:{path:{id}},body:{components}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!r.data||Object.keys(r.data).length!==1||!Number.isInteger(r.data.maxBundles)||r.data.maxBundles<0||r.data.maxBundles>2147483647)throw new ServiceError(503);
      return r.data.maxBundles;
    }),
  };
}
