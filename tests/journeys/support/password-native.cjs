const {readFileSync}=require('node:fs');
(async()=>{
 const [modulePath,url,token,password]=JSON.parse(readFileSync(0,'utf8'));
 const {productClient}=require(modulePath);
 const client=productClient(url,url,'native');
 if(password&&typeof password==='object')await client.revokeAccountSession({mode:'native',token},password.id);
 else if(password===null)await client.revokeOtherSessions({mode:'native',token});
 else await client.changePassword({mode:'native',token},password);
 console.log(password===null||typeof password==='object'?'PASS native session revocation':'PASS native password change');
})().catch(e=>{console.error(e.message);process.exitCode=1});
