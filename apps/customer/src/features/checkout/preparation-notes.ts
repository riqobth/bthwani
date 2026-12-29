import {validDraftText,type ReviewedCheckout} from '@bthwani/api-client';

export type PreparationNote={text:string;identityVersion:string};
export type PreparationNoteDraft={owner:string;values:Record<number,PreparationNote>};

// Notes may contain dietary information and are excluded from the general cart checkpoint.
export function updatePreparationNote(draft:PreparationNoteDraft|undefined,owner:string,id:number,text:string,identityVersion:string,confirmIdentity=false):PreparationNoteDraft{
 const values={...(draft?.owner===owner?draft.values:{})};
 if(!text.trim())delete values[id];
 else values[id]={text,identityVersion:confirmIdentity?identityVersion:values[id]?.identityVersion??identityVersion};
 return {owner,values};
}
export function validPreparationNote(value:string){
 const text=value.trim();
 return Array.from(text).length<=300&&validDraftText(text);
}
export function reviewPreparationNotes(items:ReviewedCheckout['items'],allowed:Map<number,string>,draft:PreparationNoteDraft|undefined,owner:string|undefined){
 const values=draft&&draft.owner===owner?draft.values:{};
 const blocked=items.filter(item=>{
  const note=values[item.itemId];
  return note&&!!note.text.trim()&&(!allowed.has(item.itemId)||allowed.get(item.itemId)!==note.identityVersion||!validPreparationNote(note.text));
 }).map(item=>item.itemId);
 return {blocked,items:items.map(item=>{
  const note=values[item.itemId],text=note?.text.trim();
  return note&&text&&allowed.get(item.itemId)===note.identityVersion&&validPreparationNote(text)?
   {...item,preparationNote:{text,identityVersion:note.identityVersion}}:item;
 })};
}
