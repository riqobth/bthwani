import {parseIntegerInput,type CaptainMissionHistoryPage} from '@bthwani/api-client';

export function searchMissionHistoryPage(items:CaptainMissionHistoryPage['items'],query:string){
 if(!query.trim())return items;
 const id=parseIntegerInput(query,1,Number.MAX_SAFE_INTEGER);
 if(id===null)return [];
 return items.filter(item=>item.orderId===id||item.storeId===id);
}
