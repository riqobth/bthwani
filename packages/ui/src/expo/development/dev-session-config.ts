function loopback(value:string|undefined){
 if(!value)return null;
 try{
  const url=new URL(value);
  return url.protocol==='http:'&&url.hostname==='127.0.0.1'&&url.port&&url.port!=='0'&&
   (value===url.origin||value===url.origin+'/')?url.origin:null;
 }catch{return null}
}

export function nativeDevelopmentScope(development:boolean,platform:string,api:string|undefined,identity:string|undefined){
 if(!development||(platform!=='android'&&platform!=='ios'))return null;
 const owner=loopback(api),provider=loopback(identity);
 return owner&&provider?JSON.stringify([owner,provider]):null;
}

export function nativeDevelopmentCredentials(development:boolean,platform:string,api:string|undefined,identity:string|undefined,
 role:string,configuredRole:string|undefined,identifier:string|undefined,password:string|undefined){
 if(!nativeDevelopmentScope(development,platform,api,identity)||configuredRole!==role||
  !identifier?.startsWith(`${role}-`)||!identifier.endsWith('@example.invalid')||
  !password||!/^[a-f0-9]{32,64}$/.test(password))return null;
 return {identifier,password};
}
