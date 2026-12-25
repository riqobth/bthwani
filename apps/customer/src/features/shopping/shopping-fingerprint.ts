import {CryptoDigestAlgorithm,digestStringAsync} from 'expo-crypto';
export async function shoppingFingerprint(id:string,url:string,options:string,quantity:number){
 const result=await digestStringAsync(CryptoDigestAlgorithm.SHA256,JSON.stringify([
  'bthwani.shopping.create.v1',id.toLowerCase(),url,options,quantity,
 ]));
 if(!/^[a-f0-9]{64}$/.test(result))throw new Error('Invalid fingerprint');
 return result;
}
