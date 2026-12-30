import {useCallback} from 'react';
import type {ChangeDeliveryTracking,ProductClient,Session} from '@bthwani/api-client';
import {TrackingShareControls} from '../tracking/TrackingShareControls';

export function DeliveryTrackingShare({client,session,id,disabled,canCreate}:{client:ProductClient;session:Session;id:number;disabled:boolean;canCreate:boolean}){
 const load=useCallback(()=>client.customerDeliveryTracking(session,id),[client,session,id]);
 const change=useCallback((input:ChangeDeliveryTracking)=>client.changeCustomerDeliveryTracking(session,id,input),[client,session,id]);
 return <TrackingShareControls load={load} change={change}
  createCommand={(expectedVersion,token)=>({action:'create',expectedVersion,token})}
  revokeCommand={expectedVersion=>({action:'revoke',expectedVersion})}
  disabled={disabled} canCreate={canCreate} query="tracking" testID="delivery-tracking-share" title="مشاركة حالة التوصيل"
  description="يظهر للمستلم تقدم التوصيل فقط. تنتهي صلاحية الرابط بعد ساعة ويمكنك إلغاؤه في أي وقت."/>;
}
