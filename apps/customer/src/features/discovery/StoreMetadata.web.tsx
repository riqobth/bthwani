import { useEffect } from 'react';
import type { PublishedStore } from '@bthwani/api-client';

let canonicalOrigin: string | undefined;

export function StoreMetadata({store}:{store?:Pick<PublishedStore,'searchMetadata'>}) {
 const metadata=store?.searchMetadata;
 useEffect(()=>{
  const serverCanonical=document.head.querySelector<HTMLLinkElement>('link[data-bthwani-store-head][rel="canonical"]');
  if(serverCanonical&&!canonicalOrigin)canonicalOrigin=new URL(serverCanonical.href).origin;
  const serverTitle=document.head.querySelector<HTMLTitleElement>('title[data-bthwani-store-title]');
  const previousTitle=serverTitle?.dataset.defaultTitle??document.title;
  if(serverTitle){
   serverTitle.removeAttribute('data-bthwani-store-title');
   serverTitle.removeAttribute('data-default-title');
   document.title=previousTitle;
  }
  for(const el of document.head.querySelectorAll('[data-bthwani-store-head]'))el.remove();
  const added:HTMLElement[]=[];
  const addMeta=(attr:'name'|'property',key:string,content:string)=>{
   const el=document.createElement('meta');
   el.setAttribute(attr,key);
   el.content=content;
   document.head.appendChild(el);
   added.push(el);
  };
  addMeta('name','robots',metadata?.robots??'noindex,follow');
  if(metadata){
   const url=new URL(metadata.path,canonicalOrigin??window.location.origin).href;
   const canonical=document.createElement('link');
   canonical.rel='canonical';
   canonical.href=url;
   document.head.appendChild(canonical);
   added.push(canonical);
   document.title=metadata.title;
   addMeta('name','description',metadata.description);
   addMeta('property','og:url',url);
   addMeta('property','og:title',metadata.title);
   addMeta('property','og:type','website');
   addMeta('property','og:site_name',metadata.siteName);
  }
  return ()=>{
   for(const el of added)el.remove();
   if(metadata)document.title=previousTitle;
  };
 },[metadata]);
 return null;
}
