// External contact links can only be constructed from published international numbers.
export function businessContactUrl(kind:'phone'|'whatsapp',number:string|null){
 if(!number||!/^\+[1-9][0-9]{7,14}$/.test(number))return undefined;
 return kind==='phone'?`tel:${number}`:`https://wa.me/${number.slice(1)}`;
}
