import {validStoreAppearance,type StoreAppearance} from '@bthwani/api-client/store-appearance-value';
import {validApplicationAccent} from '@bthwani/design-tokens';
import {validAppearanceFont,type AppearanceFont} from '@bthwani/design-tokens';

export type PreviewBanner={id:number;title:string;subtitle:string;ctaLabel:string;tone:'accent'|'highlight'|'success'|'info';targetRoute:string};
export type AppearancePreview={accent:string;font?:AppearanceFont;scheme?:'light'|'dark';banner?:PreviewBanner;store?:StoreAppearance;storeName?:string};
export const previewMessage='bthwani:appearance-preview';
export const previewReady='bthwani:appearance-ready';
export function parseAppearancePreview(input:unknown):AppearancePreview|null{
 if(!input||typeof input!=='object'||!('accent' in input)||!validApplicationAccent(input.accent)||
  ('font' in input&&input.font!==undefined&&!validAppearanceFont(input.font))||
  ('scheme' in input&&input.scheme!==undefined&&input.scheme!=='light'&&input.scheme!=='dark'))return null;
 const value:AppearancePreview={accent:input.accent,...('font' in input&&validAppearanceFont(input.font)?{font:input.font}:{}),...('scheme' in input&&(input.scheme==='light'||input.scheme==='dark')?{scheme:input.scheme}:{})};
 if('store' in input&&input.store!==undefined){
  if(!validStoreAppearance(input.store))return null;
  value.store=input.store;
  if('storeName' in input&&input.storeName!==undefined){
   if(typeof input.storeName!=='string'||!input.storeName.trim()||input.storeName.length>120)return null;
   value.storeName=input.storeName;
  }
 }
 if(!('banner' in input)||input.banner===undefined)return value;
 const b=input.banner;
 if(!b||typeof b!=='object'||!('id' in b)||typeof b.id!=='number'||!Number.isSafeInteger(b.id)||b.id<1||
  !('title' in b)||typeof b.title!=='string'||!b.title.trim()||b.title.length>120||
  !('subtitle' in b)||typeof b.subtitle!=='string'||b.subtitle.length>240||
  !('ctaLabel' in b)||typeof b.ctaLabel!=='string'||b.ctaLabel.length>48||
  !('tone' in b)||typeof b.tone!=='string'||!['accent','highlight','success','info'].includes(b.tone)||
  !('targetRoute' in b)||typeof b.targetRoute!=='string'||!/^(none|browse|parcels|rides|store:[1-9][0-9]*)$/.test(b.targetRoute))return null;
 return {...value,banner:{id:b.id,title:b.title,subtitle:b.subtitle,ctaLabel:b.ctaLabel,tone:b.tone as PreviewBanner['tone'],targetRoute:b.targetRoute}};
}
export function previewHostOrigin(current:URL,configured?:string):string|null{
 if(configured){
  try{const u=new URL(configured);return (u.protocol==='https:'||(u.protocol==='http:'&&u.hostname.endsWith('.localhost')))&&u.origin===configured?u.origin:null}catch{return null}
 }
 if(current.hostname.endsWith('.localhost')){
  const u=new URL(current);u.hostname='operator.localhost';return u.origin;
 }
 return null;
}
export function isEmbeddedAppearancePreview(){
 return typeof window!=='undefined'&&window.parent!==window&&new URL(window.location.href).searchParams.get('appearancePreview')==='1';
}
export function subscribeAppearancePreview(receive:(value:AppearancePreview)=>void,configured?:string){
 if(!isEmbeddedAppearancePreview())return ()=>{};
 const origin=previewHostOrigin(new URL(window.location.href),configured);
 if(!origin)return ()=>{};
 const listener=(event:MessageEvent)=>{
  if(event.source!==window.parent||event.origin!==origin||event.data?.type!==previewMessage)return;
  const value=parseAppearancePreview(event.data.value);
  if(value)receive(value);
 };
 window.addEventListener('message',listener);
 window.parent.postMessage({type:previewReady},origin);
 return ()=>window.removeEventListener('message',listener);
}
