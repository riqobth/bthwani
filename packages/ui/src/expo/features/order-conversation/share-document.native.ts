import { uuid } from 'expo';
import { File, Paths } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import type { OrderDocument } from '@bthwani/api-client';
import {localSimulation} from '../../development/local-simulation';

export async function shareOrderDocument(doc:OrderDocument,filename='bthwani-order.pdf'):Promise<'saved'|'shared'>{
 if(localSimulation){
  const local=new File(Paths.cache,'bthwani-local-document.pdf');
  if(local.exists)local.delete();
  local.create();
  await local.write(doc.base64,{encoding:'base64'});
  return 'saved';
 }
 if(!await Sharing.isAvailableAsync())throw new Error('sharing unavailable');
 const name=/^[a-z0-9-]+\.pdf$/.test(filename)?filename.slice(0,-4):'bthwani-document';
 const file=new File(Paths.cache,`${name}-${uuid.v4()}.pdf`);
 file.create();
 try{
  await file.write(doc.base64,{encoding:'base64'});
  await Sharing.shareAsync(file.uri,{mimeType:'application/pdf',UTI:'com.adobe.pdf'});
 }finally{if(file.exists)file.delete()}
 return 'shared';
}
