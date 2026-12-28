import * as DocumentPicker from 'expo-document-picker';
import {File} from 'expo-file-system';
import {Platform} from 'react-native';

export type OfferFile={kind:'csv';text:string}|{kind:'xlsx';data:string};
function webBase64(file:globalThis.File):Promise<string>{
 return new Promise((resolve,reject)=>{
  const reader=new FileReader();
  reader.onerror=()=>reject(Error('تعذر قراءة الملف.'));
  reader.onload=()=>{const value=reader.result;if(typeof value!=='string'||!value.includes(','))reject(Error('تعذر قراءة الملف.'));
   else resolve(value.slice(value.indexOf(',')+1));};
  reader.readAsDataURL(file);
 });
}
export async function readOfferFile():Promise<OfferFile|null>{
 const result=await DocumentPicker.getDocumentAsync({type:['text/csv','text/comma-separated-values','application/vnd.ms-excel',
  'text/plain','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],copyToCacheDirectory:true,base64:false});
 if(result.canceled)return null;
 const asset=result.assets[0];
 const name=asset?.name.toLowerCase()??'';
 const kind=name.endsWith('.csv')?'csv':name.endsWith('.xlsx')?'xlsx':null;
 if(!asset||!kind)throw Error('اختر ملف CSV أو XLSX.');
 const limit=kind==='csv'?65536:1048576;
 if(asset.size!==undefined&&asset.size>limit)throw Error('الملف أكبر من الحد المسموح.');
 if(Platform.OS==='web'){
  if(!asset.file||asset.file.size>limit)throw Error('تعذر قراءة الملف أو تجاوز الحد المسموح.');
  return kind==='csv'?{kind,text:await asset.file.text()}:{kind,data:await webBase64(asset.file)};
 }
 const file=new File(asset.uri);
 if(file.size>limit)throw Error('الملف أكبر من الحد المسموح.');
 return kind==='csv'?{kind,text:await file.text()}:{kind,data:await file.base64()};
}
