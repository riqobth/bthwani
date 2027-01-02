import type {StorePolicyRevisions,MeasuredQuantity,ReviewedCheckout,VariableOffer} from '@bthwani/api-client';
import type {MeasuredPickup} from '../stores/measured-pickup';

export type MeasuredPayment={paymentMode:'wallet'|'cash'|'mixed';walletMinor?:number;riskConfirmed?:boolean};
const defaultMeasuredPayment:MeasuredPayment={paymentMode:'wallet'};

export function measuredCheckoutBody(
 storeId: number,
 offer: VariableOffer,
 measurement: MeasuredQuantity,
 pickup: MeasuredPickup,
 requestId: string,
 storePolicyRevisions:StorePolicyRevisions,
 preparationNote?:{text:string;identityVersion:string},
 automaticDiscountReview?:ReviewedCheckout['automaticDiscountReview'],
 finalSubtotalMinor?:number,
 payment:MeasuredPayment=defaultMeasuredPayment,
): ReviewedCheckout {
 return {
  storeId,
  requestId,
  storePolicyRevisions,
  expectedTotalMinor: finalSubtotalMinor??measurement.amountMinor,
  ...(automaticDiscountReview?{automaticDiscountReview}:{}),
  items: [{
   itemId: offer.itemId,
   quantity: 1,
   expected: {
    title: offer.title,
    unit: `${measurement.requestedBase} ${measurement.baseUnit}`,
    priceMinor: measurement.amountMinor,
    currency: measurement.currency,
   },
   measuredQuantity: measurement,
   ...(preparationNote?{preparationNote}:{}),
  }],
  handoverMethod: 'pickup',
  ...payment,
  ...(pickup.type === 'branch'
   ? { pickupSelection: { branchId: pickup.location.branchId, revision: pickup.location.revision } }
   : { centralPickup: { name: pickup.name, city: pickup.city, address: pickup.address } }),
 };
}

// Only a current readiness response can authorize a previously selected method.
export function measuredPaymentModes(state:string|undefined,platformFunded:boolean):readonly MeasuredPayment['paymentMode'][] {
 if(state==='wallet')return ['wallet'];
 if(state==='pickup_cash')return platformFunded?[]:['cash'];
 if(state==='choice')return ['wallet'];
 if(state==='pickup_choice')return platformFunded?['wallet']:['cash','mixed','wallet'];
 return [];
}
