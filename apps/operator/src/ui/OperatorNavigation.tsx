import {useEffect,useState} from 'react';
import {Badge,Menu} from 'antd';
import {spacing,themes} from '@bthwani/design-tokens';
import {OperatorIcon} from './OperatorIcon';
import {navigationGroups,operatorGroupFor} from './navigation-groups';

const sections=new Set<string>(navigationGroups.flatMap(g=>g.items.map(([key])=>key)));
const storageKey='bthwani.operator.pinned-sections.v1';

export function readOperatorPins():string[]{
 try{
  const raw:unknown=JSON.parse(localStorage.getItem(storageKey)??'[]');
  return Array.isArray(raw)?[...new Set(raw.filter((key):key is string=>typeof key==='string'&&sections.has(key)))]:[];
 }catch{return []}
}
export function useOperatorPins(){
 const [pins,setPins]=useState(readOperatorPins);
 function toggle(section:string){
  if(!sections.has(section))return;
  setPins(previous=>{
   const next=previous.includes(section)?previous.filter(key=>key!==section):[...previous,section];
   try{localStorage.setItem(storageKey,JSON.stringify(next))}catch{/* Preferences are optional. */}
   return next;
  });
 }
 return {pins,toggle};
}

export function OperatorNavigation({active,pins,submissions,openSupportCount,onNavigate}:{
 active:string;pins:string[];submissions:number;openSupportCount:number;onNavigate:(key:string)=>void;
}){
 const [open,setOpen]=useState<string[]>(()=>['group:'+(operatorGroupFor(active)??'workspace')]);
 useEffect(()=>{
  const group=operatorGroupFor(active);
  if(group)setOpen(previous=>previous.includes('group:'+group)?previous:[...previous,'group:'+group]);
 },[active]);
 const all=navigationGroups.flatMap(g=>g.items);
 function label(key:string,text:string){
  const count=key==='stores'?submissions:key==='support'?openSupportCount:0;
  return count>0?<span style={{display:'inline-flex',alignItems:'center',gap:8}}>{text}<span aria-hidden="true"><Badge count={count} overflowCount={99} size="small"/></span></span>:text;
 }
 function item([key,text,icon]:[string,string,string],pinned=false){
  return {key:pinned?'pin:'+key:key,label:label(key,text),icon:<OperatorIcon name={icon}/>};
 }
 const items=[
  ...navigationGroups.slice(0,1).flatMap(g=>g.items.map(x=>item(x))),
  ...(pins.length?[{key:'pinned',type:'group' as const,label:'المثبتة',children:pins.flatMap(key=>{const row=all.find(([id])=>id===key);return row?[item(row,true)]:[]})}]:[]),
  ...navigationGroups.slice(1).map(group=>{
   const only=group.items.length===1?group.items[0]:undefined;
   return only?item([only[0],group.label,only[2]]):{key:'group:'+group.key,label:group.label,children:group.items.map(x=>item(x))};
  }),
 ];
 return <div style={{display:'flex',flexDirection:'column',height:'100%',background:'var(--operator-brand, '+themes.light.brand+')'}}>
  <div style={{padding:spacing.xl,color:themes.light.onBrand}}>
   <div style={{display:'flex',alignItems:'center',gap:8,fontSize:27,fontWeight:700}}><OperatorIcon name="stores" size={29}/>بثواني</div>
   <div style={{fontSize:14}}>لوحة المشغل</div>
  </div>
  <Menu mode="inline" theme="dark" selectedKeys={[pins.includes(active)?'pin:'+active:active]} openKeys={open} onOpenChange={keys=>setOpen(keys)}
   onClick={({key})=>onNavigate(key.startsWith('pin:')?key.slice(4):key)}
   style={{background:'transparent',color:themes.light.onBrand,border:0,flex:1,paddingInline:spacing.sm}}
   items={items}/>
 </div>;
}
