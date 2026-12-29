import type {DraftProfile,StoreAvailability} from '@bthwani/api-client';

export type IntakeAction='details'|'review'|'operations'|'hours'|'delivery'|'suspended'|'offers'|'stock'|'orderability';
export type IntakeReadiness={suspended:boolean;contactOnly:boolean;enabled:boolean;saleable:boolean;orderable:boolean};

// Each fact has its own owner. Customer-specific eligibility is checked at checkout.
export function storeIntakeStatus(
 profile:Pick<DraftProfile,'stage'>|null,
 availability:Pick<StoreAvailability,'acceptingOrders'|'scheduleEnabled'|'openNow'|'pickupEnabled'|'deliveryEnabled'|'serviceAreas'>|null,
 readiness:IntakeReadiness|null,
):{actions:IntakeAction[];complete:boolean;orderable:boolean}{
 const actions:IntakeAction[]=[];
 if(profile?.stage==='draft')actions.push('details');
 if(profile?.stage==='submitted')actions.push('review');
 if(profile?.stage==='published'&&readiness?.suspended)actions.push('suspended');
 if(profile?.stage==='published'&&availability&&!readiness?.suspended&&!readiness?.contactOnly){
  if(!availability.acceptingOrders)actions.push('operations');
  if(availability.scheduleEnabled&&!availability.openNow)actions.push('hours');
  if(!availability.pickupEnabled&&!(availability.deliveryEnabled&&availability.serviceAreas.length>0))actions.push('delivery');
 }
 if(profile?.stage==='published'&&readiness&&!readiness.suspended&&!readiness.contactOnly){
  if(!readiness.enabled)actions.push('offers');
  else if(!readiness.saleable)actions.push('stock');
  else if(!readiness.orderable&&availability?.acceptingOrders&&availability.openNow)actions.push('orderability');
 }
 const complete=!!profile&&!!availability&&!!readiness;
 return {actions,complete,orderable:complete&&profile?.stage==='published'&&readiness?.orderable===true&&actions.length===0};
}
