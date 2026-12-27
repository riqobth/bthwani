import {parseIntegerInput,type SupportCase} from '@bthwani/api-client';
import {searchText} from '@bthwani/ui/shared/search-text';

export function searchSupportPage(cases:SupportCase[],query:string){
 const raw=query.trim();
 if(!raw)return cases;
 const id=parseIntegerInput(raw,1,Number.MAX_SAFE_INTEGER);
 const terms=searchText(raw).split(/\s+/).filter(Boolean);
 if(!terms.length)return [];
 return cases.filter(c=>{
  if(id!==null&&(c.id===id||c.orderId===id))return true;
  const fields=[c.subject,c.state==='open'?'مفتوحة':'محلولة'].map(searchText);
  return terms.every(term=>fields.some(field=>field.includes(term)));
 });
}
