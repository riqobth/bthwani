import {useEffect,useState} from 'react';
import {OperatorIcon} from './OperatorIcon';
import {navigationGroups,operatorGroupFor} from './navigation-groups';
import {OperatorBrand} from './OperatorBrand';

const sections=new Set<string>(navigationGroups.flatMap(g=>g.items.map(([key])=>key)));
const storageKey='bthwani.operator.pinned-sections.v1';
const groupIcons:Record<string,string>={stores:'stores',marketing:'marketing',operations:'geography',finance:'ledger',platform:'security'};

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

export function OperatorNavigation({active,pins,submissions,openSupportCount,openSupportMore,supportCountReady,onNavigate}:{
 active:string;pins:string[];submissions:number;openSupportCount:number;openSupportMore:boolean;supportCountReady:boolean;onNavigate:(key:string)=>void;
}){
 const [open,setOpen]=useState<string[]>(()=>[operatorGroupFor(active)??'workspace']);
 useEffect(()=>{
  const group=operatorGroupFor(active);
  if(group)setOpen(previous=>previous.includes(group)?previous:[...previous,group]);
 },[active]);
 const all=navigationGroups.flatMap(g=>g.items);
 function destination([key,label,icon]:[string,string,string],pinned=false){
  const count=key==='stores'?submissions:key==='support'&&supportCountReady?openSupportCount:0;
  return <button key={(pinned?'pin:':'')+key} type="button" className={'operator-nav-link'+(active===key&&!pinned?' is-current':'')+(pinned?' is-pinned':'')}
   aria-current={active===key&&!pinned?'page':undefined} onClick={()=>onNavigate(key)}>
   <OperatorIcon name={icon} size={18}/><span className="operator-nav-label">{label}</span>
   {count>0?<span className="operator-nav-count">{key==='support'&&openSupportMore?count+'+':count}</span>:null}
  </button>;
 }
 return <div className="operator-navigation">
  <div className="operator-nav-brand"><OperatorBrand/></div>
  <nav aria-label="التنقل الرئيسي" className="operator-nav-body">
   {navigationGroups[0]?.items.map(row=>destination(row))}
   {pins.length?<div className="operator-nav-pins"><div className="operator-nav-caption">المثبتة</div>
    {pins.flatMap(key=>{const row=all.find(([id])=>id===key);return row?[destination(row,true)]:[]})}
   </div>:null}
   <div className="operator-nav-caption">مساحات العمل</div>
   {navigationGroups.slice(1).map(group=>{
    const only=group.items.length===1?group.items[0]:undefined;
    if(only)return destination([only[0],group.label,only[2]]);
    const expanded=open.includes(group.key);
    const selected=operatorGroupFor(active)===group.key;
    return <div key={group.key} className="operator-nav-group">
     <button type="button" className={'operator-nav-link operator-nav-group-toggle'+(selected?' has-current':'')}
      aria-expanded={expanded} aria-controls={'operator-group-'+group.key}
      onClick={()=>setOpen(previous=>expanded?previous.filter(key=>key!==group.key):[...previous,group.key])}>
      <OperatorIcon name={groupIcons[group.key]??'overview'} size={18}/><span className="operator-nav-label">{group.label}</span>
      <svg className={'operator-nav-chevron'+(expanded?' is-expanded':'')} aria-hidden="true" width="16" height="16" viewBox="0 0 16 16" fill="none"><path d="m4 6 4 4 4-4" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round"/></svg>
     </button>
     <div id={'operator-group-'+group.key} className="operator-nav-children" hidden={!expanded}>{group.items.map(row=>destination(row))}</div>
    </div>;
   })}
  </nav>
 </div>;
}
