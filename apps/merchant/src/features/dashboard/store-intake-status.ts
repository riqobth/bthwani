import type {DraftProfile,StoreAvailability} from '@bthwani/api-client';

export type IntakeAction='details'|'review'|'operations'|'hours'|'delivery';

// Present the saved intake facts. Checkout remains responsible for offers,
// payment and the Customer's selected location.
export function storeIntakeStatus(
 profile:Pick<DraftProfile,'stage'>|null,
 availability:Pick<StoreAvailability,'acceptingOrders'|'scheduleEnabled'|'openNow'|'pickupEnabled'|'deliveryEnabled'|'serviceAreas'>|null,
):{actions:IntakeAction[];complete:boolean}{
 const actions:IntakeAction[]=[];
 if(profile?.stage==='draft')actions.push('details');
 if(profile?.stage==='submitted')actions.push('review');
 if(availability){
  if(!availability.acceptingOrders)actions.push('operations');
  if(availability.scheduleEnabled&&!availability.openNow)actions.push('hours');
  if(!availability.pickupEnabled&&!(availability.deliveryEnabled&&availability.serviceAreas.length>0))actions.push('delivery');
 }
 return {actions,complete:!!profile&&!!availability};
}
