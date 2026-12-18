import {parseIntegerInput,type Order} from '@bthwani/api-client';
import {searchText} from '../../search-text';

export function searchOrderPage(orders:Order[],query:string){
 const raw=query.trim();
 if(!raw)return orders;
 const id=parseIntegerInput(raw,1,Number.MAX_SAFE_INTEGER);
 const terms=searchText(raw).split(/\s+/).filter(Boolean);
 if(!terms.length)return [];
 return orders.filter(order=>{
  if(id!==null&&(order.id===id||order.storeId===id))return true;
  const titles=order.items.map(item=>searchText(item.title));
  return terms.every(term=>titles.some(title=>title.includes(term)));
 });
}
