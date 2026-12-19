import {themes,type DesignTheme,type ThemeName} from './colors.ts';

export const defaultApplicationAccent='#B94700';
export const appearanceAccentPresets=[
 {hex:defaultApplicationAccent,label:'الافتراضي'},
 {hex:'#2455E6',label:'أزرق'},
 {hex:'#176344',label:'أخضر'},
 {hex:'#633817',label:'بني'},
 {hex:'#1E3A5F',label:'كحلي'},
 {hex:'#7C2D12',label:'عنابي'},
] as const;
export function validApplicationAccent(value:unknown):value is string{
 if(typeof value!=='string'||!/^#[0-9A-F]{6}$/.test(value))return false;
 return (1.05/(luminance(value)+0.05))>=4.5;
}
function channels(hex:string){return [1,3,5].map(i=>Number.parseInt(hex.slice(i,i+2),16));}
function luminance(hex:string){
 const c=channels(hex).map(v=>{const n=v/255;return n<=0.04045?n/12.92:((n+0.055)/1.055)**2.4});
 return 0.2126*c[0]!+0.7152*c[1]!+0.0722*c[2]!;
}
function mix(hex:string,target:string,amount:number){
 const a=channels(hex),b=channels(target);
 return '#'+a.map((v,i)=>Math.round(v+(b[i]!-v)*amount).toString(16).padStart(2,'0')).join('').toUpperCase();
}
function contrast(a:string,b:string){const x=luminance(a),y=luminance(b);return (Math.max(x,y)+0.05)/(Math.min(x,y)+0.05)}
/** Map a published accent to the same semantic roles used by both renderers. */
export function applicationTheme(mode:ThemeName,accent?:string|null):DesignTheme{
 const base=themes[mode];
 if(!validApplicationAccent(accent)||accent===defaultApplicationAccent)return base;
 const brand=mix(accent,'#000000',0.45);
 const brandRoles={brand,brandActive:mix(brand,'#FFFFFF',0.13),brandHighlight:mix(accent,'#FFFFFF',0.4),
  onBrand:'#FFFFFF',onBrandMuted:'#FFFFFF'};
 if(mode==='light'){
  let ink=accent;
  for(let i=0;i<20&&contrast(ink,base.canvas)<4.5;i++)ink=mix(ink,'#000000',0.08);
  return {...base,...brandRoles,action:accent,actionPressed:mix(accent,'#000000',0.16),
   onAction:'#FFFFFF',accent:ink,focus:ink,focusOnAction:'#FFFFFF'};
 }
 let light=accent;
 for(let i=0;i<20&&contrast(light,base.canvas)<4.5;i++)light=mix(light,'#FFFFFF',0.12);
 return {...base,...brandRoles,action:light,actionPressed:mix(light,'#FFFFFF',0.15),onAction:base.canvas,
  accent:light,focus:light,focusOnAction:base.canvas};
}
