import {Share} from 'react-native';
import type {Order} from '@bthwani/api-client';
import {orderReceiptText} from './order-receipt-text';

export async function shareOrderReceipt(order:Order):Promise<void> {
  await Share.share({message:orderReceiptText(order)});
}
