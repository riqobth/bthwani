import {useState} from 'react';
import {onColor,radii,spacing,typography} from '@bthwani/design-tokens';

// Shared by the Customer web storefront and the Operator preview.
export function StoreHeaderWeb({name,subtitle,appearance,titleFont,bodyFont,logoUri,logoAlt}:{
 name:string;subtitle:string;appearance:{template:'classic'|'featured';accent:string};
 titleFont?:string;bodyFont?:string;logoUri?:string;logoAlt?:string;
}){
 const [failed,setFailed]=useState<string>();
 const featured=appearance.template==='featured';
 const foreground=onColor(appearance.accent);
 return <div dir="rtl" style={{display:'flex',alignItems:'center',gap:spacing.lg,padding:spacing.lg,borderRadius:radii.card,
  background:featured?appearance.accent:undefined,color:featured?foreground:undefined}}>
  <span style={{display:'grid',placeItems:'center',width:56,height:56,overflow:'hidden',flexShrink:0,
   borderRadius:radii.medium,background:featured?'transparent':appearance.accent,color:foreground}}>
   {logoUri&&failed!==logoUri?<img src={logoUri} alt={logoAlt||name} onError={()=>setFailed(logoUri)}
    style={{width:'100%',height:'100%',objectFit:'cover'}}/>:<svg aria-hidden="true" focusable="false" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
    <path d="M4 8h16l-1 13H5L4 8zM8 9V6a4 4 0 0 1 8 0v3"/>
   </svg>}
  </span>
  <div><h2 style={{margin:0,fontSize:typography.section.fontSize,fontWeight:titleFont?400:700,
   lineHeight:`${typography.section.lineHeight}px`,fontFamily:titleFont}}>{name}</h2>
   <div style={{fontSize:typography.body.fontSize,lineHeight:`${typography.body.lineHeight}px`,fontFamily:bodyFont}}>{subtitle}</div></div>
 </div>;
}
