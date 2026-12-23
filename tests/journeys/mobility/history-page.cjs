const assert=require('node:assert/strict');

// Exercise server paging and exact lookup without creating service requests.
async function verifyHistoryPage(page,{endpoint,id,label,more,refresh,search,denied,reload}){
  const pattern='**'+endpoint+'/history*';
  const handler=async route=>{
    const response=await route.fetch();
    assert.equal(response.status(),200);
    const data=await response.json();
    const original=[...data.active,...data.items].find(row=>row.id===id);
    // A later page may no longer contain the original record.
    if(original) fixture={...original,status:'cancelled',...(endpoint==='/mobility/rides'?{rating:null}:{})};
    assert.ok(fixture);
    const url=new URL(route.request().url());
    const exact=url.searchParams.get('id'), before=url.searchParams.get('before');
    const all=Array.from({length:25},(_,i)=>({...fixture,id:900024-i}));
    const filtered=all.filter(row=>(!exact||row.id===Number(exact))&&(!before||row.id<Number(before)));
    await route.fulfill({response,json:{active:data.active,items:filtered.slice(0,20),more:filtered.length>20}});
  };
  let fixture;
  await page.route(pattern,handler);
  try{
    await page.getByRole('button',{name:refresh,exact:true}).click();
    const last=page.getByText(label+' #900000',{exact:true});
    await page.getByText(label+' #900024',{exact:true}).waitFor();
    assert.equal(await last.count(),0);
    const field=page.getByLabel(search,{exact:true});
    await field.fill('٩٠٠٠٠٠');
    await last.waitFor();
    await field.fill('');
    assert.equal(await last.count(),0);
    await page.getByRole('button',{name:more,exact:true}).click();
    await last.waitFor();
    await page.getByRole('button',{name:refresh,exact:true}).click();
    await page.getByText(label+' #900024',{exact:true}).waitFor();
    await page.route(url=>url.pathname===endpoint+'/history'&&url.searchParams.has('before'),
      route=>route.fulfill({status:403,json:{error:'forbidden'}}),{times:1});
    await page.getByRole('button',{name:more,exact:true}).click();
    await page.getByText(denied,{exact:true}).waitFor();
    assert.equal(await page.getByText(label+' #900024',{exact:true}).count(),0);
    await page.getByRole('button',{name:reload,exact:true}).click();
    await page.getByText(label+' #900024',{exact:true}).waitFor();
    await page.route(url=>url.pathname===endpoint+'/history'&&url.searchParams.has('id'),
      route=>route.fulfill({status:403,json:{error:'forbidden'}}),{times:1});
    await field.fill('٩٠٠٠٠٠');
    await page.getByText(denied,{exact:true}).waitFor();
    assert.equal(await page.getByText(label+' #900024',{exact:true}).count(),0);
    await page.getByRole('button',{name:reload,exact:true}).click();
    await page.getByText(label+' #900024',{exact:true}).waitFor();
    let denyPage,finishLookup;
    const pageGate=new Promise(resolve=>{denyPage=resolve;});
    const lookupGate=new Promise(resolve=>{finishLookup=resolve;});
    const pageStarted=page.waitForRequest(r=>new URL(r.url()).pathname===endpoint+'/history'&&new URL(r.url()).searchParams.has('before'));
    const lookupStarted=page.waitForRequest(r=>new URL(r.url()).pathname===endpoint+'/history'&&new URL(r.url()).searchParams.has('id'));
    await page.route(url=>url.pathname===endpoint+'/history'&&url.searchParams.has('before'),async route=>{
      await pageGate;
      await route.fulfill({status:403,json:{error:'forbidden'}});
    },{times:1});
    await page.route(url=>url.pathname===endpoint+'/history'&&url.searchParams.has('id'),async route=>{
      await lookupGate;
      await route.fulfill({status:200,json:{active:[],items:[{...fixture,id:900000}],more:false}});
    },{times:1});
    try{
      await page.getByRole('button',{name:more,exact:true}).click();
      await pageStarted;
      await field.fill('٩٠٠٠٠٠');
      await lookupStarted;
      denyPage();
      await page.getByText(denied,{exact:true}).waitFor();
      const late=page.waitForResponse(r=>new URL(r.url()).pathname===endpoint+'/history'&&new URL(r.url()).searchParams.has('id'));
      finishLookup();
      await late;
      await page.getByRole('button',{name:reload,exact:true}).click();
      await page.getByText(label+' #900024',{exact:true}).waitFor();
      assert.equal(await page.getByText(label+' #900000',{exact:true}).count(),0);
    }finally{
      denyPage();finishLookup();
    }
    await page.getByRole('button',{name:more,exact:true}).click();
    await last.waitFor();
  }finally{
    await page.unroute(pattern,handler);
    await page.getByRole('button',{name:refresh,exact:true}).click();
  }
}
module.exports={verifyHistoryPage};
