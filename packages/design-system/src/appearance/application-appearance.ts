import {themes,type DesignTheme,type ThemeName} from '../tokens/colors.ts';

export const defaultApplicationAccent='#F26A3D';
export const appearanceAccentPresets=[
 {hex:defaultApplicationAccent,label:'الافتراضي'},
 {hex:'#21677B',label:'أزرق بترولي'},
 {hex:'#A8DFDC',label:'فيروزي'},
 {hex:'#176344',label:'أخضر'},
 {hex:'#633817',label:'بني'},
 {hex:'#123B4A',label:'كحلي'},
 {hex:'#7C2D12',label:'عنابي'},
] as const;
// Shared swatches complement the unrestricted HEX color input.
export const appearanceSwatches=[...new Set(Array.from({length:6},(_,row)=>Array.from({length:12},(_,column)=>{
 const hue=column*30;
 const saturation=row===0?0:0.82;
 const lightness=[0.5,0.9,0.75,0.6,0.45,0.28][row]??0.5;
 const c=(1-Math.abs(2*lightness-1))*saturation;
 const x=c*(1-Math.abs((hue/60)%2-1)),m=lightness-c/2;
 const rgb=hue<60?[c,x,0]:hue<120?[x,c,0]:hue<180?[0,c,x]:hue<240?[0,x,c]:hue<300?[x,0,c]:[c,0,x];
 return '#'+rgb.map(v=>Math.round((v+m)*255).toString(16).padStart(2,'0')).join('').toUpperCase();
})).flat())];
export function validApplicationAccent(value:unknown):value is string{
 return typeof value==='string'&&/^#[0-9A-F]{6}$/.test(value);
}
function channels(hex:string){return [1,3,5].map(i=>Number.parseInt(hex.slice(i,i+2),16));}
function luminance(hex:string){
 const c=channels(hex).map(v=>{const n=v/255;return n<=0.04045?n/12.92:((n+0.055)/1.055)**2.4});
 return 0.2126*(c[0]??0)+0.7152*(c[1]??0)+0.0722*(c[2]??0);
}
function mix(hex:string,target:string,amount:number){
 const a=channels(hex),b=channels(target);
 return '#'+a.map((v,i)=>Math.round(v+((b[i]??v)-v)*amount).toString(16).padStart(2,'0')).join('').toUpperCase();
}
export function colorContrast(a:string,b:string){const x=luminance(a),y=luminance(b);return (Math.max(x,y)+0.05)/(Math.min(x,y)+0.05)}
export function onColor(hex:string):string{
 return colorContrast(hex,'#FFFFFF')>=colorContrast(hex,'#000000')?'#FFFFFF':'#000000';
}
/** Map a published accent to the same semantic roles used by both renderers. */
export function applicationTheme(mode:ThemeName,accent?:string|null):DesignTheme{
 const base=themes[mode];
 if(!validApplicationAccent(accent)||accent===defaultApplicationAccent)return base;
 let brand=mix(accent,'#000000',0.45);
 for(let i=0;i<30&&colorContrast(mix(brand,'#FFFFFF',0.13),'#FFFFFF')<4.5;i++)brand=mix(brand,'#000000',0.08);
 const brandRoles={brand,brandActive:mix(brand,'#FFFFFF',0.13),brandHighlight:mix(accent,'#FFFFFF',0.4),
  onBrand:'#FFFFFF',onBrandMuted:'#FFFFFF'};
 if(mode==='light'){
  let action=accent;
  for(let i=0;i<30&&colorContrast(action,'#FFFFFF')<4.5;i++)action=mix(action,'#000000',0.08);
  let ink=action;
  for(let i=0;i<20&&colorContrast(ink,base.canvas)<4.5;i++)ink=mix(ink,'#000000',0.08);
  return {...base,...brandRoles,action,actionPressed:mix(action,'#000000',0.16),
   onAction:'#FFFFFF',accent:ink,focus:ink,focusOnAction:'#FFFFFF'};
 }
 let light=accent;
 for(let i=0;i<20&&colorContrast(light,base.canvas)<4.5;i++)light=mix(light,'#FFFFFF',0.12);
 return {...base,...brandRoles,action:light,actionPressed:mix(light,'#FFFFFF',0.15),onAction:base.canvas,
  accent:light,focus:light,focusOnAction:base.canvas};
}
