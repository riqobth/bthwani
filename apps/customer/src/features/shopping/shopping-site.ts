// Match the same HTTPS host boundary enforced when the request is captured.
export function shoppingSiteForUrl<T extends {domain:string;active:boolean}>(url:string,sites:T[]):T|undefined{
 const input=url.trim();
 if(input.length>2048)return undefined;
 const host=/^https:\/\/([a-z0-9.-]+)(?:[/?#]|$)/i.exec(input)?.[1]?.toLowerCase();
 if(!host)return undefined;
 return sites.filter(site=>site.active&&(host===site.domain||host.endsWith('.'+site.domain)))
  .sort((a,b)=>b.domain.length-a.domain.length)[0];
}
