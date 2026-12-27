// Enforce actual workspace ownership, using the installed TypeScript parser.
// This is a structural check, not proof of semantic domain or data ownership.
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const root = path.resolve(__dirname, '../..');
let cachedTs;
function getTs() {
 cachedTs ??= createRequire(path.join(root, 'package.json'))('typescript-legacy');
 return cachedTs;
}
const read = p => JSON.parse(fs.readFileSync(p, 'utf8'));
const inside = (p, dir) => {
 const rel = path.relative(dir, p);
 return rel === '' || (!rel.startsWith('..' + path.sep) && rel !== '..' && !path.isAbsolute(rel));
};
function sources(dir) {
 return fs.readdirSync(dir, {withFileTypes:true}).flatMap(entry => {
  const p = path.join(dir, entry.name);
  if (entry.isDirectory()) return ['node_modules','generated'].includes(entry.name) || entry.name.startsWith('.') || entry.name.startsWith('dist') ? [] : sources(p);
  return /\.(ts|tsx|mts|cts)$/.test(entry.name) ? [p] : [];
 });
}
// Layout direction belongs to the platform configuration and document root.
function directionOverrides(file, text, tree = getTs().createSourceFile(file, text, getTs().ScriptTarget.Latest, true)) {
 const ts = getTs();
 const violations=[];
 function visit(node) {
  if(ts.isJsxAttribute(node)&&(['direction','dir','writingDirection'].includes(node.name.getText(tree))||
    (node.name.getText(tree)==='align'&&node.initializer&&ts.isStringLiteral(node.initializer)&&['left','right'].includes(node.initializer.text))))
   violations.push(node.name.getText(tree));
  if(ts.isPropertyAssignment(node)){
   const name=node.name.getText(tree).replace(/^[\x27\x22]|[\x27\x22]$/g,'');
   if(name==='writingDirection'||(name==='textAlign'&&ts.isStringLiteralLike(node.initializer)&&['left','right'].includes(node.initializer.text))||(name==='direction'&&ts.isStringLiteralLike(node.initializer)&&['rtl','ltr'].includes(node.initializer.text)))
    violations.push(name);
  }
  if(ts.isIdentifier(node)&&node.text==='I18nManager')violations.push(node.text);
  ts.forEachChild(node,visit);
 }
 visit(tree);
 return violations;
}
function imports(file, text, tree = getTs().createSourceFile(file, text, getTs().ScriptTarget.Latest, true)) {
 const ts = getTs();
 const found = [];
 const add = node => { if (node && ts.isStringLiteralLike(node)) found.push(node.text); };
 function visit(node) {
  if (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) add(node.moduleSpecifier);
  if (ts.isImportEqualsDeclaration(node) && ts.isExternalModuleReference(node.moduleReference)) add(node.moduleReference.expression);
  if (ts.isImportTypeNode(node) && ts.isLiteralTypeNode(node.argument)) add(node.argument.literal);
  if (ts.isCallExpression(node) && (node.expression.kind === ts.SyntaxKind.ImportKeyword ||
      (ts.isIdentifier(node.expression) && node.expression.text === 'require'))) add(node.arguments[0]);
  ts.forEachChild(node, visit);
 }
 visit(tree);
 return found;
}
// Detect visual colors in props, conditional expressions and local palette
// declarations without treating arbitrary text, IDs or semantic status names as colors.
const visualColor = /^(?:bg|background(?:Color)?|color(?:[A-Z]\w*)?|border(?:\w*Color|Top|Bottom|Left|Right)?|fill|stroke|shadowColor)$/;
const colorLiteral = v => /#[a-f0-9]{3,8}\b|\b(?:rgba?|hsla?|hwb|oklch|oklab|lab|lch)\s*\(/i.test(v) ||
 /^(?:white|black|red|green|blue|gold|orange|purple|cyan|magenta|volcano|geekblue|lime|yellow|pink|gray|grey|brown|navy|teal)$/i.test(v);
