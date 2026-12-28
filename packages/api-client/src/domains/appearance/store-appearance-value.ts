import type {components} from '../../generated/api.generated';
export type StoreAppearance=components['schemas']['StoreAppearance'];
export type StoreSection=NonNullable<StoreAppearance['sections']>[number];
export const defaultStoreSections:readonly StoreSection[]=['campaigns','bundles'];
export function storeSections(value:StoreAppearance):readonly StoreSection[]{
 return value.sections??defaultStoreSections;
}
export function sameStoreAppearance(a:StoreAppearance,b:StoreAppearance):boolean{
 return a.template===b.template&&a.accent===b.accent&&storeSections(a).join(',')===storeSections(b).join(',');
}
export function moveStoreSection(value:StoreAppearance,section:StoreSection,offset:-1|1):StoreAppearance{
 const sections=[...storeSections(value)];
 const from=sections.indexOf(section),to=from+offset;
 if(from<0||to<0||to>=sections.length)return value;
 const first=sections[from],second=sections[to];
 if(!first||!second)return value;
 sections[from]=second;sections[to]=first;
 return {...value,sections};
}
export function validStoreAppearance(v:unknown):v is StoreAppearance{
 if(!v||typeof v!=='object'||!('template' in v)||!('accent' in v)||
  (v.template!=='classic'&&v.template!=='featured')||typeof v.accent!=='string'||!/^#[0-9A-F]{6}$/.test(v.accent))return false;
 const keys=Object.keys(v);
 if(keys.some(k=>!['template','accent','sections'].includes(k)))return false;
 if(!('sections' in v))return keys.length===2;
 return Array.isArray(v.sections)&&v.sections.length===2&&
  ((v.sections[0]==='campaigns'&&v.sections[1]==='bundles')||(v.sections[0]==='bundles'&&v.sections[1]==='campaigns'));
}
