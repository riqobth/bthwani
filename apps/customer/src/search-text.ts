// Normalize display text for local discovery only. Resource identities remain unchanged.
export function searchText(value:string){
 return value.normalize('NFC').toLowerCase().replace(/\u0640/g,'')
  .replace(/[\u064b-\u0652\u0670]/g,'').replace(/[أإآٱ]/g,'ا')
  .replace(/[٠-٩۰-۹]/g,digit=>String(digit.charCodeAt(0)-(digit>='۰'?0x06f0:0x0660)));
}
