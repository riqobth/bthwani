// Normalize display text for local discovery only. Resource identities remain unchanged.
export function searchText(value:string){
 return value.normalize('NFC').toLowerCase().replace(/\u0640/g,'')
  .replace(/[\u064b-\u0652\u0670]/g,'').replace(/[أإآٱ]/g,'ا');
}
