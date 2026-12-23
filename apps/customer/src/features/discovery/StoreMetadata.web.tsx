import { useEffect } from 'react';

export function StoreMetadata({store}:{store?:{id:number;name:string;indexable?:boolean}}){
 const id=store?.id;
 const name=store?.name;
 const indexable=store?.indexable;
 useEffect(()=>{
  const robots=document.createElement('meta');
  robots.name='robots';
  robots.content=indexable===true?'index,follow':'noindex,follow';
  document.head.appendChild(robots);
  const canonical=id===undefined?undefined:document.createElement('link');
  if(canonical&&id!==undefined){
   canonical.rel='canonical';
   canonical.href=new URL(`/store/${id}`,window.location.origin).href;
   document.head.appendChild(canonical);
  }
  const previousTitle=document.title;
  if(name!==undefined)document.title=`${name} | بثواني`;
  return ()=>{
   robots.remove();
   canonical?.remove();
   if(name!==undefined)document.title=previousTitle;
  };
 },[id,name,indexable]);
 return null;
}
