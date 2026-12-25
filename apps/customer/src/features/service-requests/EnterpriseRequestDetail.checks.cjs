const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');

// Render the actual component while deliberately leaving passive effects
// unflushed. This exercises the interval between a new render and its effect.
function fixture(){
 const state=[];
 let cursor=0;
 const react={
  useState(initial){
   const index=cursor++;
   if(!(index in state))state[index]=typeof initial==='function'?initial():initial;
   return [state[index],value=>{state[index]=typeof value==='function'?value(state[index]):value}];
  },
  useEffect(){},
 };
 const jsx=(type,props)=>({type,props});
 const filename=path.join(__dirname,'EnterpriseRequestDetail.tsx');
 const mod=new Module(filename,module);
 mod.filename=filename;
 const mocks={
  react,
  'react/jsx-runtime':{jsx,jsxs:jsx,Fragment:'Fragment'},
  '@bthwani/api-client':{formatMoney:()=>''},
  '@bthwani/ui-expo/date-time':{useProductDateTime:()=>value=>value},
  '@bthwani/ui-expo/components':Object.fromEntries(
   ['Badge','Banner','Body','Button','ItemTitle','Row','Stack'].map(name=>[name,name])),
  './enterprise-request-state':{serviceQuoteExpired:(expiry,now)=>Date.parse(expiry)<=now,
   serviceRequestStatusText:{quoted:'عرض السعر جاهز',accepted:'تم قبول العرض',
    in_progress:'قيد التنفيذ',completed:'اكتمل التنفيذ'}},
 };
 mod.require=id=>mocks[id]??require(id);
 mod._compile(ts.transpileModule(fs.readFileSync(filename,'utf8'),{
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
 }).outputText,filename);
 return {render(props){cursor=0;return mod.exports.EnterpriseRequestDetail(props)}};
}
function button(tree,label){
 if(Array.isArray(tree))return tree.map(node=>button(node,label)).find(Boolean);
 if(!tree||typeof tree!=='object')return undefined;
 if(tree.type==='Button'&&tree.props.children===label)return tree.props;
 return button(tree.props?.children,label);
}
function row(revision=4,id=12){
 return {id,revision,status:'quoted',description:'وصف',createdAt:'2026-01-01T00:00:00Z',
  policy:{name:'خدمة',requiredDocumentKinds:[],quoteTerms:'شروط',cancellationTerms:'إلغاء'},
  documents:[],quote:{revision,amountMinor:100,currency:'YER',scope:'نطاق',
   expiresAt:'2099-01-01T00:00:00Z'}};
}
test('a new quote cannot be accepted using a review opened for an older revision',()=>{
 const f=fixture(),accepted=[];
 const props={row:row(),busy:false,blocked:false,onAccept:r=>accepted.push(r)};
 let tree=f.render(props);
 button(tree,'مراجعة قبول العرض').onPress();
 tree=f.render(props);
 assert.ok(button(tree,'تأكيد قبول العرض'));
 tree=f.render({...props,row:row(5)});
 assert.equal(button(tree,'تأكيد قبول العرض'),undefined);
 assert.deepEqual(accepted,[]);
 button(tree,'مراجعة قبول العرض').onPress();
 tree=f.render({...props,row:row(5)});
 button(tree,'تأكيد قبول العرض').onPress();
 assert.deepEqual(accepted,[5]);
});
test('cancellation review is bound to the request and revision shown',()=>{
 const f=fixture(),cancelled=[];
 const props={row:row(),busy:false,blocked:false,onCancel:r=>cancelled.push(r)};
 let tree=f.render(props);
 button(tree,'إلغاء الطلب').onPress();
 tree=f.render(props);
 assert.ok(button(tree,'تأكيد إلغاء الطلب'));
 tree=f.render({...props,row:row(5)});
 assert.equal(button(tree,'تأكيد إلغاء الطلب'),undefined);
 tree=f.render({...props,row:row(4,13)});
 assert.equal(button(tree,'تأكيد إلغاء الطلب'),undefined);
 assert.deepEqual(cancelled,[]);
});

test('accepted service shows recorded progress and never offers cancellation or reacceptance',()=>{
 const f=fixture(),base={...row(),acceptedQuoteRevision:4,
  executionStartedAt:null,executionCompletedAt:null};
 const props={busy:false,blocked:false};
 let tree=f.render({...props,row:{...base,status:'accepted'}});
 assert.ok(JSON.stringify(tree).includes('لم يُسجّل بدء التنفيذ بعد'));
 assert.equal(button(tree,'إلغاء الطلب'),undefined);
 assert.equal(button(tree,'مراجعة قبول العرض'),undefined);
 const started='2026-01-01T10:00:00Z',completed='2026-01-01T11:00:00Z';
 tree=f.render({...props,row:{...base,status:'in_progress',executionStartedAt:started}});
 let view=JSON.stringify(tree);
 assert.ok(view.includes('قيد التنفيذ')&&view.includes(`بدء التنفيذ · ${started}`));
 assert.ok(!view.includes('اكتمال التنفيذ ·'));
 tree=f.render({...props,row:{...base,status:'completed',executionStartedAt:started,executionCompletedAt:completed}});
 view=JSON.stringify(tree);
 assert.ok(view.includes('اكتمل التنفيذ')&&view.includes(`اكتمال التنفيذ · ${completed}`));
 assert.equal(button(tree,'إلغاء الطلب'),undefined);
 assert.equal(button(tree,'مراجعة قبول العرض'),undefined);
});
