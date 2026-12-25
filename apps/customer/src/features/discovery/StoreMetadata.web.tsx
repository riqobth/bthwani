import { useEffect } from 'react';

export function StoreMetadata({store}:{store?:{id:number;name:string;indexable?:boolean}}){
 const id=store?.id;
 const name=store?.name;
 const indexable=store?.indexable;
 useEffect(()=>{
  const added:HTMLElement[]=[];
  const addMeta=(attr:'name'|'property',key:string,content:string)=>{
   const el=document.createElement('meta');
   el.setAttribute(attr,key);
   el.content=content;
   document.head.appendChild(el);
   added.push(el);
  };
  addMeta('name','robots',indexable===true?'index,follow':'noindex,follow');
  const url=id===undefined?undefined:new URL(`/store/${id}`,window.location.origin).href;
  if(url){
   const canonical=document.createElement('link');
   canonical.rel='canonical';
   canonical.href=url;
   document.head.appendChild(canonical);
   added.push(canonical);
   addMeta('property','og:url',url);
  }
  const previousTitle=document.title;
  if(name!==undefined){
   const title=`${name} | بثواني`;
   document.title=title;
   addMeta('name','description',`تصفح منتجات وعروض ${name} على بثواني.`);
   addMeta('property','og:title',title);
   addMeta('property','og:type','website');
   addMeta('property','og:site_name','بثواني');
  }
  return ()=>{
   for(const el of added)el.remove();
   if(name!==undefined)document.title=previousTitle;
  };
 },[id,name,indexable]);
 return null;
}
