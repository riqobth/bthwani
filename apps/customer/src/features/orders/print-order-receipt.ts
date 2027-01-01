import type {Order} from '@bthwani/api-client';
import {orderReceiptText} from './order-receipt-text';
import {receiptPrintDocument} from './receipt-print-document';

export async function printOrderReceipt(order:Order):Promise<void>{
 const frame=document.createElement('iframe');
 frame.title='طباعة ملخص الطلب';
 frame.style.cssText='position:fixed;width:1px;height:1px;opacity:0;pointer-events:none;border:0';
 frame.setAttribute('aria-hidden','true');
 await new Promise<void>((resolve,reject)=>{
  const cleanup=()=>frame.remove();
  const timeout=window.setTimeout(()=>{cleanup();reject(Error('Print unavailable'))},60000);
  frame.onload=()=>{
   try{
    const view=frame.contentWindow;
    if(!view)throw Error('Print unavailable');
    view.addEventListener('afterprint',()=>{window.clearTimeout(timeout);cleanup()},{once:true});
    view.focus();view.print();resolve();
   }catch(error){window.clearTimeout(timeout);cleanup();reject(error)}
  };
  frame.onerror=()=>{window.clearTimeout(timeout);cleanup();reject(Error('Print unavailable'))};
  frame.srcdoc=receiptPrintDocument(orderReceiptText(order));
  document.body.appendChild(frame);
 });
}
