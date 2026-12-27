import {normalizeDecimalDigits} from '@bthwani/api-client/integer-input';

// Display search only. Identifiers and submitted values retain their original form.
export function searchText(value:string):string {
 return normalizeDecimalDigits(value.normalize('NFC')).toLowerCase()
  .replace(/\u0640|[\u064b-\u0652\u0670]/g,'').replace(/[أإآٱ]/g,'ا').trim();
}

export function matchesSearch(query:string,values:readonly (string|number)[]):boolean {
 const terms=searchText(query).split(/\s+/).filter(Boolean);
 return terms.length>0&&terms.every(term=>values.some(value=>searchText(String(value)).includes(term)));
}
