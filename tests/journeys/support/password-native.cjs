const {readFileSync}=require('node:fs');
(async()=>{
 const [modulePath,url,token,password]=JSON.parse(readFileSync(0,'utf8'));
 const {productClient}=require(modulePath);
 await productClient(url,url,'native').changePassword({mode:'native',token},password);
 console.log('PASS native password change');
})().catch(e=>{console.error(e.message);process.exitCode=1});
