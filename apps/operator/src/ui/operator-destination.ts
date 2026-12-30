import type {OperatorOrderMonitorFilters} from '@bthwani/api-client';

export type OperatorSectionView='published'|'active'|'joining'|'unsettled'|'open'|'shopping-evidence'|'expired-offers'|'unassigned-deliveries'|'service-conditions'|'order-conditions'|'cancellation-conditions'|'commissions'|'delivery-threshold-policy'|'synthetic-delivery-funding'|'delivery-funding'|'staff-policy'|'accounting-periods'|'captain-appeals';

export function operatorDestination(
 key:string,targetId?:number,storeId?:number,
 status?:OperatorOrderMonitorFilters['status'],view?:OperatorSectionView,
):string{
 if(key==='stores'&&view==='staff-policy')return '/stores?view=staff-policy';
 if(key==='stores'&&view==='delivery-threshold-policy')return '/stores?view=delivery-threshold-policy';
 if(key==='logistics'&&view==='service-conditions')return '/logistics?view=service-conditions';
 if(key==='order-monitor'&&view==='cancellation-conditions')return '/order-monitor?view=cancellation-conditions';
 if(key==='order-monitor'&&view==='order-conditions')return '/order-monitor?view=order-conditions';
 if(key==='support'&&view==='captain-appeals')return '/support?view=captain-appeals';
 if(key==='ledger'&&(view==='commissions'||view==='delivery-funding'||view==='synthetic-delivery-funding'||view==='accounting-periods')){
  const query=new URLSearchParams({view,...(storeId!==undefined?{storeId:String(storeId)}:{})});
  return `/ledger?${query}`;
 }
 if(key==='order-monitor'&&storeId!==undefined){
  const query=new URLSearchParams({storeId:String(storeId),...(status?{status}:{})});
  return `/order-monitor?${query}`;
 }
 if((key==='dispatch-monitor'||key==='order-monitor')&&targetId!==undefined)
  return `/${key}?orderId=${targetId}&open=1`;
 if(key==='dispatch-monitor'&&view==='expired-offers')return '/dispatch-monitor?status=ready&stage=expired';
 if(key==='dispatch-monitor'&&view==='unassigned-deliveries')return '/dispatch-monitor?status=ready&stage=unassigned';
 if(key==='order-monitor'&&status)return `/order-monitor?status=${status}`;
 if(key==='ledger'&&view==='shopping-evidence'){
  const query=new URLSearchParams({view,...(targetId!==undefined?{evidenceId:String(targetId)}:{})});
  return `/ledger?${query}`;
 }
 if(key==='ledger'&&storeId!==undefined)return `/ledger?storeId=${storeId}`;
 if(key==='ledger'&&targetId!==undefined)return `/ledger?orderId=${targetId}`;
 if(key==='captains'&&targetId!==undefined)return `/captains?personId=${targetId}`;
 if(key==='marketing-campaigns'&&targetId!==undefined)return `/marketing-campaigns?campaign=${targetId}`;
 if((key==='support'||key==='stores')&&targetId!==undefined)return `/${key}/${targetId}`;
 if(key==='appearance-merchant')return '/appearance/merchant';
 if((key==='stores'&&view==='published')||(key==='captains'&&(view==='active'||view==='joining'))||
    (key==='ledger'&&view==='unsettled')||(key==='support'&&view==='open'))
  return `/${key}?view=${view}`;
 return `/${key}`;
}
