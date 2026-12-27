import {CryptoDigestAlgorithm,digestStringAsync} from 'expo-crypto';
import type {ShoppingDestinationInput} from '@bthwani/api-client';
export async function shoppingFingerprint(id:string,url:string,options:string,quantity:number){
 const result=await digestStringAsync(CryptoDigestAlgorithm.SHA256,JSON.stringify([
  'bthwani.shopping.create.v1',id.toLowerCase(),url,options,quantity,
 ]));
 if(!/^[a-f0-9]{64}$/.test(result))throw new Error('Invalid fingerprint');
 return result;
}
export async function shoppingDestinationFingerprint(id:string,url:string,options:string,quantity:number,d:ShoppingDestinationInput){
 const selection=d.kind==='saved'?['saved',d.addressId,d.addressRevision]:
  ['manual',d.serviceAreaId,d.address,d.recipientName,d.latitude??null,d.longitude??null];
 const result=await digestStringAsync(CryptoDigestAlgorithm.SHA256,JSON.stringify([
  'bthwani.shopping.create.v2',id.toLowerCase(),url,options,quantity,selection,
 ]));
 if(!/^[a-f0-9]{64}$/.test(result))throw new Error('Invalid fingerprint');
 return result;
}

export async function shoppingSiteFingerprint(id:string,url:string,options:string,quantity:number,d:ShoppingDestinationInput,siteId:number){
 const selection=d.kind==='saved'?['saved',d.addressId,d.addressRevision]:
  ['manual',d.serviceAreaId,d.address,d.recipientName,d.latitude??null,d.longitude??null];
 const result=await digestStringAsync(CryptoDigestAlgorithm.SHA256,JSON.stringify([
  'bthwani.shopping.create.v3',id.toLowerCase(),url,options,quantity,selection,siteId,
 ]));
 if(!/^[a-f0-9]{64}$/.test(result))throw new Error('Invalid fingerprint');
 return result;
}
