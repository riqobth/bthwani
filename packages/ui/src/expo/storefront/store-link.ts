export function publicLinkOrigin(origin:string|undefined){
 if(!origin||origin.length>255)return;
 try{
  const url=new URL(origin);
  if(origin!==url.origin&&origin!==`${url.origin}/`)return;
  if(url.protocol!=='https:'&&!(url.protocol==='http:'&&['customer.localhost','localhost','127.0.0.1'].includes(url.hostname)))return;
  return url.origin;
 }catch{return}
}

export function storeLink(origin:string|undefined,storeId:number,itemId?:number,campaignId?:number){
 const base=publicLinkOrigin(origin);
 if(!base||!Number.isSafeInteger(storeId)||storeId<1)return;
 if(itemId!==undefined&&(!Number.isSafeInteger(itemId)||itemId<1))return;
 if(campaignId!==undefined&&(!Number.isSafeInteger(campaignId)||campaignId<1||itemId!==undefined))return;
 return `${base}/store/${storeId}${campaignId!==undefined?'?campaign='+campaignId:itemId===undefined?'':'?item='+itemId}`;
}
