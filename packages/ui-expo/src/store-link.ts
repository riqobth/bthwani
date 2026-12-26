export function storeLink(origin:string|undefined,storeId:number,itemId?:number,campaignId?:number){
 if(!origin||origin.length>255||!Number.isSafeInteger(storeId)||storeId<1)return;
 if(itemId!==undefined&&(!Number.isSafeInteger(itemId)||itemId<1))return;
 if(campaignId!==undefined&&(!Number.isSafeInteger(campaignId)||campaignId<1||itemId!==undefined))return;
 try{
  const url=new URL(origin);
  if(origin!==url.origin&&origin!==url.origin+'/')return;
  if(url.protocol!=='https:'&&!(url.protocol==='http:'&&['customer.localhost','localhost','127.0.0.1'].includes(url.hostname)))return;
  return url.origin+'/store/'+storeId+(campaignId!==undefined?'?campaign='+campaignId:itemId===undefined?'':'?item='+itemId);
 }catch{return}
}
