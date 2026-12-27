// Search is limited to a short list of words for bounded owner reads.
export function validCustomerOrderSearch(value:unknown):value is string {
 return typeof value==='string'&&value.length>0&&value===value.trim()&&
  Array.from(value).length<=80&&!/\p{Cc}/u.test(value)&&value.split(/\s+/u).length<=8;
}
