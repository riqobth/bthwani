const paths:Record<string,React.ReactNode>={
 pin:<><path d="M8 3h8l-1 7 4 4H5l4-4zM12 14v7"/></>,
 bell:<><path d="M18 8a6 6 0 0 0-12 0c0 7-3 8-3 10h18c0-2-3-3-3-10M10 21h4"/></>,
 overview:<><rect x="3" y="3" width="8" height="8" rx="2"/><rect x="13" y="3" width="8" height="8" rx="2"/><rect x="3" y="13" width="8" height="8" rx="2"/><rect x="13" y="13" width="8" height="8" rx="2"/></>,
 marketing:<><path d="M3 10l15-6v16L3 14zM7 15l2 6h4l-2-8M21 9v6"/></>,
 analytics:<><path d="M4 20V10"/><path d="M10 20V4"/><path d="M16 20v-7"/><path d="M22 20H2"/></>,
 stores:<><path d="M3 10l2-6h14l2 6M4 12v9h16v-9M9 21v-7h6v7"/><path d="M3 10c0 4 5 4 5 0 0 4 4 4 4 0 0 4 4 4 4 0 0 4 5 4 5 0"/></>,
 support:<><path d="M3 13v-2a9 9 0 0 1 18 0v2M3 13h4v6H5a2 2 0 0 1-2-2zm18 0h-4v6h2a2 2 0 0 0 2-2zM18 19c0 2-2 3-5 3"/></>,
 captains:<><circle cx="8" cy="17" r="4"/><circle cx="18" cy="17" r="4"/><path d="M8 17l4-8h4l2 8M5 9h5m4-3h3l2 4"/></>,
 merchants:<><circle cx="9" cy="8" r="4"/><path d="M2 21v-3a7 7 0 0 1 14 0v3m1-17a4 4 0 0 1 0 8m2 3a6 6 0 0 1 3 6"/></>,
 ledger:<><rect x="3" y="5" width="18" height="14" rx="3"/><path d="M3 10h18m-14 5h4"/></>,
 wallets:<><rect x="3" y="5" width="18" height="15" rx="3"/><path d="M21 11h-6v5h6"/></>,
 geography:<><path d="M20 10c0 5-8 12-8 12S4 15 4 10a8 8 0 1 1 16 0z"/><circle cx="12" cy="10" r="3"/></>,
 catalog:<><path d="M3 7l9-4 9 4-9 4zm0 0v10l9 4 9-4V7m-9 4v10"/></>,
 security:<><path d="M12 2l9 4v6c0 5-5 8-9 10-4-2-9-5-9-10V6z"/><path d="M9 12l2 2 4-5"/></>,
 search:<><circle cx="10" cy="10" r="7"/><path d="M15 15l6 6"/></>,
 arrow:<path d="M19 12H5m0 0 6-6m-6 6 6 6"/>,
 menu:<path d="M3 6h18M3 12h18M3 18h18"/>,
 refresh:<><path d="M20 8a8 8 0 1 0 1 7M20 3v6h-6"/></>,
};
export function OperatorIcon({name,size=20}:{name:string;size?:number}){
 return <svg className="operator-menu-icon" aria-hidden="true" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" style={{flexShrink:0,verticalAlign:'middle'}}>{paths[name]??paths.overview}</svg>;
}
