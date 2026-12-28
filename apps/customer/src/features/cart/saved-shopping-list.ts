import {parseIntegerInput,type SavedShoppingList,type ShoppingLists} from '@bthwani/api-client';
import {encodeSharedList,type SharedListLine} from './shared-list-code';

export type ListDraft={id:string;name:string;items:{storeId:number;itemId:number;raw:string}[]};
export const listLineKey=(item:{storeId:number;itemId:number})=>`${item.storeId}.${item.itemId}`;

export function listDraft(list:SavedShoppingList):ListDraft{
 return {...list,items:list.items.map(({storeId,itemId,quantity})=>({storeId,itemId,raw:String(quantity)}))};
}
export function draftListValue(draft:ListDraft):SavedShoppingList|null{
 const name=draft.name.trim();
 if(!name||Array.from(name).length>80||/[\p{Cc}\uFFFD]/u.test(name))return null;
 const items:SharedListLine[]=[];
 for(const {storeId,itemId,raw} of draft.items){
  const quantity=parseIntegerInput(raw,1,10000);
  if(quantity===null)return null;
  items.push({storeId,itemId,quantity});
 }
 return encodeSharedList(items)?{id:draft.id,name,items}:null;
}
export function appendCartItems(draft:ListDraft,cart:readonly SharedListLine[]):ListDraft|null{
 const present=new Set(draft.items.map(listLineKey));
 const extra=cart.filter(item=>!present.has(listLineKey(item)));
 const items=[...draft.items,...extra.map(({storeId,itemId,quantity})=>({storeId,itemId,raw:String(quantity)}))];
 if(!extra.length||!draftListValue({...draft,name:'قائمة',items}))return null;
 return {...draft,items};
}
// A lost response can be confirmed only by the exact next revision and contents.
export function listWriteOutcome(expected:ShoppingLists,current:ShoppingLists):'saved'|'retry'|'conflict'{
 if(current.revision===String(Number(expected.revision)+1)&&JSON.stringify(current.lists)===JSON.stringify(expected.lists))return 'saved';
 if(current.revision===expected.revision)return 'retry';
 return 'conflict';
}
