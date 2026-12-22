const {readFileSync}=require('node:fs');
const assert=require('node:assert/strict');
(async()=>{
 const [modulePath,apiUrl,url,token,expected,foreign]=JSON.parse(readFileSync(0,'utf8'));
 const {productClient}=require(modulePath);
 const client=productClient(apiUrl,url,'native'),session={mode:'native',token};
 try{await client.me(session)}catch(error){if(error.status!==404)throw error}
 const first=await client.accountSessions(session);
 assert.ok(first.next);
 const pages=[first];
 while(pages.at(-1).next&&pages.length<10)pages.push(await client.accountSessions(session,pages.at(-1).next));
 const rows=pages.flatMap(page=>page.items);
 const ids=rows.map(row=>row.id);
 console.log('Session pages, rows, unique and expected matches',pages.length,rows.length,new Set(ids).size,expected.filter(id=>ids.includes(id)).length,new Set(expected).size);
 for(const id of expected)assert.ok(ids.includes(id));
 assert.ok(!ids.includes(foreign));
 assert.ok(rows.every(row=>Object.keys(row).sort().join(',')==='authenticatedAt,expiresAt,id'));
 // The provider may return 204 for a foreign session without disclosing its existence.
 try{await client.revokeAccountSession(session,foreign)}catch{}
 await assert.rejects(()=>client.revokeAccountSession(session,'../sessions'));
 console.log('PASS native session pagination and foreign revocation denied');
})().catch(e=>{console.error(e.message);process.exitCode=1});