function rawColors(file,text,tree=getTs().createSourceFile(file,text,getTs().ScriptTarget.Latest,true)) {
 const ts = getTs();
 const found=[];
 function value(node,name){
  if(!node)return;
  if(ts.isJsxExpression(node)||ts.isParenthesizedExpression(node)||ts.isAsExpression(node)||ts.isSatisfiesExpression(node))return value(node.expression,name);
  if(ts.isStringLiteralLike(node)){if(colorLiteral(node.text))found.push(name+'='+node.text);return;}
  if(ts.isConditionalExpression(node)){value(node.whenTrue,name);value(node.whenFalse,name);return;}
  if(ts.isObjectLiteralExpression(node))for(const p of node.properties){if(ts.isPropertyAssignment(p))value(p.initializer,name+'.'+p.name.getText(tree));}
 }
 function visit(node){
  if(ts.isJsxAttribute(node)||ts.isPropertyAssignment(node)){
   const name=node.name.getText(tree).replace(/^['"]|['"]$/g,'');
   if(visualColor.test(name))value(node.initializer,name);
  }
  if(ts.isVariableDeclaration(node)&&ts.isIdentifier(node.name)&&/^(?:palette|colors|themeColors|(?:light|dark)Colors)$/i.test(node.name.text))value(node.initializer,node.name.text);
  ts.forEachChild(node,visit);
 }
 visit(tree);return [...new Set(found)];
}
function dependencyNames(unit) {
 return {...unit.manifest.dependencies,...unit.manifest.devDependencies,...unit.manifest.peerDependencies,...unit.manifest.optionalDependencies};
}
function importViolation(unit, file, spec, units) {
 const sharedUi = path.join(unit.dir, 'src/shared');
 if (unit.name === '@bthwani/ui' && inside(file, sharedUi)) {
  if (spec.startsWith('.')) {
   if (!inside(path.resolve(path.dirname(file), spec), sharedUi))
    return 'shared UI must remain independent of the Expo renderer';
  } else if (!/^(?:react(?:\/|$)|@bthwani\/(?:api-client|design-system)(?:\/|$))/.test(spec)) {
   return 'shared UI may only import React and platform-independent BTHWANI packages';
  }
 }
 if (spec.startsWith('.')) {
  if (!inside(path.resolve(path.dirname(file),spec),unit.dir)) return 'relative import crosses its unit boundary';
  return;
 }
 if (path.isAbsolute(spec)) return 'absolute source import';
 const parts = spec.split('/');
 const name = parts[0].startsWith('@') ? parts.slice(0,2).join('/') : parts[0];
 const target = units.get(name);
 if (!target) {
  if (spec.startsWith('@bthwani/')) return 'unknown BTHWANI workspace package';
  if (!spec.startsWith('node:') && !Object.hasOwn(dependencyNames(unit),name)) return 'undeclared package dependency';
  return;
 }
 if (target.kind === 'apps') return 'application internals are not reusable packages';
 if (dependencyNames(unit)[name] !== 'workspace:*') return 'internal dependency must be workspace:*';
 const key = spec === name ? '.' : '.' + spec.slice(name.length);
 if (!Object.hasOwn(target.manifest.exports || {},key)) return 'private or missing package export';
 if (unit.name === '@bthwani/operator' && name === '@bthwani/ui' && !spec.startsWith('@bthwani/ui/shared/'))
  return 'Operator may import only platform-independent shared UI';
}
function cycles(units) {
 const active=new Set(),done=new Set(),errors=[];
 function visit(name,stack) {
  if(active.has(name)){errors.push([...stack,name].join(' -> '));return;}
  if(done.has(name))return;
  active.add(name);
  for(const dep of Object.keys(dependencyNames(units.get(name)))) if(units.has(dep))visit(dep,[...stack,name]);
  active.delete(name);done.add(name);
 }
 for(const name of units.keys())visit(name,[]);
 return errors;
}
// Follow the declared internal graph, not only the immediate dependencies.
function dependencyPath(units, start, target) {
 const seen = new Set();
 function visit(name, chain) {
  if (name === target) return [...chain, name];
  if (seen.has(name) || !units.has(name)) return;
  seen.add(name);
  for (const dep of Object.keys(dependencyNames(units.get(name)))) {
   const result = visit(dep, [...chain, name]);
   if (result) return result;
  }
 }
 return visit(start, []);
}
// Feature code may compose other features, but must never depend on route composition.
function featureBoundaryViolation(unit, file, spec) {
 if(unit.kind!=='apps'||!spec.startsWith('.'))return;
 const features=path.join(unit.dir,'src/features'), routes=path.join(unit.dir,'src/app');
 if(inside(file,features)&&inside(path.resolve(path.dirname(file),spec),routes))
  return 'feature must not depend on application routes';
}

// Use TypeScript's resolver for source modules, including platform variants and
// .js imports that resolve to TypeScript. Literal asset imports may be files
// without TypeScript declarations, so check their actual path as well.
let cachedRelativeResolutionOptions;
function getRelativeResolutionOptions() {
 cachedRelativeResolutionOptions ??= {
  moduleResolution: getTs().ModuleResolutionKind.Bundler,
  allowJs: true,
  resolveJsonModule: true,
  moduleSuffixes: ['', '.web', '.native', '.ios', '.android'],
 };
 return cachedRelativeResolutionOptions;
}
function relativeImportExists(file, spec, cache) {
 const ts = getTs();
 if(!spec.startsWith('.'))return true;
 if(ts.sys.fileExists(path.resolve(path.dirname(file),spec)))return true;
 return !!ts.resolveModuleName(spec,file,getRelativeResolutionOptions(),ts.sys,cache).resolvedModule;
}

function sourceCycles(files, readText= f=>fs.readFileSync(f,'utf8'), trees=null) {
 const known=new Set(files), active=new Set(),done=new Set(),cycles=[];
 function visit(file,stack){
  if(active.has(file)){cycles.push([...stack.slice(stack.indexOf(file)),file]);return;}
  if(done.has(file))return;
  active.add(file);
  const text=readText(file);
  for(const spec of imports(file,text,trees?.get(file))){
   if(!spec.startsWith('.'))continue;
   const base=path.resolve(path.dirname(file),spec);
   const target=[base,base+'.ts',base+'.tsx',base+'/index.ts',base+'/index.tsx'].find(p=>known.has(p));
   if(target)visit(target,[...stack,file]);
  }
  active.delete(file);done.add(file);
 }
 for(const file of files)visit(file,[]);
 return cycles;
}

// Prevent account-security or pure ProductClient type imports from leaking back
// through delivery-board.
function deliveryBoardBoundaryViolation(file, tree) {
 const ts = getTs();
 const violations = [];
 for (const stmt of tree.statements) {
  if (!ts.isImportDeclaration(stmt) || !ts.isStringLiteralLike(stmt.moduleSpecifier)) continue;
  const spec = stmt.moduleSpecifier.text;
  if (spec !== '@bthwani/ui/delivery-board' && spec !== '../delivery-board') continue;
  const named = stmt.importClause?.namedBindings;
  if (!named || !ts.isNamedImports(named)) continue;
  const names = named.elements.map(e => (e.propertyName || e.name).text);
  for (const n of names) {
   if (n === 'PasswordPanel' || n === 'AccountSessions')
    violations.push(spec + ' must not export ' + n + '; import from @bthwani/ui/account-security');
  }
  if (names.length === 1 && names[0] === 'Client')
   violations.push(spec + ' Client-only import; use ProductClient from @bthwani/api-client');
 }
 return violations;
}
function filenameConventionViolation(file) {
 const base = path.basename(file);
 if (!/\.(ts|tsx)$/.test(base) || base.endsWith('.d.ts')) return;
 const stem = base.replace(/(\.(native|web|test|spec))?\.(ts|tsx)$/, '');
 // Reject camelCase filenames outside use* React hooks.
 if (/^[a-z]+[A-Z][a-zA-Z0-9]*$/.test(stem) && !stem.startsWith('use')) {
  return 'use PascalCase for components or kebab-case for modules/helpers (hooks use use*)';
 }
}
function check() {
 const ts = getTs();
 const errors=[], units=new Map(), roles=['customer','merchant','captain','operator'];
 const resolutionCache=ts.createModuleResolutionCache(root, f=>f, getRelativeResolutionOptions());
 const fail=(where,msg)=>errors.push(where+': '+msg);
 for(const kind of ['apps','packages']) for(const ent of fs.readdirSync(path.join(root,kind),{withFileTypes:true})) {
  if(!ent.isDirectory() || ent.name.startsWith('.'))continue;
  const dir=path.join(root,kind,ent.name), manifestPath=path.join(dir,'package.json');
  if(!fs.existsSync(manifestPath)){fail(dir,'missing package manifest');continue;}
  const manifest=read(manifestPath),name=manifest.name;
  if(name!=='@bthwani/'+ent.name || units.has(name))fail(dir,'noncanonical or duplicate package name');
  if(kind==='apps' && !roles.includes(ent.name))fail(dir,'unadmitted application target');
  units.set(name,{name,kind,dir,manifest});
 }
 for(const role of roles)if(!units.has('@bthwani/'+role))fail(role,'missing admitted application');
 for(const u of units.values()) {
  const label=path.relative(root,u.dir), req=createRequire(path.join(u.dir,'package.json'));
  for(const [name,version] of Object.entries(dependencyNames(u))) {
   if(!name.startsWith('@bthwani/'))continue;
   const v=units.get(name);
   if(!v || v.kind!=='packages' || version!=='workspace:*')fail(label,'invalid workspace dependency '+name);
   else if(['@bthwani/api-client','@bthwani/design-system'].includes(u.name) && name==='@bthwani/ui')
    fail(label,'Platform-independent packages must not depend on UI');
  }
  if (['@bthwani/operator','@bthwani/api-client','@bthwani/design-system'].includes(u.name))
   for (const name of Object.keys(dependencyNames(u)))
    if (/^(?:expo(?:-|$)|@expo\/|react-native(?:-|$))/.test(name))
     fail(label,'Platform-independent package must not declare '+name);
  if(u.kind==='apps' && u.name!=='@bthwani/operator'){
   if(fs.existsSync(path.join(u.dir,'app')) || !fs.existsSync(path.join(u.dir,'src/app/_layout.tsx')))fail(label,'Expo requires one src/app route root');
  }
  for(const [key,target] of Object.entries(u.manifest.exports || {})) {
   if(typeof target!=='string' || !target.startsWith('./src/') || !inside(path.resolve(u.dir,target),path.join(u.dir,'src')) || !fs.existsSync(path.resolve(u.dir,target)))fail(label,'invalid source export '+key);
   if(u.name==='@bthwani/ui' && key.startsWith('./shared/') &&
      (typeof target!=='string' || !target.startsWith('./src/shared/')))
    fail(label,'Shared UI exports must resolve inside src/shared: '+key);
  }
  const unitFiles=sources(u.dir);
  const parsed=new Map();
  for(const f of unitFiles){
   const text=fs.readFileSync(f,'utf8');
   parsed.set(f,{text,tree:ts.createSourceFile(f,text,ts.ScriptTarget.Latest,true)});
  }
  const trees=new Map([...parsed].map(([f,entry])=>[f,entry.tree]));
  if(u.kind==='apps')for(const cycle of sourceCycles(unitFiles,f=>parsed.get(f).text,trees))fail(label,'source dependency cycle: '+cycle.map(f=>path.relative(root,f)).join(' -> '));
  for(const f of unitFiles){
   const {text,tree}=parsed.get(f);
   if((u.kind==='apps'&&u.name!=='@bthwani/operator')||u.name==='@bthwani/ui')
    for(const override of directionOverrides(f,text,tree))fail(path.relative(root,f),'layout direction is owned by the platform: '+override);
   const nameViolation = filenameConventionViolation(f);
   if (nameViolation) fail(path.relative(root,f),nameViolation);
   if(u.kind==='apps'||u.name==='@bthwani/ui')for(const color of rawColors(f,text,tree))fail(path.relative(root,f),'literal visual color outside design owner: '+color);
   for(const violation of deliveryBoardBoundaryViolation(f,tree))fail(path.relative(root,f),violation);
   for(const spec of imports(f,text,tree)){
    const why=importViolation(u,f,spec,units)||featureBoundaryViolation(u,f,spec);
    if(why){fail(path.relative(root,f),spec+' — '+why);continue;}
    if(!relativeImportExists(f,spec,resolutionCache)){
     fail(path.relative(root,f),spec+' — unresolved relative import');continue;
    }
    if(!spec.startsWith('@bthwani/'))continue;
    const name=spec.split('/').slice(0,2).join('/'),target=units.get(name),key=spec===name?'.':'.'+spec.slice(name.length);
    try{
     if(fs.realpathSync(req.resolve(spec))!==fs.realpathSync(path.resolve(target.dir,target.manifest.exports[key])))fail(path.relative(root,f),'stale or incorrect source resolution '+spec);
    }catch(e){fail(path.relative(root,f),'unresolved workspace export '+spec);}
   }
  }
 }
 for(const c of cycles(units))fail('dependency cycle',c);
 // Contracts and design sources must not depend on UI, even indirectly.
 for (const name of ['@bthwani/api-client','@bthwani/design-system']) {
  const chain = dependencyPath(units, name, '@bthwani/ui');
  if (chain) fail(name, 'UI dependency crosses platform boundary: '+chain.join(' -> '));
 }

 const shared=units.get('@bthwani/ui');
 if(shared)for(const role of roles.filter(r=>r!=='operator'))for(const lib of ['react','react-native','expo','expo-font']){
  const app=units.get('@bthwani/'+role);if(!app)continue;
  try{
   const resolve=u=>fs.realpathSync(createRequire(path.join(u.dir,'package.json')).resolve(lib));
   if(resolve(app)!==resolve(shared))fail(role,'multiple resolved instances of '+lib);
  }catch(e){fail(role,'missing shared runtime '+lib);}
 }
 if(errors.length){console.error(errors.join('\n'));process.exitCode=1;}
 else console.log('PASS workspace names, imports, exports, dependency direction, cycles, resolved runtime owners and literal UI colors');
}
module.exports={directionOverrides,imports,importViolation,cycles,rawColors,dependencyPath,featureBoundaryViolation,sourceCycles,relativeImportExists,deliveryBoardBoundaryViolation,filenameConventionViolation};
if(require.main===module)check();
