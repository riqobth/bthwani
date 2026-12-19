import {normalizeDecimalDigits} from '@bthwani/api-client';

export function operatorSearchText(value:string){
 return normalizeDecimalDigits(value.normalize('NFC')).toLowerCase().replace(/\u0640|[\u064b-\u0652\u0670]/g,'').replace(/[أإآٱ]/g,'ا').trim();
}
export function matchesOperatorSearch(query:string,values:(string|number)[]){
 const terms=operatorSearchText(query).split(/\s+/).filter(Boolean);
 return terms.length>0&&terms.every(term=>values.some(value=>operatorSearchText(String(value)).includes(term)));
}
