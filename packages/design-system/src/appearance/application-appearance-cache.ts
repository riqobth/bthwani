import {validAppearanceFont,type AppearanceFont} from '../tokens/typography-families.ts';
import {validApplicationAccent} from './application-appearance.ts';
export function parseCachedApplicationAppearance(raw:string|null):{accent:string;personalAllowed:boolean;font?:AppearanceFont}|null{
 if(!raw)return null;
 try{
  const v=JSON.parse(raw) as unknown;
  if(!v||typeof v!=='object'||!('accent' in v)||!('personalAllowed' in v)||
   !validApplicationAccent(v.accent)||typeof v.personalAllowed!=='boolean')return null;
  if('font' in v&&!validAppearanceFont(v.font))return null;
  return {accent:v.accent,personalAllowed:v.personalAllowed,...('font' in v?{font:v.font as AppearanceFont}:{})};
 }catch{return null}
}
