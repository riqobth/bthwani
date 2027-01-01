import * as Print from 'expo-print';
import type {Order} from '@bthwani/api-client';
import {orderReceiptText} from './order-receipt-text';
import {receiptPrintDocument} from './receipt-print-document';

export async function printOrderReceipt(order:Order):Promise<void>{
 await Print.printAsync({html:receiptPrintDocument(orderReceiptText(order))});
}
