import type {FavoriteStorePage} from '@bthwani/api-client';

export async function readFavoriteStoreIds(
 readPage:(before?:number)=>Promise<FavoriteStorePage>,isCurrent:()=>boolean,
):Promise<Set<number>|undefined>{
 const ids=new Set<number>();
 let before:number|undefined;
 while(isCurrent()){
  const page=await readPage(before);
  if(!isCurrent())return undefined;
  let previous=before;
  for(const item of page.items){
   if(!Number.isSafeInteger(item.storeId)||item.storeId<1||
    (previous!==undefined&&item.storeId>=previous))throw new Error('Invalid favorite Store cursor');
   ids.add(item.storeId);
   previous=item.storeId;
  }
  if(!page.more)return ids;
  if(previous===undefined||previous===before)throw new Error('Missing favorite Store cursor');
  before=previous;
 }
 return undefined;
}
