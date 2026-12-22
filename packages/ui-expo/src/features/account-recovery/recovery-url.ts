// The native app receives this URL from deployment configuration only.
export function accountRecoveryUrl(value:string):string|null{
 try{
  const url=new URL(value);
  const local=url.protocol==='http:'&&!!url.port&&url.port!=='0'&&
   (url.hostname==='127.0.0.1'||/^[a-z][a-z0-9-]*\.localhost$/.test(url.hostname));
  if((url.protocol!=='https:'&&!local)||url.username||url.password||
   url.pathname!=='/recovery'||url.search||url.hash)return null;
  return url.toString();
 }catch{return null}
}
