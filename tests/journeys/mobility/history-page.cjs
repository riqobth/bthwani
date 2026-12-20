const assert=require('node:assert/strict');

// Supply an isolated read projection to exercise long histories without creating services.
async function verifyHistoryPage(page,{endpoint,id,label,more,refresh,search}){
  const pattern='**'+endpoint;
  const handler=async route=>{
    if(route.request().method()!=='GET')return route.continue();
    const response=await route.fetch();
    assert.equal(response.status(),200);
    const rows=await response.json();
    const original=rows.find(row=>row.id===id);
    assert.ok(original);
    const history=Array.from({length:25},(_,index)=>({...original,id:900000+index}));
    await route.fulfill({response,json:[...history,...rows]});
  };
  await page.route(pattern,handler);
  try{
    await page.getByRole('button',{name:refresh,exact:true}).click();
    const last=page.getByText(label+' #900024',{exact:true});
    await page.getByText(label+' #900000',{exact:true}).waitFor();
    assert.equal(await last.count(),0);
    const field=page.getByLabel(search,{exact:true});
    await field.fill('٩٠٠٠٢٤');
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
