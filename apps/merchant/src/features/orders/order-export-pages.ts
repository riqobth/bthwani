import type {OrderPage} from '@bthwani/api-client';
import {orderExportRow,orderExportRowChunks,type OrderExportColumn,type OrderExportRow} from './order-export';

// Capture only the fields used by the export formatter in each bounded CSV file.
// Pages are read in descending order and each read rechecks Store authorization.
export async function prepareOrderExport(
 readPage:(before?:number)=>Promise<OrderPage>,columns:readonly OrderExportColumn[],
 current:()=>boolean,progress:(count:number)=>void,
):Promise<{files:string[];count:number}|null>{
 const files:string[]=[],buffer:OrderExportRow[]=[];
 let before:number|undefined,count=0;
 for(;;){
  if(!current())return null;
  const page=await readPage(before);
  if(!current())return null;
  if(page.more&&!page.items.length)throw Error('pagination');
  let previous=before;
  for(const order of page.items){
   if(!Number.isSafeInteger(order.id)||order.id<1||(previous!==undefined&&order.id>=previous))throw Error('pagination');
   previous=order.id;
  }
  count+=page.items.length;buffer.push(...page.items.map(orderExportRow));
  while(buffer.length>=80)files.push(...orderExportRowChunks(buffer.splice(0,80),columns));
  progress(count);
  if(!page.more)break;
  before=previous;
 }
 files.push(...orderExportRowChunks(buffer,columns));
 return {files,count};
}
