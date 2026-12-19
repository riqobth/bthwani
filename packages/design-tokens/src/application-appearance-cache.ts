import {validApplicationAccent} from './application-appearance.ts';
export function parseCachedApplicationAppearance(raw:string|null):{accent:string;personalAllowed:boolean}|null{
 if(!raw)return null;
 try{
  const v=JSON.parse(raw) as unknown;
  if(!v||typeof v!=='object'||!('accent' in v)||!('personalAllowed' in v)||
   !validApplicationAccent(v.accent)||typeof v.personalAllowed!=='boolean')return null;
  return {accent:v.accent,personalAllowed:v.personalAllowed};
 }catch{return null}
}
