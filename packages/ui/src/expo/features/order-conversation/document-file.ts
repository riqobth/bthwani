import * as DocumentPicker from 'expo-document-picker';
import type { OrderDocument } from '@bthwani/api-client';
import { validOrderDocument } from '@bthwani/api-client';

export async function pickOrderDocument():Promise<OrderDocument|null>{
 const result=await DocumentPicker.getDocumentAsync({type:'application/pdf',copyToCacheDirectory:true,base64:false});
 if(result.canceled)return null;
 const asset=result.assets[0];
 if(!asset||(asset.size!==undefined&&(asset.size>1048576||asset.size<12)))throw new Error('document size');
 const base64=await readDocument(asset);
 const doc={base64};
 if(!validOrderDocument(doc))throw new Error('document format');
 return doc;
}
async function readDocument(asset:DocumentPicker.DocumentPickerAsset):Promise<string>{
 const webFile=asset.file;
 if(webFile){
  return new Promise((resolve,reject)=>{
   const reader=new FileReader();
   reader.onload=()=>typeof reader.result==='string'?resolve(reader.result.split(',')[1]??''):reject(new Error('document'));
   reader.onerror=reject;
   reader.readAsDataURL(webFile);
  });
 }
 const {File}=await import('expo-file-system');
 const file=new File(asset.uri);
 if(!file.exists||file.size<12||file.size>1048576)throw new Error('document size');
 return file.base64();
}
