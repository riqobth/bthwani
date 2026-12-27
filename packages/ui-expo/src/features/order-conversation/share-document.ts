import type { OrderDocument } from '@bthwani/api-client';

export async function shareOrderDocument(doc:OrderDocument,filename='bthwani-order.pdf'):Promise<'saved'|'shared'>{
 const bytes=Uint8Array.from(atob(doc.base64),c=>c.charCodeAt(0));
 const url=URL.createObjectURL(new Blob([bytes],{type:'application/pdf'}));
 try{
  const link=document.createElement('a');
  link.href=url;link.download=filename;
  document.body.appendChild(link);link.click();link.remove();
 }finally{setTimeout(()=>URL.revokeObjectURL(url),1000)}
 return 'saved';
}
