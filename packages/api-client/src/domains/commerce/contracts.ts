import type {components,paths} from '../../generated/api.generated';

export type Checkout=components['schemas']['CreateOrderInput'];
export type ReviewedCheckout=components['schemas']['ReviewedCheckoutInput'];
export type ReturnInspection=components['schemas']['ReturnInspection'];
export type ReturnCondition=NonNullable<ReturnInspection['condition']>;
export type MeasuredReturnReceiptInput=components['schemas']['MeasuredReturnReceiptInput'];
export type ReturnInspectionInput=
 | {action:'receive';quantity:number;measurement?:never}
 | {action:'receive';quantity?:never;measurement:MeasuredReturnReceiptInput}
 | {action:'inspect';condition:ReturnCondition;measurement?:MeasuredReturnReceiptInput};
export type AfterDeliveryReview=components['schemas']['AfterDeliveryReview'];
export type AfterDeliveryReason=components['schemas']['ReportAfterDeliveryInput']['reason'];
export type OrderPage=components['schemas']['OrderPage'];
export type CustomerOrderPage=OrderPage;
export type OrderPageFilter=NonNullable<paths['/stores/{id}/orders/page']['get']['parameters']['query']>['state'];
export type CustomerOrderFilter=NonNullable<paths['/orders/page']['get']['parameters']['query']>['state'];
export type Order=components['schemas']['Order'];
export type StoreOrderAttention=components['schemas']['StoreOrderAttention'];
export type StoreOrderAttentionReason=components['schemas']['StoreOrderAttentionReason'];
export type StoreOrderActivity=components['schemas']['StoreOrderActivity'];
export type StorePerformance=components['schemas']['StorePerformance'];
export type StorePerformanceDays=StorePerformance['days'];
export type OrderLineItem=components['schemas']['OrderLineItem'];
export type HandoverMethod=components['schemas']['HandoverMethod'];
export type DeliverySource=components['schemas']['DeliverySource'];
export type DeliveryDestinationInput=components['schemas']['DeliveryDestinationInput'];
export type OrderDeliveryDestination=components['schemas']['OrderDeliveryDestination'];
export type AppliedOrderCoupon=components['schemas']['AppliedOrderCoupon'];
export type OrderTransitionInput=components['schemas']['OrderTransitionInput'];
export type OrderRevisionReceipt=components['schemas']['OrderRevisionReceipt'];
