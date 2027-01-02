import type {components} from '../../generated/api.generated';

export type StoreSection='hero'|'trust'|'categories'|'on_sale'|'latest'|'campaigns'|'bundles';
export type StoreAppearance=Omit<components['schemas']['StoreAppearance'],'sections'>&{sections?:StoreSection[]};

export const allowedStoreSections:readonly StoreSection[]=[
 'hero','trust','categories','on_sale','latest','campaigns','bundles',
];
export const defaultStoreSections:readonly StoreSection[]=['campaigns','bundles'];
export const storeSectionLabels:Record<StoreSection,string>={
 hero:'البانر الترحيبي',
 trust:'شريط الثقة والتواصل',
 categories:'الأقسام',
 on_sale:'العروض والخصومات',
 latest:'أحدث المنتجات',
 campaigns:'العروض المروّجة',
 bundles:'حزم المتجر',
};
const allowedSectionSet=new Set<string>(allowedStoreSections);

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
export function toggleStoreSection(value:StoreAppearance,section:StoreSection):StoreAppearance{
 const current=[...storeSections(value)];
 const index=current.indexOf(section);
 if(index>=0){
  if(current.length<=1)return value;
  current.splice(index,1);
  return {...value,sections:current};
 }
 return {...value,sections:[...current,section]};
}
export function validStoreAppearance(v:unknown):v is StoreAppearance{
 if(!v||typeof v!=='object'||!('template' in v)||!('accent' in v)||
  (v.template!=='classic'&&v.template!=='featured')||typeof v.accent!=='string'||!/^#[0-9A-F]{6}$/.test(v.accent))return false;
 const keys=Object.keys(v);
 if(keys.some(k=>!['template','accent','sections'].includes(k)))return false;
 if(!('sections' in v))return keys.length===2;
 if(!Array.isArray(v.sections)||v.sections.length<1||v.sections.length>allowedStoreSections.length)return false;
 const seen=new Set<string>();
 for(const item of v.sections){
  if(typeof item!=='string'||!allowedSectionSet.has(item)||seen.has(item))return false;
  seen.add(item);
 }
 return true;
}
