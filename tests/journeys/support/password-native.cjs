const {readFileSync}=require('node:fs');
(async()=>{
 const [modulePath,apiUrl,url,token,password]=JSON.parse(readFileSync(0,'utf8'));
 const {productClient}=require(modulePath);
 const client=productClient(apiUrl,url,'native');
 const session={mode:'native',token};
 if((password&&typeof password==='object')||password===null){
  try{await client.me(session)}catch(error){if(error.status!==404)throw error}
  if(password===null)await client.revokeOtherSessions(session);
  else await client.revokeAccountSession(session,password.id);
 }
 else await client.changePassword({mode:'native',token},password);
 console.log(password===null||typeof password==='object'?'PASS native session revocation':'PASS native password change');
})().catch(e=>{console.error(e.message);process.exitCode=1});
