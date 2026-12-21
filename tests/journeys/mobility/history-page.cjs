const assert=require('node:assert/strict');

// Exercise server paging and exact lookup without creating service requests.
async function verifyHistoryPage(page,{endpoint,id,label,more,refresh,search}){
  const pattern='**'+endpoint+'/history*';
  const handler=async route=>{
    const response=await route.fetch();
    assert.equal(response.status(),200);
    const data=await response.json();
    const original=[...data.active,...data.items].find(row=>row.id===id);
    // A later page may no longer contain the original record.
    if(original) fixture={...original,status:'cancelled'};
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
  }finally{
    await page.unroute(pattern,handler);
    await page.getByRole('button',{name:refresh,exact:true}).click();
  }
}
module.exports={verifyHistoryPage};
