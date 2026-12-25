const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const Module=require('node:module');
const ts=Module.createRequire(path.resolve(__dirname,'../../../../../package.json'))('typescript-legacy');

function fixture(){
 const state=[];
 let cursor=0;
 const react={
  useState(initial){
   const index=cursor++;
   if(!(index in state))state[index]=typeof initial==='function'?initial():initial;
   return [state[index],value=>{state[index]=typeof value==='function'?value(state[index]):value}];
  },
  useRef(initial){
   const index=cursor++;
   if(!(index in state))state[index]={current:initial};
   return state[index];
  },
 };
 const jsx=(type,props)=>({type,props});
 const filename=path.join(__dirname,'EnterpriseCreateForm.tsx');
 const mod=new Module(filename,module);
 mod.filename=filename;
 const mocks={
  react,'react/jsx-runtime':{jsx,jsxs:jsx,Fragment:'Fragment'},
  '@bthwani/ui-expo/components':Object.fromEntries(
   ['Banner','Body','Button','EmptyState','Field','ItemTitle','Row','Stack'].map(name=>[name,name])),
  '../addresses/LocationPinPicker':{LocationPinPicker:'LocationPinPicker'},
  '../addresses/ServiceAddressChoices':{savedAddressPin:()=>['',''],useServiceAddresses:()=>({addresses:[]})},
  './enterprise-request-state':{
   serviceLocations:()=>({}),validServiceText:value=>!!value,
  },
 };
 mod.require=id=>mocks[id]??require(id);
 mod._compile(ts.transpileModule(fs.readFileSync(filename,'utf8'),{
  compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
 }).outputText,filename);
 return {render(props){cursor=0;return mod.exports.EnterpriseCreateForm(props)}};
}
function find(tree,predicate){
 if(Array.isArray(tree))return tree.map(node=>find(node,predicate)).find(Boolean);
 if(!tree||typeof tree!=='object')return undefined;
 return predicate(tree)?tree:find(tree.props?.children,predicate);
}
function button(tree,label){return find(tree,n=>n.type==='Button'&&n.props.children===label)?.props}
function policy(code){return {code,revision:1,name:code,active:true,requiresLocations:false,
 requiredDocumentKinds:[],quoteTerms:'quote',cancellationTerms:'cancel'}}
async function settle(){await Promise.resolve();await Promise.resolve()}
test('policy pagination preserves draft and explicit selection when moving between pages',async()=>{
 const f=fixture(),calls=[],submitted=[];
 const first={items:[policy('alpha'),policy('omega')],more:true};
 const second={items:[policy('zeta')],more:false};
 const session={};
 const client={async customerServicePolicies(s,after){calls.push([s,after]);return second}};
 const props={client,session,policies:first,busy:false,recovering:false,onSubmit:d=>submitted.push(d)};
 let tree=f.render(props);
 find(tree,n=>n.type==='Field'&&n.props.label==='وصف الخدمة المطلوبة').props.onChangeText('مسودة محفوظة');
 button(tree,'الخدمات التالية').onPress();
 await settle();
 tree=f.render(props);
 assert.deepEqual(calls,[[session,'omega']]);
 assert.equal(find(tree,n=>n.type==='Field').props.value,'مسودة محفوظة');
 button(tree,'zeta').onPress();
 tree=f.render(props);
 button(tree,'الخدمات السابقة').onPress();
 await settle();
 tree=f.render(props);
 assert.equal(find(tree,n=>n.type==='Field').props.value,'مسودة محفوظة');
 button(tree,'إرسال طلب الخدمة').onPress();
 assert.equal(submitted[0].policyCode,'zeta');
 assert.equal(submitted[0].description,'مسودة محفوظة');
});
test('a failed page fetch retains the selected policy and draft',async()=>{
 const f=fixture();
 const props={client:{async customerServicePolicies(){throw new Error('offline')}},session:{},
  policies:{items:[policy('alpha')],more:true},busy:false,recovering:false};
 let tree=f.render(props);
 find(tree,n=>n.type==='Field').props.onChangeText('مسودة');
 button(tree,'الخدمات التالية').onPress();
 await settle();
 tree=f.render(props);
 assert.equal(find(tree,n=>n.type==='Field').props.value,'مسودة');
 assert.ok(button(tree,'alpha'));
 assert.ok(button(tree,'الخدمات التالية'));
});
