// The public measured-offer endpoints return at most 24 rows per page.
export function hasNextMeasuredPage(count:number):boolean {
 return count===24;
}

export function appendMeasuredPage<T>(previous:T[],next:T[]):{items:T[];hasMore:boolean} {
 return {items:[...previous,...next],hasMore:hasNextMeasuredPage(next.length)};
}
