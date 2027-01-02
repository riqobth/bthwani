import {formatMoney,type Order} from '@bthwani/api-client';

export const orderStatusLabel:Record<Order['status'],string>={
  pending:'بانتظار قبول المتجر',accepted:'قيد التجهيز',ready:'جاهز للاستلام',
  completed:'مكتمل',rejected:'رفض المتجر الطلب',cancelled:'ملغى',
};
export const orderPaymentLabel:Record<NonNullable<Order['paymentStatus']>,string>={
  not_required:'لا يتطلب دفعًا · الاستلام من المتجر',unpaid:'غير مدفوع',
  cash_due:'الدفع نقدًا للكابتن عند الاستلام',held:'المبلغ محجوز في المحفظة',
  released:'أُعيد المبلغ إلى المحفظة',settled:'تمت التسوية',
  cash_collected:'سُجل تحصيل النقد',cash_handed_over:'سُجل تسليم العهدة النقدية',
};

export const splitPaymentLabel:Record<NonNullable<Order['paymentSplit']>['state'],string>={unpaid:'بانتظار حجز حصة المحفظة',wallet_held:'حصة المحفظة محجوزة والنقد مستحق عند التسليم',
    cash_collected:'سُجل تحصيل النقد',settled:'تمت تسوية الحصتين',released:'أُعيدت حصة المحفظة'};

// This is a copy of the recorded order summary. It does not establish tax or payment status.
export function orderReceiptText(order:Order):string {
  const money=(amount:number)=>`\u2066${formatMoney(amount,order.currency).replace(' ','\u00A0')}\u2069`;
  return [
    `بثواني · ملخص الطلب رقم ${order.id}`,
    `المتجر #${order.storeId}`,
    `حالة الطلب: ${orderStatusLabel[order.status]}`,
    '',
    ...order.items.map(item=>item.measuredQuantity
      ?`${item.title} · ${item.measuredQuantity.requestedBase} ${item.measuredQuantity.baseUnit} — ${money(item.lineTotalMinor)}`
      :`${item.title} (${item.quantity} × ${money(item.unitPriceMinor)}) — ${money(item.lineTotalMinor)}`),
    ...(order.appliedCoupon?[`الكوبون: ${order.appliedCoupon.code} · الخصم ${money(order.appliedCoupon.discountMinor)}`]:[]),
    `إجمالي الطلب: ${money(order.totalMinor)}`,
    ...(order.paymentSplit?[`حصة المحفظة: ${money(order.paymentSplit.walletMinor)}`,
      `حصة النقد: ${money(order.paymentSplit.cashMinor)}`,`حالة التقسيم: ${splitPaymentLabel[order.paymentSplit.state]}`]:
      order.paymentStatus?[`حالة الدفع: ${orderPaymentLabel[order.paymentStatus]}`]:[]),
  ].join('\n');
}
