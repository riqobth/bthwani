// Shared by the Customer web storefront and the Operator preview.
export function StoreHeaderWeb({name,subtitle,appearance}:{name:string;subtitle:string;appearance:{template:'classic'|'featured';accent:string}}){
 const featured=appearance.template==='featured';
 return <div dir="rtl" style={{display:'flex',alignItems:'center',gap:16,padding:16,borderRadius:18,
  background:featured?appearance.accent:undefined,color:featured?'white':undefined}}>
  <span aria-hidden="true" style={{display:'grid',placeItems:'center',width:48,height:48,flexShrink:0,
   borderRadius:14,background:featured?'rgba(255,255,255,.18)':appearance.accent,color:'white'}}>
   <svg aria-hidden="true" focusable="false" width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
    <path d="M4 8h16l-1 13H5L4 8zM8 9V6a4 4 0 0 1 8 0v3"/>
   </svg>
  </span>
  <div><div style={{fontSize:22,fontWeight:700,lineHeight:1.45}}>{name}</div>
   <div style={{fontSize:16,lineHeight:1.5}}>{subtitle}</div></div>
 </div>;
}
