import * as SecureStore from 'expo-secure-store';
import type { StockTransferStorage } from './stock-transfer-slot';

const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
export const nativeStockTransferStorage:StockTransferStorage={
 read:key=>SecureStore.getItem(key,options)||null,
 write:(key,value)=>SecureStore.setItem(key,value,options),
 // Replace the exact matching value synchronously. An asynchronous deletion
 // could otherwise arrive after a newer intent is saved in this same slot.
 clear:key=>SecureStore.setItem(key,'',options),
};
export const webStockTransferStorage:StockTransferStorage={
 read:key=>window.sessionStorage.getItem(key),
 write:(key,value)=>window.sessionStorage.setItem(key,value),
 clear:key=>window.sessionStorage.removeItem(key),
};
