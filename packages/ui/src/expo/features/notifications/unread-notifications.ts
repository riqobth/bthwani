// Stop at the first unread item. A repeated cursor cannot advance the scan.
export async function hasUnreadNotification<Cursor extends string|number>(
 read:(cursor?:Cursor)=>Promise<{items:readonly {read:boolean}[];next:Cursor|null}>
):Promise<boolean>{
 let cursor:Cursor|undefined;
 const seen=new Set<Cursor>();
 for(;;){
  const page=await read(cursor);
  if(page.items.some(item=>!item.read))return true;
  if(page.next===null)return false;
  if(seen.has(page.next))throw new Error('Invalid notification cursor');
  seen.add(page.next);cursor=page.next;
 }
}
