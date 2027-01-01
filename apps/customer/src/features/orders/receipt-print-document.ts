// Only the recorded order summary is printed. It is not a tax invoice.
export function receiptPrintDocument(text:string):string{
 const escapeHtml=(value:string)=>value.replace(/&/g,'&amp;').replace(/</g,'&lt;')
  .replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&#39;');
 return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
 <title>ملخص الطلب</title><style>
 @page{margin:16mm}body{font-family:Arial,sans-serif;color:#172b40;line-height:1.7}
 h1{font-size:20pt;border-bottom:1px solid #aab6c2;padding-bottom:8pt}
 p{margin:3pt 0;overflow-wrap:anywhere}
 </style></head><body><h1>ملخص الطلب</h1>${text.split('\n').map(line=>line?`<p>${escapeHtml(line)}</p>`:'<br>').join('')}</body></html>`;
}
