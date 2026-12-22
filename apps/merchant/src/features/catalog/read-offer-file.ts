import * as DocumentPicker from 'expo-document-picker';
import {File} from 'expo-file-system';
import {Platform} from 'react-native';

export async function readOfferFile():Promise<string|null>{
 const result=await DocumentPicker.getDocumentAsync({type:['text/csv','text/comma-separated-values','application/vnd.ms-excel','text/plain'],
  copyToCacheDirectory:true,base64:false});
 if(result.canceled)return null;
 const asset=result.assets[0];
 if(!asset||!asset.name.toLowerCase().endsWith('.csv')||asset.size!==undefined&&asset.size>65536)throw Error('اختر ملف CSV لا يتجاوز 64 KiB.');
 if(Platform.OS==='web'){
  if(!asset.file||asset.file.size>65536)throw Error('تعذر قراءة الملف.');
  return asset.file.text();
 }
 const file=new File(asset.uri);
 if(file.size>65536)throw Error('الملف أكبر من الحد المسموح.');
 return file.text();
}
