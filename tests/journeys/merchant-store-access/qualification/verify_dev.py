import datetime as datetimelib
import uuid as uuidlib
import sys, select
import concurrent.futures
import re, shutil, signal, hashlib, html.parser, os, pathlib, secrets, subprocess as sp, tempfile, time, socket, json, uuid, urllib.request, urllib.error, urllib.parse, http.cookiejar
import functools, http.server, threading, runpy
from postman_evidence import run_collection
from runtime_binaries import runtime_binary
ROOT=pathlib.Path(os.environ['BTHWANI_WORKTREE']).resolve()
P=ROOT/'backend'
APP=ROOT/'apps/merchant'
TEST=pathlib.Path(__file__).resolve().parent
JOURNEYS=ROOT/'tests/journeys'
sys.path.insert(0,str(JOURNEYS/'_shared'))
from commission_policy import configure_synthetic_commission
from order_payment import pay_order, reviewed_payment
BATCHABLE_JOURNEYS=('store-staff-scope','notification-scope','dispatch-safety','operator-store-navigation','draft-restore','shared-catalogue','store-appearance','addresses-browser','delivery-sources','merchant-orders','order-readback','support','favorites','account-security','account-recovery','customer-order-qualification','order-history-browser','branches','pickup-branch','settlement','wallet-recovery','wallet-ownership','merchant-wallet-ownership','captain-wallet-ownership','merchant-payout','captain-earnings','captain-payout','stock-transfer','after-delivery-review','return-payment-evidence','inspected-refund','partial-inspected-refund','multiline-inspected-refund','live-location','mission-history','commerce-admin-foundations','mobility-logistics','agreement-preview','merchant-agreement','platform-cash','ledger-reconciliation','captain-maintenance','vehicle-fuel','marketing-campaigns','coupon-concurrency','captain-assignment','marketplace-consent','stock-count','merchant-stock-signals','catalogue-public','embedded-preview','replenishment','shipment-unit','branch-bundle')
PRIMARY_MODES=('runtime-only','catalogue-browser-only','public-gtin-only','marketplace-basket-only','catalogue-pages-only','stock-count-only','purchase-receipt-history-only','captain-offer-clock-only','pickup-upgrade-only','return-review-upgrade-only','replenishment-only')
BATCHABLE_JOURNEYS += ('merchant-order-attention','parcel-policy','vehicle-registry','vehicle-assignment','customer-order-action-recovery','commission-policy','coupon-inspected-refund','store-agreement-gap','measured-quantity','measured-procurement','shopping-attention','operator-expired-offer-attention','customer-order-history-search',)
BATCHABLE_JOURNEYS += ('store-index-html','platform-categories','city-hours')
def parse_cli(argv):
 primary='full'; journeys=[]; i=0; saw_primary=False
 while i<len(argv):
  arg=argv[i]
  if arg in ('--journeys','--with-journeys'):
   if i+1>=len(argv): raise SystemExit(f'{arg} requires a comma-separated journey list')
   for item in argv[i+1].split(','):
    if item not in BATCHABLE_JOURNEYS: raise SystemExit(f'Unknown journey: {item}')
    if item not in journeys: journeys.append(item)
   if arg=='--journeys':
    if saw_primary: raise SystemExit('--journeys cannot be combined with a primary mode')
    primary=None
   i+=2
  elif arg.startswith('--') and arg.endswith('-only'):
   name=arg[2:-5]
   if arg[2:] in PRIMARY_MODES:
    if primary is None or saw_primary: raise SystemExit('Conflicting mode flags')
    primary=arg[2:]; saw_primary=True
   elif name in BATCHABLE_JOURNEYS:
    if saw_primary or journeys: raise SystemExit('Conflicting mode flags')
    primary=None; journeys.append(name)
   else:
    raise SystemExit(f'Unknown mode: {arg}')
   i+=1
  else:
   raise SystemExit(f'Unknown argument: {arg}')
 if primary is None and not journeys:
  raise SystemExit('--journeys requires at least one journey')
 return primary, journeys
primary_mode,focused_journeys=parse_cli(sys.argv[1:])
sharded_journeys={x.strip() for x in os.environ.get('BTHWANI_SHARDED_JOURNEYS','').split(',') if x.strip()}
active_mode=None
tag='bthwani-repro-dev-'+secrets.token_hex(5)
db=tag+'-db'; kr=tag+'-kratos'; net=tag+'-net'
pg='postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328'
ki='oryd/kratos@sha256:2a13bb8d362c7a7ae33bd7c0f5168aee46921f15c916a06346db91c06dc76643'
pw=secrets.token_hex(24); rp=secrets.token_hex(24)
owned=[]; network=False; proc=None; recovery_gateway=None; recovery_ui=[]; checks=0; stage='setup'
provider_build=None
def run(*args, input=None, timeout=60):
 r=sp.run(args,input=input,text=True,capture_output=True,timeout=timeout)
 if r.returncode:
  safe=re.sub(r'[0-9a-f]{24,}', '[redacted]', r.stderr)
  safe=re.sub(r'postgres(?:ql)?://[^\s"\']+', '[dsn redacted]', safe)
  if safe.strip(): print('DIAGNOSTIC',safe[-1500:],flush=True)
  raise RuntimeError(f'{stage}: {args[0]} exit {r.returncode}')
 return r.stdout.strip()
def docker(*args): return run('docker',*args)
def launch(name,*args):
 # Create first so a failed start still leaves an owned cleanup target.
 container=docker('create','--name',name,*args)
 owned.append(container)
 docker('start',container)
def stop_api(process):
 if process.poll() is None:
  process.terminate()
  try:process.wait(timeout=7)
  except sp.TimeoutExpired:
   process.kill();process.wait(timeout=5)
   raise RuntimeError('API failed to drain')
def sql(q, database='stores'): return docker('exec',db,'psql','-X','-v','ON_ERROR_STOP=1','-U','postgres','-d',database,'-At','-c',q)
@functools.lru_cache(maxsize=8)
def store_category_id(name):
 if name not in ('المطاعم','البقالات والسوبر ماركت','المخابز والحلويات'):raise ValueError('unknown fixture category')
 return int(sql("SELECT id FROM merchants.discovery_categories WHERE name_ar='"+name+"'"))
def draft_payload(profile):
 return {k:v for k,v in profile.items() if k!='activity'}
def wait(fn):
 for i in range(180):
  try:
   if fn(): return
  except Exception: pass
  time.sleep(.25)
 raise RuntimeError(stage+': readiness timeout')
def port(name,p):
 return int(docker('port',name,str(p)+'/tcp').removeprefix('127.0.0.1:'))
def call(base,path,method='GET',body=None,headers=None,*,timeout=5):
 h={'Accept':'application/json',**(headers or {})}
 if body is not None: h['Content-Type']='application/json'
 req=urllib.request.Request(base+path,data=None if body is None else json.dumps(body).encode(),headers=h,method=method)
 try:
  with urllib.request.urlopen(req,timeout=timeout) as r: return r.status,json.loads(r.read() or b'null')
 except urllib.error.HTTPError as e:
  return e.code,None
def check(name,condition):
 global checks
 if not condition: raise AssertionError(name)
 checks+=1; print('PASS',name,flush=True)
def token(t): return {'X-Session-Token':t}
def seed_transfer(reference,person,gross,currency='YER',fee=0,status='confirmed',provider='synthetic-a'):
 # Fixtures bind a synthetic provider wallet to its owner through the database
 # owner. The application sees only the provider and original transfer reference.
 person=int(person)
 if provider not in ('synthetic-a','synthetic-b'): raise ValueError('invalid fixture provider')
 wallet=str(uuid.uuid5(uuid.NAMESPACE_URL,f'bthwani:{provider}:person:{person}'))
 sql(f"INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id) VALUES ('{provider}','{wallet}',{person}) ON CONFLICT DO NOTHING")
 evidence={'provider':provider,'reference':reference,'walletReference':wallet,'status':status,
           'currency':currency,'grossMinor':gross,'feeMinor':fee,'netMinor':gross-fee}
 return call(provider_url,'/admin/transfers','POST',evidence,{'Authorization':'Bearer '+provider_admin})
def credit_fixture(body,headers):
 provider='synthetic-a'
 reference=body['requestId']
 status,_=seed_transfer(reference,body['personId'],body['amountMinor'],body['currency'])
 if status!=200:return status,None
 return call(url,'/operator/wallets/reconcile','POST',{'provider':provider,'reference':reference},headers)
subjects_by_token={}
def register(i):
 e=f'probe-{i}-{secrets.token_hex(5)}@example.invalid'; password=secrets.token_urlsafe(30)
 s,f=call(kurl,'/self-service/registration/api')
 assert s==200
 # Allow slow fixture provisioning without replaying a timed-out registration.
 s,v=call(kurl,'/self-service/registration?flow='+f['id'],'POST',{'method':'password','password':password,'traits':{'email':e}},timeout=20)
 assert s in (200,201) and v['session_token'], f'synthetic registration returned HTTP {s}'
 subjects_by_token[v['session_token']]=v['identity']['id']
 return v['identity']['id'],v['session_token'],e,password
def verify_remaining():
  global stage
  stage='browser logout'
  st,flow=browser_call(b1,'/self-service/logout/browser')
  check('browser logout flow available',st==200 and isinstance(flow,dict))
  u=urllib.parse.urlparse(flow['logout_url'])
  check('logout target same origin',u.scheme+'://'+u.netloc==url and u.path=='/self-service/logout')
  st,_=browser_call(b1,u.path+'?'+u.query)
  check('browser logout accepted',st in (200,204,302,303))
  check('browser logged-out cookie denied',browser_call(b1,'/stores')[0]==401)
  stage='logout'; s,_=call(kurl,'/self-service/logout/api','DELETE',{'session_token':a[1]})
  check('logout accepted',s==204)
  check('logged-out token denied by backend',get('/stores',a[1])[0]==401)
  stage='relogin'; s,f=call(kurl,'/self-service/login/api');assert s==200
  s,v=call(kurl,'/self-service/login?flow='+f['id'],'POST',{'method':'password','identifier':a[2],'password':a[3]});assert s==200
  check('same provider identity on relogin',v['session']['identity']['id']==a[0])
  check('relogin does not restore revoked grant',get('/stores',v['session_token'])==(200,[]))
  stage='mapping removal';sql('DELETE FROM identity.identity_links WHERE person_id=2')
  check('removed mapping denied',get('/stores',b[1])[0]==403)
  stage='provider outage'; docker('stop',kr)
  check('browser provider outage fails closed',browser_call(b2,'/stores')[0]==503)
  check('provider unavailable fails closed',get('/stores',v['session_token'])[0]==503)
  print('RESULT',checks,'checks passed',flush=True)

try:
 stage='network'; docker('network','create',net); network=True
 # Focused journeys use fresh disposable data and do not restart Postgres.
 # Preserve disk-backed behavior for full runtime, --runtime-only, and upgrade qualification.
 db_storage=('--tmpfs','/var/lib/postgresql:rw,size=256m') if primary_mode is None else ()
 stage='postgres'; stats_args=('postgres','-c','shared_preload_libraries=pg_stat_statements') if 'order-readback' in focused_journeys else (); launch(db,'--network',net,'--network-alias','db',*db_storage,'-p','127.0.0.1::5432','-e','POSTGRES_PASSWORD='+pw,'-e','POSTGRES_DB=kratos',pg,*stats_args)
 wait(lambda: docker('exec',db,'pg_isready','-h','127.0.0.1','-U','postgres','-d','kratos'))
 dp=port(db,5432)
 sql('CREATE DATABASE stores','postgres')
 sql("CREATE ROLE scope_runtime LOGIN PASSWORD '"+rp+"'")
 stage='locked goose'
 migration=[os.environ['BTHWANI_LOCKED_MIGRATE'],str(P/'database/migrations'),'up']
 migration_env={**os.environ,'BTHWANI_MIGRATION_DSN':f'postgres://postgres:{pw}@127.0.0.1:{dp}/stores?sslmode=disable'}
 def migrate(*args):
  return sp.run([*migration,*args],env=migration_env,capture_output=True,text=True,timeout=100)
 version=lambda:sql('SELECT max(version_id) FROM public.goose_db_version WHERE is_applied')
 latest=max(int(path.name.split('_',1)[0]) for path in (P/'database/migrations').glob('*.sql'))
 target=('71',) if primary_mode=='pickup-upgrade-only' else ('73',) if primary_mode=='return-review-upgrade-only' else ('217',) if focused_journeys==['multiline-inspected-refund'] and primary_mode is None else ('216',) if focused_journeys==['partial-inspected-refund'] and primary_mode is None else ('215',) if focused_journeys==['inspected-refund'] and primary_mode is None else ()
 check('runtime reaches requested migration',migrate(*target).returncode==0 and version()==(target[0] if target else str(latest)))
 check('draft repeat is a no-op','MIGRATION_APPLIED_COUNT 0' in migrate(*target).stdout)
 stage='synthetic payment provider'
 provider_build=tempfile.TemporaryDirectory(prefix='bthwani-payment-provider-')
 provider_binary=runtime_binary('synthetic-payment-provider', pathlib.Path(provider_build.name),
                                './cmd/synthetic-payment-provider', cwd=P, linux=True)
 provider_read=secrets.token_hex(32); provider_admin=secrets.token_hex(32); provider_payout=secrets.token_hex(32)
 provider_state=pathlib.Path(provider_build.name)/"payout-state"
 provider_state.mkdir(mode=0o700)
 # Docker may allocate a different ephemeral published port on restart.
 # Keep the provider origin stable for original-reference recovery.
 with socket.socket() as listener:
  listener.bind(('127.0.0.1',0)); provider_port=listener.getsockname()[1]
 launch(tag+'-payments','--network',net,'--read-only','--cap-drop','ALL',
        '-p',f'127.0.0.1:{provider_port}:8080','--user',f'{os.getuid()}:{os.getgid()}',
        '-v',str(provider_binary)+':/synthetic-payment-provider:ro','-v',str(provider_state)+':/payout-state',
        '-e','SYNTHETIC_READ_TOKEN='+provider_read,'-e','SYNTHETIC_ADMIN_TOKEN='+provider_admin,
        '-e','SYNTHETIC_PAYOUT_TOKEN='+provider_payout,'-e','SYNTHETIC_PAYOUT_STATE=/payout-state/payouts.json',
        '--entrypoint','/synthetic-payment-provider',pg)
 provider_url=f'http://127.0.0.1:{port(tag+"-payments",8080)}'
 wait(lambda:call(provider_url,'/health')[0]==200)
 os.environ['BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_URL']=provider_url
 os.environ['BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_TOKEN']=provider_read
 os.environ['BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN']=provider_payout
 if len(focused_journeys)>1 or (focused_journeys and primary_mode is not None):
  sql('CREATE DATABASE stores_template TEMPLATE stores','postgres')
 stage='kratos config'
 with tempfile.TemporaryDirectory(prefix='bthwani-identity-fixture-') as td:
  t=pathlib.Path(td);t.chmod(0o755)
  with socket.socket() as s: s.bind(('127.0.0.1',0)); kp=s.getsockname()[1]
  kurl=f'http://127.0.0.1:{kp}'
  with socket.socket() as sock: sock.bind(('127.0.0.1',0)); bp=sock.getsockname()[1]
  browser_origin=f'http://127.0.0.1:{bp}'
  role_origins={}
  cfg=json.loads((ROOT/'infra/dev/identity/kratos.json').read_text())
  cfg['dsn']=f'postgres://postgres:{pw}@db:5432/kratos?sslmode=disable'
  cfg['secrets']={'cookie':[secrets.token_hex(16)],'cipher':[secrets.token_hex(16)]}
  cfg['selfservice']['methods']['password']['config']={'haveibeenpwned_enabled':False}
  if 'account-recovery' in focused_journeys:
   stage='synthetic recovery delivery'
   sink=tag+'-mail'
   sink_token=secrets.token_hex(32)
   sink_token_file=t/'mail-sink-token'
   sink_token_file.write_text(sink_token)
   sink_token_file.chmod(0o600)
   sink_binary=runtime_binary('mail-sink', t, str(ROOT/'infra/dev/identity/mail-sink.go'), cwd=ROOT, linux=True)
   launch(sink,'--network',net,'--network-alias','mail-sink','-p','127.0.0.1::8080',
          '-e','MAIL_SINK_LISTEN=:8080','-v',str(sink_token_file)+':/run/mail-sink-token:ro',
          '-v',str(sink_binary)+':/mail-sink:ro','--entrypoint','/mail-sink',pg)
   sink_url='http://127.0.0.1:'+str(port(sink,8080))
   cfg['courier']['smtp']['connection_uri']='smtp://mail-sink:1025/?disable_starttls=true'
  old=cfg['serve']['public']['base_url'].rstrip('/')
  # The role gateway must receive the real configured provider redirect so its
  # settings-origin rewrite is exercised. Other focused fixtures use loopback.
  if 'account-recovery' not in focused_journeys:
   cfg=json.loads(json.dumps(cfg).replace(old,browser_origin))
  (t/'kratos.json').write_text(json.dumps(cfg)); (t/'identity.schema.json').write_bytes((ROOT/'infra/dev/identity/identity.schema.json').read_bytes())
  (t/'kratos.json').chmod(0o644); (t/'identity.schema.json').chmod(0o644)
  stage='kratos migrate'; docker('run','--rm','--network',net,'-v',td+':/probe:ro',ki,'migrate','sql','-e','--yes','--config','/probe/kratos.json')
  stage='kratos serve'; launch(kr,'--network',net,'--network-alias','kratos','-v',td+':/probe:ro','-p',f'127.0.0.1:{kp}:4433',ki,'serve','--dev',*(['--watch-courier'] if 'account-recovery' in focused_journeys else []),'--config','/probe/kratos.json')
  wait(lambda: call(kurl,'/health/ready')[0]==200)
  check('public loopback only; admin unpublished',docker('port',kr)=='4433/tcp -> 127.0.0.1:'+str(kp))
  def seed_base():
   global a,b,c,stage
   stage='register'; a=register(1);b=register(2);c=register(3)
   check('three distinct real identities',len({a[0],b[0],c[0]})==3)
   stage='seed'; sql(f"INSERT INTO identity.people VALUES (1),(2); INSERT INTO merchants.stores VALUES(10,'Store A'),(20,'Store B'); INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(1,10),(2,20); INSERT INTO identity.identity_links VALUES ('{a[0]}',1),('{b[0]}',2);")
   sql("INSERT INTO merchants.merchants VALUES (101,1,'active'),(102,2,'active'); INSERT INTO merchants.store_owners VALUES (10,101),(20,102)")
   check('runtime cannot assign ownership or admit Merchants',sql("SELECT NOT has_table_privilege('scope_runtime','merchants.merchants','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','merchants.store_owners','INSERT,UPDATE,DELETE')")=='t')
  seed_base()
  def start_api(binary):
   customer_index='store-index-html' in focused_journeys
   server=sp.Popen([str(binary)],stdout=sp.PIPE,stderr=sp.DEVNULL,text=True,env={**os.environ,'BTHWANI_API_SYNTHETIC_LOCAL':'1','BTHWANI_API_RUNTIME_DSN':f'postgres://scope_runtime:{rp}@127.0.0.1:{dp}/stores?sslmode=disable','BTHWANI_API_IDENTITY_URL':kurl,'BTHWANI_API_LISTEN':f'127.0.0.1:{bp}','BTHWANI_API_BROWSER_ORIGIN':'','BTHWANI_API_BROWSER_ORIGINS':','.join([browser_origin,*role_origins.values()]) if role_origins else '','BTHWANI_API_WEB_ROOT':str((ROOT/'apps/customer' if customer_index else APP)/'dist'),'BTHWANI_API_CUSTOMER_WEB_ORIGIN':browser_origin if customer_index else ''})
   # The API writes its loopback URL in one short line. Never wait for a newline.
   if not select.select([server.stdout],[],[],15)[0]:
    stop_api(server)
    raise RuntimeError('API startup timeout')
   if os.read(server.stdout.fileno(),256) != (browser_origin+'\n').encode():
    stop_api(server)
    raise RuntimeError('unexpected API startup address')
   return server
  stage='backend'
  api_binary=P/'bthwani-api'
  if primary_mode!='return-review-upgrade-only' and os.environ.get('BTHWANI_QUALIFICATION_BIN_DIR'):
   if not api_binary.is_file() or not os.access(api_binary, os.X_OK):
    raise RuntimeError('same-run backend/bthwani-api artifact is missing or not executable')
  elif primary_mode!='return-review-upgrade-only':
   latest_src=0.0
   for sub in ('cmd','internal','contracts'):
    root_sub=P/sub
    if root_sub.is_dir():
     for f in root_sub.rglob('*'):
      if f.is_file() and f.suffix in ('.go','.sql','.json','.yaml') and not f.name.endswith('_test.go'):
       latest_src=max(latest_src,f.stat().st_mtime)
   for extra in (P/'go.mod',P/'go.sum'):
    if extra.is_file():
     latest_src=max(latest_src,extra.stat().st_mtime)
   if not api_binary.is_file() or api_binary.stat().st_mtime < latest_src:
    go_bin=os.environ.get('BTHWANI_GO') or shutil.which('go')
    if not go_bin:
     raise RuntimeError('backend/bthwani-api is stale or missing and BTHWANI_GO is unset')
    print('INFO rebuilding stale backend/bthwani-api from current sources',flush=True)
    sp.run([go_bin,'build','-mod=readonly','-o',str(api_binary),'./cmd/api'],cwd=P,check=True)
  legacy_api=os.environ['BTHWANI_PREVIOUS_API'] if primary_mode=='return-review-upgrade-only' else api_binary
  if any(mode in focused_journeys for mode in ('account-recovery','platform-categories','customer-order-qualification','wallet-recovery','wallet-ownership','merchant-wallet-ownership','captain-wallet-ownership','merchant-payout','captain-earnings','captain-payout','inspected-refund','partial-inspected-refund','multiline-inspected-refund','coupon-inspected-refund')):
   stage='account recovery role gateway'
   class RecoveryUIHandler(http.server.SimpleHTTPRequestHandler):
    def do_GET(self):
     if urllib.parse.urlsplit(self.path).path in ('/','/recovery','/settings'):
      self.path='/index.html'
     super().do_GET()
    def log_message(self,format,*args): pass
   with socket.socket() as sock: sock.bind(('127.0.0.1',0)); gp=sock.getsockname()[1]
   routes=[]
   for role in ('customer','merchant','captain','operator'):
    ui=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(RecoveryUIHandler,directory=str(ROOT/'apps'/role/'dist')))
    recovery_ui.append(ui)
    threading.Thread(target=ui.serve_forever,daemon=True).start()
    role_origins[role]=f'http://{role}.localhost:{gp}'
    routes.append({'hosts':[f'{role}.localhost:{gp}'],'ui':f'http://127.0.0.1:{ui.server_port}','mode':'metro'})
   gateway_binary=runtime_binary('recovery-gateway', t, str(ROOT/'infra/dev/gateway/main.go'), cwd=ROOT)
  proc=start_api(legacy_api)
  if role_origins:
   recovery_gateway=sp.Popen([str(gateway_binary)],stdout=sp.DEVNULL,stderr=sp.DEVNULL,
    env={**os.environ,'DEV_LISTEN':f'127.0.0.1:{gp}','DEV_API':browser_origin,'DEV_REPO_ROOT':str(ROOT),'DEV_ROUTES':json.dumps(routes)})
   def gateway_ready():
    if recovery_gateway.poll() is not None: return False
    with socket.socket() as probe:
     probe.settimeout(1)
     return probe.connect_ex(('127.0.0.1',gp))==0
   wait(gateway_ready)
  def reset_stores_and_api():
   global proc,stage
   if proc:
    stop_api(proc)
    proc=None
   sql('DROP DATABASE IF EXISTS stores WITH (FORCE)','postgres')
   sql('CREATE DATABASE stores TEMPLATE stores_template','postgres')
   seed_base()
   stage='backend'
   proc=start_api(legacy_api)
  url=browser_origin
  def get(path,t=None,h=None): return call(url,path,headers={**(token(t) if t else {}),**(h or {})})
  def seed_legacy_item(path,body,headers):
   # Isolated historical data for journeys unrelated to identity creation.
   # New identities are created through the Operator catalogue in its own journey.
   sid=int(re.fullmatch(r'/stores/([0-9]+)/items',path).group(1))
   session=headers.get('X-Session-Token')
   status,items=get(f'/stores/{sid}/items',session)
   if status!=200:return status,None
   subject=subjects_by_token[session]
   def literal(value):return "'"+str(value).replace("'","''")+"'"
   if not all(k in body for k in ('requestId','title','unit','priceMinor','currency','stockQty','available')):
    return 400,None
   if type(body['priceMinor']) is not int or not 0<=body['priceMinor']<=9007199254740991:return 400,None
   result=int(sql("SELECT catalog.create_item("+','.join([
    literal(subject)+'::uuid',str(sid),literal(body['requestId'])+'::uuid',literal(body['title']),literal(body['unit']),
    str(body['priceMinor']),literal(body['currency']),str(body['stockQty']),str(body['available']).lower()
   ])+")"))
   if result==0:return 404,None
   if result<0:return 409,None
   status,items=get(f'/stores/{sid}/items',session)
   return (200,next(item for item in items if item['id']==result)) if status==200 else (status,None)
  def store_projection(path,t=None):
   status,value=get(path+'?includeServiceAreas=true',t)
   # Store detail includes the detail-only indexing flag. Compare the shared
   # public fields here and verify the flag independently at its owner.
   if status==200 and path.startswith('/public/stores/') and isinstance(value,dict):
    assert isinstance(value.get('indexable'),bool)
    value={k:v for k,v in value.items() if k not in ('indexable','searchMetadata')}
   return status,value
  def alternate_address_area(city,store_id,operator,merchant):
   status,area=call(url,f"/operator/cities/{city['id']}/service-areas",'POST',{'name':'منطقة اختبار ثانية'},token(operator[1]))
   check('second service area available for address qualification',status==200)
   path=f'/stores/{store_id}/availability?includeServiceAreas=true'
   status,current=get(path,merchant[1])
   assert status==200
   payload={key:current[key] for key in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
   payload['serviceAreaIds']=[a['serviceAreaId'] for a in current['serviceAreas']]+[area['id']]
   check('Store covers both address qualification areas',call(url,path,'PUT',payload,token(merchant[1]))[0]==200)
   return f"{city['name']} — {area['name']}"
  def qualify_branches(store_id,store_name,merchant,foreign,operator):
   endpoint=f'/stores/{store_id}/branches'
   status,city=call(url,'/operator/cities','POST',{'name':'مدينة اختبار الفروع','countryCode':'YE'},token(operator[1]))
   check('operator publishes synthetic branch city',status==200)
   area_path=f"/operator/cities/{city['id']}/service-areas"
   status,area=call(url,area_path,'POST',{'name':'حي اختبار الفروع'},token(operator[1]))
   check('operator publishes canonical branch area',status==200)
   untouched_stock=sql("SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY id),'[]') FROM inventory.stock s")
   untouched_orders=sql("SELECT coalesce(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM commerce.orders o")
   check('branch directory does not invent a default branch for existing Stores',get(endpoint,merchant[1])==(200,[]))
   check('branch directory is private to the current Store owner',get(endpoint,foreign[1])[0]==404 and call(url,endpoint)[0]==401)
   if active_mode=='branches' or os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','branches'],input=json.dumps([url,merchant[2:],foreign[2:],merchant[2:],{'storeId':store_id},store_name,f"{city['name']} — {area['name']}"]),text=True,timeout=80,check=True)
    rows=get(endpoint,merchant[1])[1]
    check('original branch persists exactly once after browser retry',len(rows)==1 and rows[0]['revision']=='1' and rows[0]['enabled'] and rows[0]['name']=='فرع الاختبار')
    row=rows[0]
   else:
    creation={'name':'فرع الاختبار','address':'شارع 11 مبنى 2','serviceAreaId':area['id'],'enabled':True,'revision':'0'}
    path=endpoint+'/f3900000-0000-4000-8000-000000000010'
    status,row=call(url,path,'PUT',creation,token(merchant[1]))
    check('branch registers under current Store and the same retry is idempotent',status==200 and row['revision']=='1' and call(url,path,'PUT',creation,token(merchant[1]))==(200,row))
   path=endpoint+'/'+row['id']
   write={k:row[k] for k in ('name','address','serviceAreaId','enabled','revision')}
   check('branch writes are owner scoped and duplicate sites cannot be created under new UUIDs',
    call(url,path,'PUT',{**write,'name':'اسم آخر'},token(foreign[1]))[0]==404 and
    call(url,endpoint+'/f3900000-0000-4000-8000-000000000011','PUT',{**write,'revision':'0'},token(merchant[1]))[0]==409)
   geo_path=f"/operator/service-areas/{area['id']}"
   if os.environ.get('BTHWANI_BRANCH_OPERATOR')=='1' or os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--branch-geography'],input=json.dumps([url,operator[2:],{'id':area['id'],'name':area['name'],'cityId':city['id']}]),text=True,timeout=65,check=True)
    status=200
   else:
    status,_=call(url,geo_path,'PUT',{'name':area['name'],'active':False,'revision':area['revision']},token(operator[1]))
   check('retiring geography suspends effective readiness without deleting the branch or changing its revision',
    status==200 and get(endpoint,merchant[1])==(200,[{**row,'areaActive':False}]))
   status,stopped=call(url,path,'PUT',{**write,'enabled':False},token(merchant[1]))
   check('merchant can stop a branch after area retirement and cannot re-enable through inactive geography',
    status==200 and stopped['revision']=='2' and not stopped['enabled'] and not stopped['areaActive'] and
    call(url,path,'PUT',{**write,'revision':'2'},token(merchant[1]))[0]==409)
   restored=call(url,geo_path,'PUT',{'name':area['name'],'active':True,'revision':str(int(area['revision'])+1)},token(operator[1]))
   check('stale edit cannot overwrite latest branch and restored area permits a fresh enable',
    restored[0]==200 and call(url,path,'PUT',{**write,'name':'تعديل متأخر'},token(merchant[1]))[0]==409 and
    call(url,path,'PUT',{**write,'revision':'2'},token(merchant[1]))==(200,{**row,'revision':'3'}))
   check('directory does not rewrite existing stock, orders or public Store payload',
    untouched_stock==sql("SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY id),'[]') FROM inventory.stock s") and
    untouched_orders==sql("SELECT coalesce(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM commerce.orders o") and
    get('/public'+endpoint)[0]==404 and 'branches' not in get(f'/public/stores/{store_id}')[1])
   check('runtime cannot read or write raw branches',sql("SELECT NOT has_table_privilege('scope_runtime','merchants.store_branches','SELECT,INSERT,UPDATE,DELETE')")=='t')
   return row['id']
  def qualify_pickup(store_id,store_name,city,zone,item,merchant,buyer):
   branch_id='d9700000-0000-4000-8000-000000000001'
   store_path=f'/stores/{store_id}'
   branch_path=store_path+'/branches/'+branch_id
   projection=f'/public/stores/{store_id}?includePickupLocations=true'
   branch={'name':'فرع الاستلام التجريبي','address':'شارع الاختبار 17','serviceAreaId':zone['id'],'enabled':True,'revision':'0'}
   status,created_branch=call(url,branch_path,'PUT',branch,token(merchant[1]))
   check('enabled branch address remains private until explicit opt-in',status==200 and created_branch['pickupPublic'] is False and get(projection)[1]['pickupLocations']==[] and 'pickupLocations' not in get(f'/public/stores/{store_id}')[1])
   items_path=f'/public/stores/{store_id}/items'
   stock_path=f"{store_path}/items/{item['id']}/stock/locations"
   branch_only={'requestId':'d9700000-0000-4000-8000-000000000009','branchId':branch_id,'direction':'to_branch','quantity':item['stockQty'],'revision':item['revision']}
   check('Merchant explicitly puts the Stock at the unpublished branch',call(url,stock_path,'POST',branch_only,token(merchant[1]))[0]==200)
   check('site amounts stay private before publication and branch-only stock is not offered centrally',
    not any(row['id']==item['id'] for row in get(items_path)[1]) and not any(row['id']==item['id'] for row in get(items_path+'?includePickupStock=true')[1]))
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','pickup-branch'],input=json.dumps([url,buyer[2:],buyer[2:],merchant[2:],{'storeId':store_id,'items':[{'itemId':item['id']}],'branchId':branch_id},store_name]),text=True,timeout=105,check=True)
   status,all_orders=get('/orders',buyer[1])
   orders=[o for o in all_orders if o['storeId']==store_id]
   check('one Customer pickup order owns exact immutable branch snapshot',status==200 and len(orders)==1 and orders[0]['pickupLocation']=={'branchId':branch_id,'revision':'4','name':branch['name'],'address':branch['address'],'cityName':city['name'],'serviceAreaName':zone['name']})
   order=orders[0]
   view=order['pickupLocation']
   req_id=sql(f"SELECT request_id FROM commerce.orders WHERE id={order['id']}")
   public_now=get(projection)[1]['pickupLocations']
   check('explicit location is discoverable only through opt-in Store read',public_now==[view] and 'pickupLocations' not in get(f'/public/stores/{store_id}')[1])
   projection_now=next(row for row in get(items_path+'?includePickupStock=true')[1] if row['id']==item['id'])
   check('branch-only offer publishes the available branch quantity, not a summed balance',projection_now['stockQty']==item['stockQty']-1 and projection_now['centralStockQty']==0 and projection_now['pickupStock']==[{'branchId':branch_id,'stockQty':item['stockQty']-1}])
   check('canonical reservation and its movement both name the actual branch Stock',
    sql(f"SELECT count(*) FROM commerce.order_items oi JOIN inventory.stock s ON s.id=oi.stock_id JOIN inventory.reservations r ON r.order_id=oi.order_id AND r.stock_id=oi.stock_id WHERE oi.order_id={order['id']} AND oi.catalog_stock_id=s.parent_stock_id AND s.branch_id='{branch_id}' AND r.state='held'")=='1')
   retired=call(url,branch_path,'PUT',{**branch,'enabled':False,'pickupPublic':False,'revision':'4'},token(merchant[1]))
   check('withdrawing the branch does not rewrite the original order snapshot',retired[0]==200 and get(projection)[1]['pickupLocations']==[] and get(f"/orders/{order['id']}",buyer[1])[1]['pickupLocation']==view)
   body={'requestId':req_id,'storeId':store_id,'handoverMethod':'pickup','pickupSelection':{'branchId':branch_id,'revision':'4'},
         'items':[{'itemId':item['id'],'quantity':1,'expected':{k:item[k] for k in ('title','unit','priceMinor','currency')}}]}
   check('request replay keeps historical pickup after branch withdrawal and cannot change location',call(url,'/orders','POST',body,token(buyer[1]))==(200,order) and call(url,'/orders','POST',{k:v for k,v in body.items() if k!='pickupSelection'},token(buyer[1]))[0]==409)
   check('withdrawn pickup option is refused before reserving stock',call(url,'/orders','POST',{**body,'requestId':'d9700000-0000-4000-8000-000000000002'},token(buyer[1]))[0]==409 and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={order['id']} AND kind='reserve'")=='1')
   check('foreign Customer and runtime cannot read pickup snapshots directly',get(f"/orders/{order['id']}",merchant[1])[0]==404 and sql("SELECT NOT has_table_privilege('scope_runtime','commerce.order_pickup_locations','SELECT,INSERT,UPDATE,DELETE')")=='t')
   actual=get(store_path+'/orders',merchant[1])
   check('merchant sees selected immutable pickup location on its owned order',actual[0]==200 and any(row['id']==order['id'] and row['pickupLocation']==view for row in actual[1]))
   check('customer cancels the branch order after withdrawal',call(url,f"/orders/{order['id']}/cancel",'POST',{'revision':order['revision']},token(buyer[1]))[0]==200)
   released=get(stock_path,merchant[1])[1]
   check('cancel releases once into the same disabled branch without increasing unlocated Stock',
    released['availableQty']==0 and released['branches'][0]['availableQty']==item['stockQty'] and released['branches'][0]['heldQty']=='0' and
    sql(f"SELECT count(*) FROM inventory.movements m JOIN inventory.stock s ON s.id=m.stock_id WHERE m.order_id={order['id']} AND m.kind='release' AND s.branch_id='{branch_id}'")=='1')
   if active_mode=='pickup-branch':
    reactivated=call(url,branch_path,'PUT',{**branch,'pickupPublic':True,'revision':'5'},token(merchant[1]))
    check('explicitly reopening branch makes its location usable again',reactivated[0]==200 and reactivated[1]['revision']=='6')
    zero={'requestId':'d9700000-0000-4000-8000-000000000011','title':'صنف فرع مجاني','unit':'حبة','priceMinor':0,'currency':'YER','stockQty':2,'available':True}
    st,free=seed_legacy_item(store_path+'/items',zero,token(merchant[1]))
    assert st==200
    free_path=f"{store_path}/items/{free['id']}/stock/locations"
    assert call(url,free_path,'POST',{'requestId':'d9700000-0000-4000-8000-000000000012','branchId':branch_id,'direction':'to_branch','quantity':2,'revision':free['revision']},token(merchant[1]))[0]==200
    other=register(72)
    sql(f"INSERT INTO identity.people(id) VALUES (7272); INSERT INTO identity.identity_links VALUES ('{other[0]}',7272)")
    contenders=[(buyer,'d9700000-0000-4000-8000-000000000013'),(other,'d9700000-0000-4000-8000-000000000014')]
    def reserve_branch(entry):
     customer,key=entry
     request={'requestId':key,'storeId':store_id,'handoverMethod':'pickup','pickupSelection':{'branchId':branch_id,'revision':'6'},
         'items':[{'itemId':free['id'],'quantity':2}]}
     return call(url,'/orders','POST',request,token(customer[1]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     race=list(pool.map(reserve_branch,contenders))
    check('two independent Customers cannot reserve the same last units at a branch',sorted(st for st,_ in race)==[200,409] and get(free_path,merchant[1])[1]['branches'][0]['heldQty']=='2')
    won=next(value for st,value in race if st==200)
    order_path=f"{store_path}/orders/{won['id']}/transition"
    for action in ('accept','mark_ready','complete'):
     st,won=call(url,order_path,'POST',{'action':action,'revision':won['revision']},token(merchant[1]))
     check(f'branch-only zero-price order transition {action}',st==200)
    done=get(free_path,merchant[1])[1]
    check('completion consumes the originally allocated branch reservation once with no second debit or money effect',
     won['status']=='completed' and done['availableQty']==0 and done['branches'][0]['availableQty']==0 and done['branches'][0]['heldQty']=='0' and
     sql(f"SELECT count(*) FROM inventory.movements m JOIN inventory.stock s ON s.id=m.stock_id WHERE m.order_id={won['id']} AND m.kind='consume' AND s.branch_id='{branch_id}'")=='1' and
     sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_id={won['id']}")=='0')
  def qualify_public_gtin(d,pub_id,item1):
   global stage
   # Seed a historical Store barcode; only Operator can edit new identities.
   def historical_gtin(expected,code):
    return sql(f"SELECT catalog.set_owner_gtin('{d[0]}'::uuid,{pub_id},{item1['id']},'{expected}','{code}')")
   check('historical offer receives synthetic barcode',historical_gtin('','00000000000017')=='200')
   try:
    path=f'/public/stores/{pub_id}/items'
    st,found=call(url,path+'?includePickupStock=true&q=00000000000017')
    check('public exact barcode returns only eligible offer',st==200 and len(found)==1 and found[0]['id']==item1['id'])
    check('unmatched barcode returns no offers',call(url,path+'?q=00000000000024')==(200,[]))
    market_path='/public/marketplace-items'
    check('marketplace barcode rejects invalid checksum',call(url,market_path+'?gtin=00000000000018')[0]==400)
    check('marketplace barcode rejects duplicate query',call(url,market_path+'?gtin=00000000000017&gtin=00000000000017')[0]==400)
    check('marketplace barcode rejects negative cursor',call(url,market_path+'?gtin=00000000000017&afterId=-1')[0]==400)
    st,market_rows=call(url,market_path+'?gtin=00000000000017')
    check('marketplace barcode returns eligible published offer',st==200 and any(row['id']==item1['id'] and row['storeId']==pub_id for row in market_rows))
    check('marketplace barcode cursor excludes prior offer',all(row['id']>item1['id'] for row in call(url,market_path+'?gtin=00000000000017&afterId='+str(item1['id']))[1]))
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/marketplace-barcode',
      P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':pub_id,'itemId':item1['id']},check)


    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/public-gtin-browser.cjs'],
            input=json.dumps([url,pub_id,item1['id']]),text=True,timeout=45,check=True)
     check('Customer searches published barcode in browser',True)
   finally:
    check('synthetic barcode cleared',historical_gtin('00000000000017','')=='200')
  def qualify_marketplace_basket(d,op,pub_id,item):
   global stage
   stage='focused marketplace basket comparison'
   code='00000000000017'
   def barcode(store,offer,old,new):
    return sql(f"SELECT catalog.set_owner_gtin('{d[0]}'::uuid,{store},{offer},'{old}','{new}')")
   check('source barcode assigned',barcode(pub_id,item['id'],'',code)=='200')
   try:
    st,store=create(d[1],{'name':'متجر المقارنة','requestId':'e5234567-1111-4111-8111-222222222222'})
    check('comparison Store created',st==200)
    sid=store['id']
    check('comparison Store submitted',call(url,f'/stores/{sid}/draft','PUT',
     {'name':'متجر المقارنة','city':'عدن','address':'شارع المعلا','categoryId':store_category_id('المخابز والحلويات'),'revision':'1','stage':'submitted'},token(d[1]))[0]==200)
    check('comparison Store published',call(url,f'/operator/store-submissions/{sid}/decision','POST',
     {'decision':'publish','note':'','revision':'2'},token(op[1]))[0]==200)
    st,target=seed_legacy_item(f'/stores/{sid}/items',{'requestId':'e3234567-1111-4111-8111-222222222222',
     'title':'خبز المقارنة','unit':item['unit'],'priceMinor':200,'currency':'YER','stockQty':5,'available':True},token(d[1]))
    check('comparison offer created',st==200 and barcode(sid,target['id'],'',code)=='200')
    path=f'/public/stores/{pub_id}/basket-marketplace-comparison'
    body={'items':[{'itemId':item['id'],'quantity':2}]}
    st,result=call(url,path,'POST',body)
    check('nonconsenting target is excluded',st==200 and result['stores']==[])
    consent=get(f'/stores/{sid}/marketplace-consent',d[1])[1]
    st,consent=call(url,f'/stores/{sid}/marketplace-consent','PUT',
     {'allowed':True,'revision':consent['revision']},token(d[1]))
    check('comparison Store joins marketplace',st==200 and consent['allowed'])
    before=sql("SELECT (SELECT count(*) FROM inventory.movements)||':'||(SELECT count(*) FROM commerce.orders)||':'||(SELECT count(*) FROM finance.journal_entries)")
    st,result=call(url,path,'POST',body)
    check('HTTP comparison returns exact quantity and current price',st==200 and result['sourceSubtotalMinor']==500 and
     len(result['stores'])==1 and result['stores'][0]['storeId']==sid and result['stores'][0]['subtotalMinor']==400 and
     result['stores'][0]['items'][0]['offer']['id']==target['id'])
    check('comparison leaves stock movements orders and ledger unchanged',
     sql("SELECT (SELECT count(*) FROM inventory.movements)||':'||(SELECT count(*) FROM commerce.orders)||':'||(SELECT count(*) FROM finance.journal_entries)")==before)
    check('comparison excludes insufficient target stock',call(url,path,'POST',{'items':[{'itemId':item['id'],'quantity':6}]})[1]['stores']==[])
    check('comparison rejects duplicate lines and unavailable source quantity',
     call(url,path,'POST',{'items':body['items']*2})[0]==400 and
     call(url,path,'POST',{'items':[{'itemId':item['id'],'quantity':11}]})[0]==409)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/marketplace-basket',
      P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':pub_id,'itemId':item['id'],'targetId':sid},check)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/marketplace-basket-browser.cjs'],
      input=json.dumps([url,pub_id,item['id'],item['title'],sid]),text=True,timeout=60,check=True)
     check('Customer compares and retries in browser',True)
    st,_=call(url,f'/stores/{sid}/marketplace-consent','PUT',
     {'allowed':False,'revision':consent['revision']},token(d[1]))
    check('withdrawal removes comparison target',st==200 and call(url,path,'POST',body)[1]['stores']==[])
   finally:
    check('source barcode cleared',barcode(pub_id,item['id'],code,'')=='200')
  def qualify_stock_count(d,b,op,pub_req,pub_id,item1):
   global stage
   import uuid
   stage='focused central stock count'
   item_path=f"/stores/{pub_id}/items/{item1['id']}"
   snapshot=get(item_path+'/stock',d[1])[1]
   movement=snapshot['recentMovements'][0]['id']
   def count_body(quantity):
    return {'requestId':str(uuid.uuid4()),'stockId':snapshot['stockId'],'expectedMovement':movement,'physicalQty':quantity,'reason':'فرق العد الفعلي'}
   bodies=[count_body(8),count_body(7)]
   def count(body,who=d):return call(url,item_path+'/stock/count','POST',body,token(who[1]))
   check('new counts require evidence',count({k:v for k,v in bodies[0].items() if k!='reason'})[0]==400)
   check('count requires current Store ownership',count(bodies[0],b)[0]==404 and call(url,item_path+'/stock/count','POST',bodies[0])[0]==401)
   with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    results=list(pool.map(count,bodies))
   check('concurrent counts accept one movement revision',sorted(r[0] for r in results)==[200,409])
   winner=next(i for i,r in enumerate(results) if r[0]==200)
   def central_balance():return get(item_path+'/stock',d[1])[1]['availableQty']
   check('winning count changes durable central quantity',central_balance()==bodies[winner]['physicalQty'])
   check('count retry replays and conflicting intent is rejected',count(bodies[winner])==results[winner] and
     count({**bodies[winner],'physicalQty':9})[0]==409 and count({**bodies[winner],'reason':'سبب آخر'})[0]==409)
   check('count returns signed difference and authorized approval',results[winner][1]['reason']=='فرق العد الفعلي' and
     results[winner][1]['differenceQty']==str(bodies[winner]['physicalQty']-snapshot['availableQty']) and
     bool(results[winner][1]['approvedBy']))
   history_path=item_path+'/stock/'+snapshot['stockId']+'/count-approvals'
   status,history=get(history_path,d[1])
   check('owner reads durable count evidence',status==200 and len(history['entries'])==1 and
     history['entries'][0]['requestId']==bodies[winner]['requestId'] and
     history['entries'][0]['differenceQty']==results[winner][1]['differenceQty'])
   check('count history denies foreign access and invalid cursor',get(history_path,b[1])[0]==404 and
     call(url,history_path)[0]==401 and get(history_path+'?before=0',d[1])[0]==400)
   check('count history cursor excludes its own entry',get(history_path+'?before='+movement,d[1])[1]['entries']==[])
   check('count creates exactly one durable receipt and preserves balance on retry',
     sql('SELECT count(*) FROM inventory.central_counts')=='1' and central_balance()==bodies[winner]['physicalQty'])
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/stock-count-browser.cjs'],
      input=json.dumps([url,d[2],d[3],pub_req['name'],pub_id,item1['id']]),text=True,timeout=90,check=True)
    check('Merchant restores an uncertain count in browser',sql('SELECT count(*) FROM inventory.central_counts')=='2')
   st,city=call(url,'/operator/cities','POST',{'name':'مدينة جرد الفرع','countryCode':'YE'},token(op[1]))
   assert st==200
   st,zone=call(url,f"/operator/cities/{city['id']}/service-areas",'POST',{'name':'منطقة جرد الفرع'},token(op[1]))
   assert st==200
   branch='a0710000-0000-4000-8000-000000000020'
   branch_name='فرع الجرد التجريبي'
   st,_=call(url,f'/stores/{pub_id}/branches/{branch}','PUT',
     {'name':branch_name,'address':'شارع الجرد','serviceAreaId':zone['id'],'enabled':True,'revision':'0'},token(d[1]))
   assert st==200
   locations=get(item_path+'/stock/locations',d[1])[1]
   st,_=call(url,item_path+'/stock/locations','POST',
     {'requestId':str(uuid.uuid4()),'branchId':branch,'direction':'to_branch','quantity':3,'revision':locations['revision']},token(d[1]))
   assert st==200
   def branch_balance():return next(row['availableQty'] for row in get(item_path+'/stock/locations',d[1])[1]['branches'] if row['id']==branch)
   central_before_branch=central_balance()
   basis=get(item_path+'/stock/locations',d[1])[1]['branches'][0]['countBasis']
   branch_body={**basis,'requestId':str(uuid.uuid4()),'branchId':branch,'physicalQty':4,'reason':'فرق العد الفعلي'}
   check('branch count requires owner and matching branch',count(branch_body,b)[0]==404 and
     count({**branch_body,'branchId':str(uuid.uuid4())})[0]==404)
   st,receipt=count(branch_body)
   check('branch count records scoped receipt and durable balance',st==200 and receipt['branchId']==branch and
     receipt['availableAfter']==4 and branch_balance()==4 and central_balance()==central_before_branch)
   check('branch count replays exact receipt',count(branch_body)==(st,receipt))
   branch_history=get(item_path+'/stock/'+basis['stockId']+'/count-approvals',d[1])[1]
   check('branch count history stays at its location',len(branch_history['entries'])==1 and
     branch_history['entries'][0]['requestId']==branch_body['requestId'] and
     branch_history['entries'][0]['differenceQty']=='1')
   check('branch count rejects stale movement',count({**branch_body,'requestId':str(uuid.uuid4())})[0]==409)
   check('branch count retry and rejection preserve both balances',branch_balance()==4 and central_balance()==central_before_branch)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/branch-count-browser.cjs'],
      input=json.dumps([url,d[2],d[3],pub_req['name'],pub_id,item1['id'],branch_name]),text=True,timeout=90,check=True)
    check('Merchant restores an uncertain branch count',sql('SELECT count(*) FROM inventory.branch_counts')=='2')
   stock=get(item_path+'/stock',d[1])[1]
   delivery={'requestId':str(uuid.uuid4()),'stockId':stock['stockId'],'quantity':1,'reference':'delivery-1'}
   def receive(body,who=d):return call(url,item_path+'/stock/receipts','POST',body,token(who[1]))
   check('receiving requires current Store ownership',receive(delivery,b)[0]==404)
   st,received=receive(delivery)
   expected=stock['availableQty']+1
   check('receiving records durable central quantity',st==200 and received['availableAfter']==expected and central_balance()==expected)
   check('receiving replays without duplicating stock',receive(delivery)==(st,received) and receive({**delivery,'quantity':2})[0]==409)
   check('duplicate delivery reference is rejected',receive({**delivery,'requestId':str(uuid.uuid4())})[0]==409)
   check('receiving retry and rejection preserve durable central quantity',central_balance()==expected)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/stock-receiving-browser.cjs'],
      input=json.dumps([url,d[2],d[3],pub_req['name'],pub_id,item1['id']]),text=True,timeout=90,check=True)
    check('Merchant restores an uncertain delivery',sql('SELECT count(*) FROM inventory.stock_receipts')=='2')
   branch_before=branch_balance()
   central_before_delivery=central_balance()
   branch_delivery={**delivery,'requestId':str(uuid.uuid4()),'branchId':branch,'reference':'branch-delivery'}
   st,branch_receipt=receive(branch_delivery)
   check('branch delivery records scoped receipt and durable balance',st==200 and branch_receipt['branchId']==branch and
     branch_receipt['availableBefore']==branch_before and branch_receipt['availableAfter']==branch_before+1 and
     branch_balance()==branch_before+1 and central_balance()==central_before_delivery)
   check('branch delivery replays exact receipt',receive(branch_delivery)==(st,branch_receipt))
   check('branch delivery rejects conflicting scope and duplicate references',
     receive({**branch_delivery,'branchId':str(uuid.uuid4())})[0] in (404,409) and
     receive({**branch_delivery,'requestId':str(uuid.uuid4())})[0]==409 and receive(branch_delivery,b)[0]==404)
   check('branch delivery retry and rejection preserve both balances',
     branch_balance()==branch_before+1 and central_balance()==central_before_delivery)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/branch-receiving-browser.cjs'],
      input=json.dumps([url,d[2],d[3],pub_req['name'],pub_id,item1['id'],branch_name,branch]),text=True,timeout=90,check=True)
    check('Merchant restores an uncertain branch delivery',sql('SELECT count(*) FROM inventory.stock_receipts')=='4')
   tracked=int(sql(f"SELECT catalog.create_item('{d[0]}',{pub_id},gen_random_uuid(),'صنف جرد','قطعة',100,'YER',0,true)"))
   root=sql(f'SELECT stock_id FROM catalog.store_items WHERE id={tracked}')
   po=sql(f"SELECT inventory.create_purchase_order('{d[0]}',{pub_id},{tracked},gen_random_uuid(),'مورد',5)->>'id'")
   for code,quantity,days in [('A',2,10),('B',3,20)]:
    sql(f"SELECT inventory.receive_purchase_lot('{d[0]}',{pub_id},{tracked},'{po}',gen_random_uuid(),'{root}',NULL,{quantity},'count-{code}','{code}',current_date+{days})")
   sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
    SELECT 1987409,gen_random_uuid(),person_id,{pub_id},'pending','YER',0 FROM identity.identity_links WHERE provider_subject='{b[0]}';
    SELECT inventory.reserve(1987409,'{root}','قطعة',2);""")
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/lot-count-browser.cjs'],
     input=json.dumps([url,d[2],d[3],pub_req['name'],tracked]),text=True,timeout=100,check=True)
    check('Merchant restores a reasoned lot count',sql(f"SELECT count(*) FROM inventory.count_approvals WHERE command->>'stock'='{root}'")=='1')
    if os.environ.get('BTHWANI_POSTMAN'):
     receipt=json.loads(sql(f"SELECT receipt FROM inventory.count_approvals WHERE command->>'stock'='{root}'"))
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/count-approval-history',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':d[1],'tokenCustomer':b[1],
       'storeId':pub_id,'itemId':tracked,'stockId':root},check)
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/lot-stock-counts',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':d[1],'tokenCustomer':b[1],
       'storeId':pub_id,'itemId':tracked,'stockId':root,'requestId':receipt['requestId'],
       'movement':receipt['expectedMovement'],'lotId':receipt['lotId']},check)
  def qualify_purchase_receipt_history(d,b,op,pub_req,pub_id,item1):
   global stage
   stage='focused purchase receipt history'
   item=item1['id']
   item_path=f'/stores/{pub_id}/items/{item}'
   st,city=call(url,'/operator/cities','POST',{'name':'مدينة سجل الشراء','countryCode':'YE'},token(op[1]))
   assert st==200
   st,zone=call(url,f"/operator/cities/{city['id']}/service-areas",'POST',{'name':'منطقة سجل الشراء'},token(op[1]))
   assert st==200
   branch='a0710000-0000-4000-8000-000000000021'
   branch_name='فرع الاستلام'
   st,_=call(url,f'/stores/{pub_id}/branches/{branch}','PUT',
    {'name':branch_name,'address':'شارع الاستلام','serviceAreaId':zone['id'],'enabled':True,'revision':'0'},token(d[1]))
   assert st==200
   stock=get(item_path+'/stock',d[1])[1]['stockId']
   orders=item_path+'/purchase-orders'
   st,order=call(url,orders,'POST',{'requestId':str(uuid.uuid4()),'supplier':'مورد سجل الاستلام','quantity':4},token(d[1]))
   assert st==200
   base=orders+'/'+order['id']
   def body(reference):return {'requestId':str(uuid.uuid4()),'stockId':stock,'quantity':1,'reference':reference}
   central=body('central-history');located={**body('branch-history'),'branchId':branch}
   lot={**body('lot-history'),'lotCode':'LOT-HISTORY','expiresOn':'2090-12-31'}
   for path,payload in [(base+'/receipts',central),(base+'/receipts',located),(base+'/lot-receipts',lot)]:
    st,_=call(url,path,'POST',payload,token(d[1]))
    assert st==200
   path=base+'/received-deliveries'
   st,rows=get(path,d[1])
   check('purchase history returns all three durable receipts',st==200 and len(rows)==3 and
    {r['requestId'] for r in rows}=={central['requestId'],located['requestId'],lot['requestId']})
   check('purchase history preserves location and lot evidence',
    any(r['branchId']==branch and r['branchName']==branch_name for r in rows) and
    any(r['lotCode']=='LOT-HISTORY' and r['expiresOn']=='2090-12-31' for r in rows))
   check('purchase history denies foreign access and invalid boundaries',
    get(path,b[1])[0]==404 and call(url,path)[0]==401 and get(path+'?before='+str(uuid.uuid4()),d[1])[0]==404)
   check('purchase history cursor excludes its boundary',
    len(get(path+'?before='+rows[0]['requestId'],d[1])[1])==2)
   expected_count=3
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/purchase-receipt-history-browser.cjs'],
     input=json.dumps([url,d[2],d[3],pub_req['name'],item,order['id'],branch_name]),text=True,timeout=90,check=True)
    expected_count=4
    check('Merchant history refreshes after a new receipt',
     sql(f"SELECT count(*) FROM inventory.purchase_order_receipts WHERE order_id='{order['id']}'")=='4')
   if os.environ.get('BTHWANI_POSTMAN'):
    run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/purchase-receipt-history',
     P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':d[1],'tokenCustomer':b[1],
      'storeId':pub_id,'itemId':item,'orderId':order['id'],'expectedCount':expected_count},check)
  def qualify_catalogue_pages(d,b,pub_id,item1,op):
   global stage
   stage='focused public catalogue pages'
   run('docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores',
       input=(P/'database/tests/public_product_options.sql').read_text(),timeout=90)
   check('Public product options SQL identity, publication, stock and pagination',True)
   subject=d[0]
   sql(f"""DO $$ DECLARE i integer; BEGIN
    FOR i IN 1..49 LOOP
     PERFORM catalog.create_item('{subject}'::uuid,{pub_id},md5('page-browser-'||i)::uuid,
       'صنف الصفحة '||lpad(i::text,2,'0'),'قطعة',500-i,'YER',10,true);
    END LOOP;
   END $$;""")
   last_id=int(sql(f"SELECT max(id) FROM catalog.store_items WHERE store_id={pub_id}"))
   # Preserve historical Store images in the public catalogue read fixture.
   jpeg='/9j/2wCEAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDIBCQkJDAsMGA0NGDIhHCEyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMv/AABEIAAIAAgMBIgACEQEDEQH/xAGiAAABBQEBAQEBAQAAAAAAAAAAAQIDBAUGBwgJCgsQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEVUtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX29/j5+gEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoLEQACAQIEBAMEBwUEBAABAncAAQIDEQQFITEGEkFRB2FxEyIygQgUQpGhscEJIzNS8BVictEKFiQ04SXxFxgZGiYnKCkqNTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqCg4SFhoeIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2dri4+Tl5ufo6ery8/T19vf4+fr/2gAMAwEAAhEDEQA/APAGZnYszFmY5JJySaSiigG76s//2Q=='
   for image_item in (item1['id'],last_id):
    check('historical catalogue image attached',
     sql(f"SELECT catalog.set_owner_image('{d[0]}'::uuid,{pub_id},{image_item},'',decode('{jpeg}','base64'))")=='200')
   first=call(url,f'/public/stores/{pub_id}/items?includePickupStock=true&afterId=0')
   check('first public catalogue page is bounded',first[0]==200 and len(first[1])==24)
   after=first[1][-1]['id']
   second=call(url,f'/public/stores/{pub_id}/items?includePickupStock=true&afterId={after}')
   check('second public catalogue page advances',second[0]==200 and len(second[1])==24 and second[1][0]['id']>after)
   check('invalid page combinations rejected',call(url,f'/public/stores/{pub_id}/items?afterId=0')[0]==400 and
     call(url,f'/public/stores/{pub_id}/items?includePickupStock=true&afterId=0&q=rice')[0]==400)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/customer-pages-browser.cjs'],
      input=json.dumps([url,pub_id,last_id,b[2:],item1['id']]),text=True,timeout=90,check=True)
    check('Customer catalogue pages and search in browser',True)
   if os.environ.get('BTHWANI_BROWSER')=='1' or os.environ.get('BTHWANI_POSTMAN'):
    category=json.loads(sql(f"""SELECT catalog.manage_product_category('{op[0]}'::uuid,'create',0,gen_random_uuid(),NULL,
     '{{"nameAr":"حبوب التصفح","nameEn":"Browse grains","aliases":["حبوب خاصة"],"active":true,"parentId":null,"sortOrder":100,"icon":"layers"}}')"""))
    check('Public category fixture created',isinstance(category,dict) and category['active'])
    def categorized_product(title,unit):
     result=json.loads(sql(f"SELECT catalog.create_categorized_shared_product('{op[0]}'::uuid,gen_random_uuid(),{category['id']},'{title}','','{unit}','{{}}','')"))
     check('Public product fixture has its category',isinstance(result,dict) and result['revision']=='2' and
      sql(f"SELECT category_id FROM catalog.shared_products WHERE id={result['productId']}")==str(category['id']))
     return result
    product=categorized_product('منتج التصنيف','قطعة')
    offer=json.loads(sql(f"SELECT catalog.create_shared_catalogue_offer('{subject}'::uuid,{pub_id},{product['variantId']},gen_random_uuid(),'قطعة',100,'YER',5,true)"))
    check('Public category browser fixture assigned',offer['itemId']>0)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/public-category-browser.cjs'],
       input=json.dumps([url,pub_id,offer['itemId']]),text=True,timeout=90,check=True)
     check('Customer category filtering, search and retry in browser',True)
     measured_product=categorized_product('أرز المقارنة','قياس')
     measured=json.loads(sql(f"SELECT catalog.create_measured_shared_offer('{subject}'::uuid,{pub_id},{measured_product['variantId']},gen_random_uuid(),'عبوة 300 غ',300,'YER',10,true,'mass',300,3000,1000)"))
     larger_product=categorized_product('أرز المقارنة الكبير','قياس')
     larger=json.loads(sql(f"SELECT catalog.create_measured_shared_offer('{subject}'::uuid,{pub_id},{larger_product['variantId']},gen_random_uuid(),'عبوة 500 غ',400,'YER',10,true,'mass',500,5000,800)"))
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/comparable-pack-browser.cjs'],
       input=json.dumps([url,pub_id,measured['itemId'],larger['itemId']]),text=True,timeout=90,check=True)
     check('Customer fixed pack comparison is visible in card and details',True)

    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/public-product-categories',
      P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':pub_id,'itemId':offer['itemId'],
       'categoryId':category['id'],'uncategorizedId':item1['id']},check)
   category=json.loads(sql(f"""SELECT catalog.manage_product_category('{op[0]}'::uuid,'create',0,gen_random_uuid(),NULL,
    '{{"nameAr":"تصنيف خيارات التجربة","nameEn":"Option test","aliases":[],"active":true,"parentId":null,"sortOrder":100,"icon":"layers"}}')"""))
   product=json.loads(sql(f"SELECT catalog.create_categorized_shared_product('{op[0]}'::uuid,gen_random_uuid(),{category['id']},'حليب الخيارات التجريبي','','لتر','{{}}','')"))
   variant=json.loads(sql(f"SELECT catalog.add_shared_product_variant('{op[0]}'::uuid,{product['productId']},2,'حليب الخيارات التجريبي','','نصف لتر','{{}}','')"))
   def option(v,price):
    return json.loads(sql(f"SELECT catalog.create_shared_catalogue_offer('{subject}'::uuid,{pub_id},{v},gen_random_uuid(),'عبوة',{price},'YER',10,true)"))['itemId']
   anchor=option(product['variantId'],300)
   sibling=option(variant['variantId'],180)
   path=f'/public/stores/{pub_id}/items?includePickupStock=true&relatedTo={anchor}&afterId='
   status,options=call(url,path+'0')
   check('Public product options return only linked saleable offers',
    status==200 and [o['id'] for o in options]==[anchor,sibling] and
    [o['priceMinor'] for o in options]==[300,180])
   browse_status,browse=call(url,f'/public/stores/{pub_id}/items?includePickupStock=true&afterId={anchor-1}')
   check('Store browse advertises options for both linked offers',
    browse_status==200 and [o['id'] for o in browse[:2]]==[anchor,sibling] and
    all(o.get('hasOptions') is True for o in browse[:2]))
   search_path=f'/public/stores/{pub_id}/items?'+urllib.parse.urlencode({'includePickupStock':'true','q':'حليب الخيارات التجريبي'})
   search_status,search=call(url,search_path)
   check('Store search advertises options for linked offers',
    search_status==200 and len(search)==2 and all(o.get('hasOptions') is True for o in search))
   check('Public product options advance and reject invalid combinations',
    call(url,path+str(anchor))[1][0]['id']==sibling and
    call(url,path+'0&q=milk')[0]==400 and call(url,path+'0&relatedTo='+str(sibling))[0]==400 and
    call(url,f'/public/stores/{pub_id}/items?relatedTo={anchor}&afterId=0')[0]==400 and
    call(url,f'/public/stores/{pub_id}/items?includePickupStock=true&relatedTo=9007199254740991&afterId=0')[0]==404)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/customer-options-browser.cjs'],
     input=json.dumps([url,pub_id,anchor,sibling,b[2:]]),text=True,timeout=90,check=True)
    check('Customer option selection, recovery and cart in browser',True)
  def qualify_branch_bundle(owner,customer,operator,store,store_name):
   global stage
   stage='branch bundle assembly'
   city=sql(f"SELECT geography.create_city('{operator[0]}','YE','مدينة تجميع الفرع')")
   area=sql(f"SELECT geography.create_service_area('{operator[0]}',{city},'منطقة تجميع الفرع')")
   branch=str(uuidlib.uuid4())
   sql(f"SELECT merchants.save_store_branch('{owner[0]}',{store},'{branch}',0,'فرع التجميع','شارع',{area},true)")
   source=int(sql(f"SELECT catalog.create_item('{owner[0]}',{store},gen_random_uuid(),'مكوّن الفرع','قطعة',100,'YER',0,true)"))
   output=int(sql(f"SELECT catalog.create_item('{owner[0]}',{store},gen_random_uuid(),'ناتج الفرع','حزمة',500,'YER',0,true)"))
   root=sql(f'SELECT stock_id FROM catalog.store_items WHERE id={source}')
   purchase=sql(f"SELECT inventory.create_purchase_order('{owner[0]}',{store},{source},gen_random_uuid(),'مورد',6)->>'id'")
   for code,days in [('A',10),('B',20)]:
    sql(f"SELECT inventory.receive_purchase_lot('{owner[0]}',{store},{source},'{purchase}',gen_random_uuid(),'{root}',NULL,3,'branch-{code}','{code}',current_date+{days})")
   revision=sql(f'SELECT revision FROM catalog.store_items WHERE id={source}')
   sql(f"SELECT inventory.transfer_branch_stock('{owner[0]}',{store},{source},gen_random_uuid(),'{branch}','to_branch',4,{revision})")
   recipe=sql(f"SELECT catalog.save_bundle_recipe('{owner[0]}',{store},gen_random_uuid(),'حزمة الفرع',ARRAY[{source}]::bigint[],ARRAY[2])->>'id'")
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/branch-bundle-browser.cjs'],
     input=json.dumps([url,owner[2],owner[3],store_name,store,output,branch]),text=True,timeout=110,check=True)
   else:
    status,_=call(url,f'/stores/{store}/bundle-assemblies','POST',
     {'requestId':str(uuidlib.uuid4()),'recipeId':recipe,'outputItemId':output,'bundles':2,'outputLotCode':'OUT','branchId':branch},token(owner[1]))
    check('Branch assembly HTTP succeeds',status==200)
   request=sql(f"SELECT request_id FROM inventory.bundle_assemblies WHERE output_item_id={output}")
   status,receipt=call(url,f'/stores/{store}/bundle-assemblies/{request}','GET',None,token(owner[1]))
   check('Branch assembly durable receipt identifies location and source lots',status==200 and receipt['branchId']==branch and
    sum(x['quantity'] for x in receipt['lotTrace']['inputs'])==4)
   check('Customer cannot read branch assembly',call(url,f'/stores/{store}/bundle-assemblies/{request}','GET',None,token(customer[1]))[0]==404)
   check('Branch assembly preserves central stock',sql(f"SELECT available_qty FROM inventory.stock WHERE id='{root}'")=='2')
   check('Branch assembly creates only one receipt',sql(f"SELECT count(*) FROM inventory.bundle_assemblies WHERE output_item_id={output}")=='1')
   if os.environ.get('BTHWANI_POSTMAN'):
    run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/branch-bundle-assembly',
     P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':owner[1],'tokenCustomer':customer[1],
      'storeId':store,'requestId':request,'recipeId':recipe,'outputItemId':output,'branchId':branch,'sourceItemId':source},check)
   revision=sql(f'SELECT revision FROM catalog.store_items WHERE id={source}')
   sql(f"SELECT inventory.transfer_branch_stock('{owner[0]}',{store},{source},gen_random_uuid(),'{branch}','to_branch',2,{revision})")
   endpoint=f'/stores/{store}/bundle-assemblies'
   commands=[{'requestId':str(uuidlib.uuid4()),'recipeId':recipe,'outputItemId':output,
              'bundles':1,'outputLotCode':'RACE-'+str(i),'branchId':branch} for i in range(2)]
   with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
    results=list(pool.map(lambda body:call(url,endpoint,'POST',body,token(owner[1])),commands))
   check('Concurrent branch assemblies cannot consume the same lots',sorted(r[0] for r in results)==[200,409])
   winner=next(i for i,r in enumerate(results) if r[0]==200)
   check('Concurrent winner replays its original receipt',call(url,endpoint,'POST',commands[winner],token(owner[1]))==results[winner])
   changed={k:v for k,v in commands[winner].items() if k!='branchId'}
   check('A retry cannot change the assembly location',call(url,endpoint,'POST',changed,token(owner[1]))[0]==409)
   check('Concurrent assemblies preserve one additional durable receipt',
    sql(f"SELECT count(*) FROM inventory.bundle_assemblies WHERE output_item_id={output}")=='2')
  def qualify_shipment_unit(owner,other,store,store_name,operator):
   global stage
   stage='shipment unit conflict'
   city=sql(f"SELECT geography.create_city('{operator[0]}','YE','مدينة وحدة الشحنة')")
   area=sql(f"SELECT geography.create_service_area('{operator[0]}',{city},'منطقة وحدة الشحنة')")
   branch=str(uuidlib.uuid4())
   sql(f"SELECT merchants.save_store_branch('{owner[0]}',{store},'{branch}',0,'فرع الوحدة','شارع',{area},true)")
   item=int(sql(f"SELECT catalog.create_item('{owner[0]}',{store},gen_random_uuid(),'صنف وحدة الشحنة','قطعة',100,'YER',10,true)"))
   stock=sql(f"SELECT stock_id FROM catalog.store_items WHERE id={item}")
   status,shipment=call(url,f'/stores/{store}/items/{item}/stock/shipments','POST',
    {'requestId':str(uuidlib.uuid4()),'action':'dispatch','stockId':stock,'branchId':branch,
     'quantity':4,'reference':'شحنة الوحدة'},token(owner[1]))
   check('Shipment dispatch succeeds for unit fixture',status==200)
   path=f'/stores/{store}/items/{item}'
   revision=sql(f"SELECT revision FROM catalog.store_items WHERE id={item}")
   body={'title':'صنف وحدة الشحنة','unit':'كيس','priceMinor':100,'currency':'YER',
         'stockQty':6,'available':True,'revision':revision}
   check('Outstanding shipment returns catalogue conflict',call(url,path,'PUT',body,token(owner[1]))[0]==409)
   check('Customer cannot edit shipment stock',call(url,path,'PUT',body,token(other[1]))[0]==404)
   check('Rejected unit change preserves stock and revision',sql(f"SELECT unit||','||available_qty FROM inventory.stock WHERE id='{stock}'")=='قطعة,6' and
    sql(f"SELECT revision FROM catalog.store_items WHERE id={item}")==revision)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/shipment-unit-browser.cjs'],
     input=json.dumps([url,owner[2],owner[3],store_name,store,item,shipment['id']]),text=True,timeout=110,check=True)
   else:
    status,_=call(url,f'/stores/{store}/items/{item}/stock/shipments','POST',
     {'requestId':str(uuidlib.uuid4()),'action':'loss','shipmentId':shipment['id'],
      'quantity':4,'reference':'فقد موثق'},token(owner[1]))
    check('Shipment resolves before unit edit',status==200)
    status,_=call(url,path,'PUT',body,token(owner[1]))
    check('Unit edit succeeds after resolution',status==200)
   check('Merchant recovers unit edit after shipment resolution',sql(f"SELECT unit FROM inventory.stock WHERE id='{stock}'")=='كيس')
  def qualify_replenishment(owner,other,customer_account,store,store_name,item):
   global stage
   stage='replenishment advice'
   stock=sql(f"SELECT stock_id FROM catalog.store_items WHERE id={item}")
   sql(f"UPDATE inventory.movements SET recorded_at=statement_timestamp()-interval '30 days' WHERE stock_id='{stock}' AND kind='opening'")
   customer=sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{customer_account[0]}'")
   order=int(sql('SELECT coalesce(max(id),0)+1 FROM commerce.orders'))
   sql(f"INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) VALUES({order},gen_random_uuid(),{customer},{store},'pending','YER',0); SELECT inventory.reserve({order},'{stock}','رغيف',4); SELECT inventory.finish_reservation({order},'{stock}','consumed');")
   sql(f"SELECT inventory.create_supplier('{owner[0]}',{store},gen_random_uuid(),'مورد التقدير'); SELECT inventory.create_purchase_order('{owner[0]}',{store},{item},gen_random_uuid(),'مورد سابق',2)")
   path=f'/stores/{store}/items/{item}/replenishment-evidence'
   st,e=get(path,owner[1])
   check('replenishment reads authorized stock and purchase progress',st==200 and e['stockId']==stock and
    e['historyDays']==28 and e['available']=='6' and e['consumed']=='4' and e['incoming']=='2')
   check('replenishment rejects unrelated and unauthenticated actors',get(path,other[1])[0]==404 and get(path)[0]==401)
   if os.environ.get('BTHWANI_POSTMAN'):
    run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/replenishment-evidence',
     P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':store,'itemId':item,'tokenMerchant':owner[1],'tokenOther':other[1]},check)
   if os.environ.get('BTHWANI_BROWSER')=='1':
    revision=sql(f"SELECT revision FROM catalog.store_items WHERE id={item}")
    alias=int(sql(f"SELECT catalog.create_shared_offer('{owner[0]}',{store},{item},gen_random_uuid(),{revision},200,'YER',true)"))
    independent=int(sql(f"SELECT catalog.create_item('{owner[0]}',{store},gen_random_uuid(),'صنف مراجعة الوحدة','قطعة',100,'YER',2,true)"))
    check('Replenishment shared offer uses the same stock',alias>0 and sql(f"SELECT stock_id FROM catalog.store_items WHERE id={alias}")==stock)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/replenishment-browser.cjs'],
     input=json.dumps([url,owner[2],owner[3],store_name,store,item,alias,independent]),text=True,timeout=120,check=True)
    check('Merchant reviews replenishment before one purchase',sql(f"SELECT count(*) FROM inventory.purchase_orders WHERE stock_id='{stock}' AND quantity=1")=='1')
  def run_focused_journey(mode):
   global active_mode,stage,proc
   active_mode=mode
   stage='focused delivery/address setup'
   if mode in ('inspected-refund','partial-inspected-refund','multiline-inspected-refund','coupon-inspected-refund') and os.environ.get('BTHWANI_BROWSER')!='1':
    raise RuntimeError('inspected-refund requires BTHWANI_BROWSER=1')
   sql(f"INSERT INTO identity.people VALUES (3); INSERT INTO identity.identity_links VALUES ('{c[0]}',3); INSERT INTO operators.operators(id,person_id,state) VALUES (3,3,'active');")
   if mode=='platform-categories':
    if os.environ.get('BTHWANI_BROWSER')!='1':raise RuntimeError('platform-categories requires BTHWANI_BROWSER=1')
    stage='platform categories fixture'
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/category-icons',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenOperator':c[1],'tokenMerchant':a[1],
       'iconRequest':str(uuidlib.uuid4())},check)
    name='متجر فئات الاختبار'
    st,store=call(url,'/stores','POST',{'requestId':str(uuidlib.uuid4()),'name':name},token(a[1]))
    check('category fixture Store created',st==200)
    sid=store['id']
    st,_=call(url,f'/stores/{sid}/draft','PUT',{'name':name,'city':'عدن','address':'شارع الاختبار',
     'categoryId':store_category_id('المطاعم'),'revision':'1','stage':'submitted'},token(a[1]))
    check('category fixture Store submitted',st==200)
    check('category fixture Store published',call(url,f'/operator/store-submissions/{sid}/decision','POST',
     {'decision':'publish','revision':'2','note':''},token(c[1]))[0]==200)
    check('category fixture Store joins marketplace',call(url,f'/stores/{sid}/marketplace-consent','PUT',
     {'allowed':True,'revision':'1'},token(a[1]))[0]==200)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'platform-categories/browser.cjs'],
     input=json.dumps([role_origins,a[2:],c[2:],name]),text=True,timeout=180,check=True)
    categories=get('/discovery-categories')[1]
    category=next(x for x in categories if x['nameAr']=='مطاعم مخصصة للمنصة')
    check('Store category assignment persists',get(f'/public/stores/{sid}')[1]['categoryId']==category['id'])
    requests=get(f'/stores/{sid}/product-category-requests',a[1])[1]
    check('Merchant category request approved into platform taxonomy',
     any(x['nameAr']=='تصنيف اختبار مقترح' and x['state']=='approved' for x in requests))
    return
   if mode in ('measured-quantity','measured-procurement'):
    from types import SimpleNamespace
    from harness import SyntheticIdentity
    actors=[SyntheticIdentity(*register(i)) for i in range(101,105)]
    fixture=SimpleNamespace(url=url,stage=stage,sql=sql,check=check,checks=0,
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/mode/'verify.py'))['verify'](fixture,*actors)
    return
   if mode=='commission-policy':
    stage='commission policy contract and browser'
    if os.environ.get('BTHWANI_BROWSER')!='1' and not os.environ.get('BTHWANI_POSTMAN'):
     raise RuntimeError('commission-policy requires browser or Postman qualification')
    from types import SimpleNamespace
    from harness import SyntheticIdentity
    actors=[SyntheticIdentity(*register(i)) for i in (101,102,103)]
    fixture=SimpleNamespace(url=url,stage=stage,sql=sql,check=check,
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/'operator/policy_readback_verify.py'))['verify'](
     fixture,*actors,people=(1001,1002,1003),browser=os.environ.get('BTHWANI_BROWSER')=='1',
     postman=os.environ.get('BTHWANI_POSTMAN'))
    return
   if mode=='vehicle-registry':
    stage='vehicle registry authorization and browser journey'
    from types import SimpleNamespace
    sys.path.insert(0,str(JOURNEYS/'_shared'))
    from harness import SyntheticIdentity
    actors=[SyntheticIdentity(*register(i)) for i in range(101,106)]
    op,ungranted,cap_a,cap_b,customer=actors
    sql("INSERT INTO identity.people(id) VALUES (101),(102),(103),(104),(105);"
        f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
        f"('{op.subject}',101),('{ungranted.subject}',102),('{cap_a.subject}',103),('{cap_b.subject}',104),('{customer.subject}',105);"
        "INSERT INTO operators.operators(id,person_id,state) VALUES (101,101,'active'),(102,102,'active');"
        "INSERT INTO fulfillment.captains(person_id,active) VALUES (103,true),(104,true);"
        "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (101);"
        "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('synthetic_registry','Synthetic registry');")
    fixture=SimpleNamespace(url=url,stage=stage,sql=sql,check=check,
     register_identity=lambda i:SyntheticIdentity(*register(i)),
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/'vehicle-registry/verify.py'))['verify'](fixture,*actors)
    return
   if mode=='vehicle-assignment':
    stage='vehicle assignment authorization and browser journey'
    from types import SimpleNamespace
    from harness import SyntheticIdentity
    actors=[SyntheticIdentity(*register(i)) for i in range(201,210)]
    op_admin,op_safety,op_policy,op_assign,op_doc,ungranted,cap_a,cap_b,customer=actors
    people=tuple(range(201,210))
    sql("INSERT INTO identity.people(id) VALUES "+",".join(f"({p})" for p in people)+";"
        "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "+
        ",".join(f"('{actor.subject}',{person})" for actor,person in zip(actors,people))+";"
        "INSERT INTO operators.operators(id,person_id,state) VALUES "+
        ",".join(f"({p},{p},'active')" for p in people[:6])+";"
        "INSERT INTO fulfillment.captains(person_id,active) VALUES (207,true),(208,true);"
        "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('synthetic_registry','Synthetic registry');"
        "INSERT INTO fulfillment.vehicle_safety_officers(person_id) VALUES (201),(202);"
        "INSERT INTO fulfillment.vehicle_policy_publishers(person_id) VALUES (201),(203);"
        "INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES (201),(204);"
        "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (201),(205);"
        "INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id) VALUES (201),(205);")
    def assignment_sql(query):
     # The standalone fixture uses person 7 for the legacy Captain and 2
     # for the safety officer. Bind those fixture rows to this runner's identities.
     if "INSERT INTO fulfillment.captain_vehicles(" in query:
      old="VALUES (7, "
      if query.count(old)!=1: raise ValueError('Unexpected legacy Captain fixture')
      query=query.replace(old,"VALUES (207, ")
     elif "INSERT INTO fulfillment.vehicle_safety_holds(" in query:
      old=") VALUES (7, '10000000-0000-4000-8000-000000099901', 2, 1,"
      if query.count(old)!=1: raise ValueError('Unexpected legacy safety hold fixture')
      query=query.replace(old,") VALUES (207, '10000000-0000-4000-8000-000000099901', 202, 1,")
     return sql(query)
    fixture=SimpleNamespace(url=url,stage=stage,sql=assignment_sql,check=check,
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/'vehicle-assignment/verify.py'))['verify'](fixture,*actors)
    return
   if mode=='parcel-policy':
    stage='parcel policy authorization and browser journey'
    st,city=call(url,'/operator/cities','POST',{'countryCode':'YE','name':'عدن'},token(c[1]))
    check('Parcel policy city created',st==200)
    st,area=call(url,f"/operator/cities/{city['id']}/service-areas",'POST',{'name':'خورمكسر'},token(c[1]))
    check('Parcel policy area created',st==200)
    check('Parcel policy Captain admitted',call(url,'/operator/captains/3','PUT',{'active':True},token(c[1]))[0]==200)
    check('Parcel policy Captain available',call(url,'/captain/availability','PUT',{'revision':'1','minutes':60},token(c[1]))[0]==200)
    runpy.run_path(str(JOURNEYS/'parcel-policy/contract.py'))['verify_parcel_policy'](
     url,b[1],a[1],c[1],area['id'],call,token,check)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'mobility/parcel-policy-browser.cjs'],
     input=json.dumps([url,b[2:],c[2:],f"{city['name']} — {area['name']}"]),text=True,timeout=180,check=True)
    check('Parcel policy committed and original policy retained through return',sql(
     "SELECT count(*) FROM logistics.parcel_requests WHERE status='returned' AND parcel_policy_version IS NOT NULL")== '1')
    return
   if mode=='store-staff-scope':
    stage='Merchant Store staff scope'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('store-staff-scope requires BTHWANI_BROWSER=1')
    stores=[]
    for index,name in enumerate(('متجر أول','متجر ثان'),1):
     st,draft=call(url,'/stores','POST',{'requestId':f'b0000000-0000-4000-8000-00000000000{index}','name':name},token(a[1]))
     assert st==200
     sid=draft['id'];stores.append(sid)
     assert call(url,f'/stores/{sid}/draft','PUT',{'name':name,'city':'عدن','address':'شارع 1','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(a[1]))[0]==200
     assert call(url,f'/operator/store-submissions/{sid}/decision','POST',{'decision':'publish','note':'','revision':'2'},token(c[1]))[0]==200
     assert call(url,f'/stores/{sid}/staff','POST',{'personId':index+1,'role':'orders'},token(a[1]))[0] in (200,201)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'merchant-store-access/staff-scope-browser.cjs'],
     input=json.dumps([url,a[2:],stores]),text=True,timeout=100,check=True)
    check('delayed Store staff responses and denied refresh are isolated in Merchant Web',True)
    sql(f'UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={stores[1]}')
    check('revoked owner cannot read or change Store staff',
     get(f'/stores/{stores[1]}/staff',a[1])[0]==404 and
     call(url,f'/stores/{stores[1]}/staff','POST',{'personId':2,'role':'orders'},token(a[1]))[0]==404 and
     get(f'/stores/{stores[0]}/staff',a[1])[0]==200)
    return
   if mode=='account-recovery':
    stage='account recovery browser'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('account-recovery requires BTHWANI_BROWSER=1')
    accounts=[register(i) for i in range(11,15)]
    passwords=[secrets.token_urlsafe(30) for _ in accounts]
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/recovery-browser.cjs'],
     input=json.dumps([role_origins,sink_url,sink_token,[[x[2],pw] for x,pw in zip(accounts,passwords)]]),
     text=True,timeout=180,check=True)
    for account,password in zip(accounts,passwords):
     prior_status,_=call(kurl,'/sessions/whoami',headers=token(account[1]))
     check('recovery revokes previous account session',prior_status==401)
     st,flow=call(kurl,'/self-service/login/api');assert st==200
     st,result=call(kurl,'/self-service/login?flow='+flow['id'],'POST',
      {'method':'password','identifier':account[2],'password':password})
     check('recovered password preserves provider identity',st==200 and result['session']['identity']['id']==account[0])
     st,flow=call(kurl,'/self-service/login/api');assert st==200
     st,_=call(kurl,'/self-service/login?flow='+flow['id'],'POST',
      {'method':'password','identifier':account[2],'password':account[3]})
     check('previous password rejected',st in (400,401))
    check('other identity session remains valid',call(kurl,'/sessions/whoami',headers=token(a[1]))[0]==200)
    sys.path.insert(0,str(JOURNEYS/'support'))
    from recovery_contract import verify_recovery_contract
    verify_recovery_contract(url,kurl,sink_url,sink_token,[register(15),register(16)],check,call,sql)
    return
   if mode=='dispatch-safety':
    stage='dispatch safety browser and contract'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('dispatch-safety requires BTHWANI_BROWSER=1')
    sp.run([sys.executable,'-B',JOURNEYS/'contract/run_dispatch_safety_contract.py'],check=True,timeout=540)
    check('dispatch safety browser and contract',True)
    return
   if mode=='embedded-preview':
    stage='actual embedded preview isolation'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('embedded-preview requires BTHWANI_BROWSER=1')
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'application-appearance/embedded-browser.cjs'],
           input=json.dumps([url]),text=True,timeout=100,check=True)
    check('all four actual embedded preview components preserve synthetic isolation',True)
    return
   if mode=='vehicle-fuel':
    stage='vehicle fuel reports'
    sql('INSERT INTO fulfillment.captains(person_id,active) VALUES (2,true)')
    st,vehicle=call(url,'/captain/vehicle','PUT',{'vehicleType':'car','plateNumber':'FUEL-1','makeModel':'Toyota','color':'Red','revision':0},token(b[1]))
    check('fuel vehicle registered',st==200)
    import datetime
    day=datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=3))).date().isoformat()
    body={'requestId':'96804000-0000-4000-8000-000000000004','captainPersonId':2,'vehicleRevision':vehicle['revision'],'fuelType':'petrol','volumeMl':12550,'odometerKm':0,'fueledOn':day,'reference':'Receipt 1'}
    endpoint='/operator/fleet/vehicle-fuel-reports'
    check('fuel denies non-operators',call(url,endpoint,'POST',body,token(b[1]))[0]==403 and get(endpoint,b[1])[0]==403)
    check('fuel rejects missing odometer',call(url,endpoint,'POST',{k:v for k,v in body.items() if k!='odometerKm'},token(c[1]))[0]==400)
    st,report=call(url,endpoint,'POST',body,token(c[1]))
    check('fuel reports exact quantities and replays',st==200 and report['volumeMl']==12550 and report['odometerKm']==0 and call(url,endpoint,'POST',body,token(c[1]))==(200,report) and get(endpoint,c[1])==(200,[report]))
    check('fuel rejects changed intent',call(url,endpoint,'POST',{**body,'volumeMl':12551},token(c[1]))[0]==409)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/vehicle-fuel-browser.cjs'],input=json.dumps([url,c[2:],day]),text=True,timeout=90,check=True)
     check('Operator fuel browser recovery',True)
    return
   if mode=='captain-maintenance':
    stage='Captain maintenance reminder'
    sql('INSERT INTO fulfillment.captains(person_id,active) VALUES (2,true)')
    endpoint='/captain/maintenance-reminder'
    check('reminder requires an owned vehicle',get(endpoint,b[1])[0]==404)
    st,vehicle=call(url,'/captain/vehicle','PUT',{'vehicleType':'car','plateNumber':'CAP-1','makeModel':'Toyota','color':'Red','revision':0},token(b[1]))
    check('Captain vehicle registered',st==200)
    check('reminder is private to the Captain',get(endpoint,c[1])[0]==404 and get(endpoint,a[1])[0]==404 and
     call(url,endpoint,'PUT',{'revision':0,'nextDue':'2027-01-15'},token(c[1]))[0]==404)
    initial=get(endpoint,b[1])
    check('reminder starts optional',initial[0]==200 and initial[1]['revision']==0 and initial[1]['nextDue'] is None)
    def reminder(body):return call(url,endpoint,'PUT',body,token(b[1]))
    choices=[{'revision':0,'nextDue':'2027-01-15'},{'revision':0,'nextDue':'2027-01-16'}]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool: results=list(pool.map(reminder,choices))
    check('concurrent reminder edits cannot overwrite each other',sorted(r[0] for r in results)==[200,409])
    winner=next(i for i,r in enumerate(results) if r[0]==200)
    check('reminder retries are safe',reminder(choices[winner])==results[winner])
    current=results[winner][1]
    cleared=reminder({'revision':current['revision'],'nextDue':None})
    check('Captain can clear the reminder',cleared[0]==200 and cleared[1]['nextDue'] is None)
    check('invalid dates are rejected',reminder({'revision':cleared[1]['revision'],'nextDue':'2027-02-30'})[0]==400)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'captain/maintenance-reminder-browser.cjs'],input=json.dumps([url,b[2:]]),text=True,timeout=110,check=True)
     check('Captain reminder browser recovery',True)
    return
   if mode=='operator-store-navigation':
    stage='operator exact Store navigation'
    name='متجران باسم واحد'; ids=[]
    for suffix in (1,2):
     st,draft=call(url,'/stores','POST',{'requestId':f'a0000000-0000-4000-8000-0000000000{suffix:02}','name':name},token(a[1]))
     check('Store with duplicate display name created',st==200)
     store_id=draft['id']
     check('Store with duplicate display name submitted',call(url,f'/stores/{store_id}/draft','PUT',
      {'name':name,'city':'عدن','address':'شارع الاختبار','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(a[1]))[0]==200)
     ids.append(store_id)
    assert ids[0]!=ids[1]
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--store-shortcut'],
      input=json.dumps([url,c[2:],{'storeIds':ids,'name':name,'city':'عدن'}]),text=True,timeout=75,check=True)
     check('Operator Store shortcut isolates the exact selected identity',True)
     check('publish synthetic commission Store',call(url,f'/operator/store-submissions/{ids[0]}/decision','POST',
      {'decision':'publish','note':'','revision':'2'},token(c[1]))[0]==200)
     check('configure synthetic commission for policy readback',configure_synthetic_commission(call,url,sql,ids[0],c[0],token(c[1]),1250)[0]==200)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--analytics-refresh'],
      input=json.dumps([url,c[2:],None]),text=True,timeout=75,check=True)
     check('Operator analytics failed refresh discards stale data and recovers',True)
    stage='Merchant personalization policy enforcement'
    policy_path='/operator/appearance/apps/merchant'; personal_path='/merchant/appearance'
    status,policy=get(policy_path,c[1])
    check('published Merchant personalization starts enabled',status==200 and policy['published']['personalAllowed'])
    status,personal=get(personal_path,a[1])
    check('Merchant reads own personalization',status==200 and personal['allowed'])
    status,personal=call(url,personal_path,'POST',{'revision':personal['revision'],'accent':'#176344'},token(a[1]))
    check('Merchant saves personal color',status==200 and personal['effectiveAccent']=='#176344')
    status,draft=call(url,policy_path,'POST',{'revision':policy['revision'],'command':'save',
     'value':{**policy['draft'],'accent':'#2455E6','personalAllowed':False}},token(c[1]))
    check('disabled draft does not change Merchant preference',status==200 and get(personal_path,a[1])[1]['effectiveAccent']=='#176344')
    status,published=call(url,policy_path,'POST',{'revision':draft['revision'],'command':'publish'},token(c[1]))
    status_read,blocked=get(personal_path,a[1])
    check('published policy preserves preference and applies platform color',status==200 and status_read==200 and
     not blocked['allowed'] and blocked['accent']=='#176344' and blocked['effectiveAccent']=='#2455E6')
    check('disabled personalization and unauthorized policy writes are denied',
     call(url,personal_path,'POST',{'revision':blocked['revision'],'accent':None},token(a[1]))[0]==403 and
     call(url,policy_path,'POST',{'revision':published['revision'],'command':'publish'},token(a[1]))[0]==403)
    check('stale policy revision conflicts',call(url,policy_path,'POST',
     {'revision':draft['revision'],'command':'publish'},token(c[1]))[0]==409)
    status,restored=call(url,policy_path,'POST',{'revision':published['revision'],'command':'restore',
     'restoreRevision':policy['publishedRevision'] or '0'},token(c[1])) if policy['publishedRevision'] else (None,None)
    if status is None:
     status,restored=call(url,policy_path,'POST',{'revision':published['revision'],'command':'save',
      'value':policy['published']},token(c[1]))
     assert status==200
     status,restored=call(url,policy_path,'POST',{'revision':restored['revision'],'command':'publish'},token(c[1]))
    check('restoring policy restores the saved personal color',status==200 and get(personal_path,a[1])[1]['effectiveAccent']=='#176344')
    return
   historical_refund=primary_mode is None and focused_journeys==[mode] and mode in (
    'inspected-refund','partial-inspected-refund','multiline-inspected-refund')
   historical_order=None
   historical_extra=None
   if historical_refund:
    # The current HTTP API requires post-240 marketplace consent. Create the
    # settled order with the domain functions available at the pinned version,
    # then upgrade it before using the current API and obtaining consent.
    stage='historical inspected refund fixture'
    f_store_id=int(sql(f"SELECT merchants.create_draft('{a[0]}'::uuid,gen_random_uuid(),'متجر سريع')"))
    check('historical Store draft created',f_store_id>0)
    check('historical Store submitted',sql(f"SELECT merchants.save_categorized_draft('{a[0]}'::uuid,{f_store_id},1,'متجر سريع','عدن','شارع 1',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted')")=='2')
    check('historical Store published',sql(f"SELECT merchants.review_submission('{c[0]}'::uuid,{f_store_id},2,'publish','')")=='3')
    item=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'خبز بر','رغيف',250,'YER',10,true)"))
    check('historical item created',item>0)
    f_item={'id':item}
    multi=mode=='multiline-inspected-refund'
    if multi:
     historical_extra=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'صنف إضافي','قطعة',125,'YER',10,true)"))
     check('historical second item created',historical_extra>0)
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a2400000-0000-4000-8000-000000000001',{f_store_id},'YER',400,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
      SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='a2400000-0000-4000-8000-000000000001';""")
    check('historical Customer wallet funded',int(sql(f"SELECT finance.credit_customer_wallet('{c[0]}'::uuid,2,gen_random_uuid(),{1000 if multi else 500},'YER')"))>0)
    items=f'ARRAY[{item},{historical_extra}]::bigint[]' if multi else f'ARRAY[{item}]::bigint[]'
    quantities='ARRAY[2,1]' if multi else 'ARRAY[2]'
    historical_order=int(sql(f"""SELECT commerce.create_order_with_tender('{b[0]}'::uuid,{f_store_id},
      gen_random_uuid(),{items},{quantities},'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet')"""))
    check('historical order created',historical_order>0)
    check('historical order cannot be reviewed before completion',
     sql(f"SELECT commerce.request_after_delivery_review('{b[0]}'::uuid,{historical_order},'damaged_item')")=='409' and
     sql(f"SELECT commerce.ack_after_delivery_review('{a[0]}'::uuid,{f_store_id},{historical_order})")=='404')
    check('historical order payment held',int(sql(f"SELECT finance.hold_order_payment('{b[0]}'::uuid,{historical_order},gen_random_uuid())"))>0)
    for action in ('accept','mark_ready','complete'):
     revision=int(sql(f'SELECT revision FROM commerce.orders WHERE id={historical_order}'))
     check('historical order '+action,int(sql(f"SELECT commerce.transition_store_order('{a[0]}'::uuid,{f_store_id},{historical_order},{revision},'{action}')"))>0)
    check('historical Customer review recorded',sql(f"SELECT commerce.request_after_delivery_review('{b[0]}'::uuid,{historical_order},'damaged_item')->>'reason'")=='damaged_item')
    check('historical Merchant acknowledgement recorded',sql(f"SELECT (commerce.ack_after_delivery_review('{a[0]}'::uuid,{f_store_id},{historical_order})->>'acknowledgedAt') IS NOT NULL")=='t')
    units=1 if mode=='partial-inspected-refund' else 2
    check('historical return received',sql(f"SELECT commerce.record_return_inspection('{a[0]}'::uuid,{f_store_id},{historical_order},{item},'receive',{units},NULL)->>'quantity'")==str(units))
    check('historical return inspected',sql(f"SELECT commerce.record_return_inspection('{a[0]}'::uuid,{f_store_id},{historical_order},{item},'inspect',NULL,'apparently_intact')->>'condition'")=='apparently_intact')
    check('historical order settled',int(sql(f"SELECT finance.settle_order_by_policy('{c[0]}'::uuid,{historical_order})"))>0)
    def historical_evidence():
     return sql(f"""SELECT jsonb_build_object(
       'order',(SELECT jsonb_build_array(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision,handover_method) FROM commerce.orders WHERE id={historical_order}),
       'items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY item_id) FROM commerce.order_items i WHERE order_id={historical_order}),
       'terms',(SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id={historical_order}),
       'review',(SELECT to_jsonb(r) FROM commerce.after_delivery_reviews r WHERE order_id={historical_order}),
       'inspection',(SELECT to_jsonb(r) FROM commerce.return_inspections r WHERE order_id={historical_order}),
       'journal',(SELECT jsonb_agg(to_jsonb(j) ORDER BY id) FROM finance.journal_entries j WHERE reference_id={historical_order} AND reference_type IN ('order_hold','order_settle')),
       'postings',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM finance.postings p JOIN finance.journal_entries j ON j.id=p.entry_id WHERE j.reference_id={historical_order} AND j.reference_type IN ('order_hold','order_settle')))""")
    before=historical_evidence()
    stop_api(proc);proc=None
    upgrade=migrate()
    check('refund migration preserves historical settled order and ledger',
     upgrade.returncode==0 and version()==str(latest) and historical_evidence()==before)
    proc=start_api(api_binary)
   else:
    st,f_draft=call(url,'/stores','POST',{'requestId':'a0000000-0000-4000-8000-000000000001','name':'متجر سريع'},token(a[1]))
    check('focused store draft created',st==200)
    f_store_id=f_draft['id']
    check('focused store draft submitted',call(url,f'/stores/{f_store_id}/draft','PUT',{'name':'متجر سريع','city':'عدن','address':'شارع 1','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(a[1]))[0]==200)
    check('focused store published',call(url,f'/operator/store-submissions/{f_store_id}/decision','POST',{'decision':'publish','note':'مراجعة' if mode=='marketplace-consent' else '','revision':'2'},token(c[1]))[0]==200)
   if mode not in ('marketplace-consent','pickup-branch'):
    if historical_refund:
     consent_path=f'/stores/{f_store_id}/marketplace-consent'
     initial=get(consent_path,a[1])
     check('historical publication remains direct only until owner consent',
      initial[0]==200 and initial[1]['allowed'] is None and get(f'/public/stores/{f_store_id}')[0]==200 and
      all(row['id']!=f_store_id for row in get('/public/stores')[1]))
     check('foreign and unauthenticated accounts cannot consent for historical Store',
      get(consent_path,b[1])[0]==404 and call(url,consent_path,'PUT',{'allowed':True,'revision':initial[1]['revision']},token(b[1]))[0]==404 and
      call(url,consent_path,'PUT',{'allowed':True,'revision':initial[1]['revision']})[0]==401)
    consent=call(url,f'/stores/{f_store_id}/marketplace-consent','PUT',{'allowed':True,'revision':'1'},token(a[1]))
    if consent[0]!=200: print('Synthetic marketplace consent HTTP status',consent[0],flush=True)
    check('synthetic Merchant explicitly consents to marketplace discovery',consent[0]==200 and consent[1]['allowed'])
   if mode=='pickup-branch':
    check('branch pickup Store remains direct-only before explicit marketplace consent',
      get(f'/public/stores/{f_store_id}')[0]==200 and all(row['id']!=f_store_id for row in get('/public/stores')[1]))
   if mode=='marketplace-consent':
    stage='marketplace consent ownership and direct access'
    with (P/'database/tests/marketplace_consent.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Marketplace SQL fixture:',result.stderr,flush=True)
    check('marketplace SQL owner and direct pickup invariants',result.returncode==0)
    endpoint=f'/stores/{f_store_id}/marketplace-consent'
    initial=get(endpoint,a[1])
    check('historical and new consent start unknown',initial[0]==200 and initial[1]['allowed'] is None)
    check('unconsented store is direct only',get(f'/public/stores/{f_store_id}')[0]==200 and all(v['id']!=f_store_id for v in get('/public/stores')[1]))
    check('direct only store is not indexable',get(f'/public/stores/{f_store_id}')[1]['indexable'] is False)
    command={'allowed':True,'revision':initial[1]['revision']}
    check('consent is scoped to owner',get(endpoint,b[1])[0]==404 and call(url,endpoint,'PUT',command,token(b[1]))[0]==404)
    status,allowed=call(url,endpoint,'PUT',command,token(a[1]))
    check('owner consent publishes discovery',status==200 and allowed['allowed'] and any(v['id']==f_store_id for v in get('/public/stores')[1]))
    check('marketplace consent does not enable search indexing',get(f'/public/stores/{f_store_id}')[1]['indexable'] is False)
    check('lost response replay is idempotent',call(url,endpoint,'PUT',command,token(a[1]))==(200,allowed))
    revoke={'allowed':False,'revision':allowed['revision']}
    status,revoked=call(url,endpoint,'PUT',revoke,token(a[1]))
    check('withdrawal preserves direct store and removes discovery',status==200 and not revoked['allowed'] and get(f'/public/stores/{f_store_id}')[0]==200 and all(v['id']!=f_store_id for v in get('/public/stores')[1]))
    check('withdrawn store is not indexable',get(f'/public/stores/{f_store_id}')[1]['indexable'] is False)
    check('stale opposite intent rejected',call(url,endpoint,'PUT',command,token(a[1]))[0]==409)
    check('separate direct-only publication is rejected',call(url,f'/operator/store-submissions/{f_store_id}/decision','POST',{'decision':'publish_direct','revision':'3','note':''},token(c[1]))[0]==400)
    status,again=call(url,endpoint,'PUT',{'allowed':True,'revision':revoked['revision']},token(a[1]))
    check('one consent restores market discovery',status==200 and again['allowed'] and any(v['id']==f_store_id for v in get('/public/stores')[1]))
    status,item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':str(uuidlib.uuid4()),
     'title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER','stockQty':10,'available':True},token(a[1]))
    check('one Store offer is created',status==200)
    area_city=int(sql(f"SELECT geography.create_city('{c[0]}'::uuid,'YE','مدينة معاينة التغطية')"))
    preview_area=int(sql(f"SELECT geography.create_service_area('{c[0]}'::uuid,{area_city},'منطقة معاينة التغطية')"))
    coupon_id=int(sql(f"SELECT (promotions.create_store_coupon('{a[0]}'::uuid,{f_store_id},'VISIBILITY10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')::bigint"))
    campaign_id=int(sql(f"SELECT (promotions.create_campaign('{a[0]}'::uuid,{f_store_id},{coupon_id},'حملة المتجر',now()-interval '1 day',now()+interval '1 day',true)->>'id')::bigint"))
    sql(f"SELECT promotions.feature_campaign('{c[0]}'::uuid,{campaign_id},1,true)")
    campaign_path=f'/public/stores/{f_store_id}/marketing/campaigns/{campaign_id}'
    check('public campaign page and detail expose eligible terms',
     any(v['id']==campaign_id for v in get('/public/marketing/campaigns/page')[1]['items']) and
     get(campaign_path+'?marketplace=true')[1]['discountValue']==1000)
    check('campaign detail rejects invalid context',get(campaign_path+'?marketplace=invalid')[0]==400)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sql(f"SELECT content.operator_create_banner('لافتة المتجر التجريبية','','زيارة','store:{f_store_id}','accent','published',1)")
     st,second=call(url,'/stores','POST',{'requestId':'a0000000-0000-4000-8000-000000000002','name':'متجر مراجعة السوق'},token(a[1]))
     assert st==200
     second_id=second['id']
     assert call(url,f'/stores/{second_id}/marketplace-consent','PUT',{'allowed':True,'revision':'1'},token(a[1]))[0]==200
     assert call(url,f'/stores/{second_id}/draft','PUT',{'name':'متجر مراجعة السوق','city':'عدن','address':'شارع 2','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(a[1]))[0]==200
     assert get(f'/public/stores/{second_id}')[0]==404
     sp.run([os.environ['BTHWANI_NODE'],TEST/'marketplace-consent-browser.cjs'],
      input=json.dumps([url,a[2:],f_store_id,'متجر سريع',c[2:],second_id,b[2:],item['id'],preview_area,campaign_id]),text=True,timeout=150,check=True)
     check('Merchant visibility and Customer direct access browsers',True)
    stage='shared Store purchase across visibility changes'
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a2400000-0000-4000-8000-000000000001',{f_store_id},'YER',400,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
      SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='a2400000-0000-4000-8000-000000000001';""")
    assert credit_fixture({'requestId':str(uuidlib.uuid4()),'personId':2,'amountMinor':1000,'currency':'YER'},token(c[1]))[0]==200
    endpoint=f'/stores/{f_store_id}/marketplace-consent'
    def visibility(allowed):
     current=get(endpoint,a[1])[1]
     return call(url,endpoint,'PUT',{'allowed':allowed,'revision':current['revision']},token(a[1]))
    assert visibility(False)[0]==200
    check('campaign withdrawal preserves direct details and removes marketplace details',
     get(campaign_path+'?marketplace=true')[0]==404 and
     get(campaign_path+'?marketplace=false')[1]['code']=='VISIBILITY10')
    assert visibility(True)[0]==200
    availability_path=f'/stores/{f_store_id}/availability'
    before_preview=get(availability_path,a[1])
    preview_path=f'/stores/{f_store_id}/schedule-preview'
    preview_body={'scheduleEnabled':True,'weeklyHours':[[],[],[],[],[],[],[]],
     'closedDates':[],'instant':'2030-01-06T18:00:00Z'}
    preview_result=call(url,preview_path,'POST',preview_body,token(a[1]))
    check('schedule preview compares the saved rule without writing',
     preview_result==(200,{'savedOpen':True,'proposedOpen':False,'revision':before_preview[1]['revision']}) and
     get(availability_path,a[1])==before_preview)
    check('schedule preview denies other actors and invalid inputs',
     call(url,preview_path,'POST',preview_body,token(b[1]))[0]==404 and
     call(url,preview_path,'POST',preview_body)[0]==401 and
     call(url,preview_path,'POST',{**preview_body,'weeklyHours':[]},token(a[1]))[0]==400)
    area_path=f'/stores/{f_store_id}/area-preview'
    area_body={'serviceAreaId':preview_area,'serviceAreaIds':[preview_area]}
    area_result=call(url,area_path,'POST',area_body,token(a[1]))
    check('area preview compares active coverage without writing',
     area_result==(200,{'areaActive':True,'savedCovered':False,'proposedCovered':True,
      'proposalValid':True,'revision':before_preview[1]['revision']}) and get(availability_path,a[1])==before_preview)
    check('area preview rejects foreign and invalid requests',
     call(url,area_path,'POST',area_body,token(b[1]))[0]==404 and
     call(url,area_path,'POST',area_body)[0]==401 and
     call(url,area_path,'POST',{**area_body,'serviceAreaIds':[preview_area,preview_area]},token(a[1]))[0]==400)
    branch_path=f'/stores/{f_store_id}/branch-pickup-preview'
    branch_body={'branchId':'a2400000-0000-4000-8000-000000000099','serviceAreaId':preview_area,
     'enabled':True,'pickupPublic':True}
    branch_result=call(url,branch_path,'POST',branch_body,token(a[1]))
    check('branch pickup preview is read-only and reflects public eligibility',
     branch_result==(200,{'storePublished':True,'pickupEnabled':True,'areaActive':True,
      'savedListed':False,'proposedListed':True,'revision':'0'}) and
     get(f'/stores/{f_store_id}/branches',a[1])==(200,[]))
    check('branch pickup preview denies foreign and invalid input',
     call(url,branch_path,'POST',branch_body,token(b[1]))[0]==404 and
     call(url,branch_path,'POST',branch_body)[0]==401 and
     call(url,branch_path,'POST',{**branch_body,'branchId':'invalid'},token(a[1]))[0]==400)
    offer_path=f'/public/stores/{f_store_id}/items'
    public_offers=get(offer_path)
    check('market-visible catalogue contains the original offer',
     public_offers[0]==200 and any(v['id']==item['id'] for v in public_offers[1]))
    request={'requestId':str(uuidlib.uuid4()),'storeId':f_store_id,'handoverMethod':'pickup',
     'items':[{'itemId':item['id'],'quantity':1}]}
    status,order=call(url,'/orders','POST',request,token(b[1]))
    check('market-visible Store accepts the canonical order',status==200)
    order_path=f"/orders/{order['id']}"
    check('withdrawal leaves direct offer and existing order intact',
     visibility(False)[0]==200 and get(f'/public/stores/{f_store_id}')[0]==200 and
     get(offer_path)==(200,[{**v,'stockQty':v['stockQty']-1} if v['id']==item['id'] else v
                            for v in public_offers[1]]) and get(order_path,b[1])==(200,order) and
     all(v['id']!=f_store_id for v in get('/public/stores')[1]))
    check('original order replay survives withdrawal',call(url,'/orders','POST',request,token(b[1]))==(200,order))
    check('existing order can be paid after withdrawal',
     pay_order(call,url,order['id'],str(uuidlib.uuid4()),token(b[1]))[0]==200)
    direct_request={**request,'requestId':str(uuidlib.uuid4())}
    status,direct=call(url,'/orders','POST',direct_request,token(b[1]))
    check('direct Store uses the same offer and price after withdrawal',status==200 and
     direct['storeId']==order['storeId'] and direct['items']==order['items'])
    check('both orders reserve the same stock and preserve financial obligations',
     sql(f"SELECT count(DISTINCT stock_id) FROM inventory.movements WHERE order_id IN ({order['id']},{direct['id']}) AND kind='reserve'")=='1' and
     sql(f"SELECT count(*) FROM inventory.movements WHERE order_id IN ({order['id']},{direct['id']}) AND kind='reserve'")=='2')
    for action in ('accept','mark_ready','complete'):
     revision=get(order_path,b[1])[1]['revision']
     assert call(url,f"/stores/{f_store_id}/orders/{order['id']}/transition",'POST',
      {'action':action,'revision':revision},token(a[1]))[0]==200
    settlement_path=f"/operator/orders/{order['id']}/settle"
    settled=call(url,settlement_path,'POST',None,token(c[1]))
    check('original paid order settles once after marketplace withdrawal',
     settled[0]==200 and call(url,settlement_path,'POST',None,token(c[1]))==settled and
     get(order_path,b[1])[1]['status']=='completed')
    return
   if mode=='draft-restore':
    guest=register(4)
    sql(f"INSERT INTO identity.people VALUES(4); INSERT INTO identity.identity_links VALUES ('{guest[0]}',4); INSERT INTO merchants.merchants VALUES(104,4,'active')")
    sp.run([os.environ['BTHWANI_NODE'],TEST/'browser.cjs'],input=json.dumps([url,guest[2],guest[3]]),text=True,timeout=180,check=True)
    check('Merchant restores visible draft editor after focus',True)
    return
   if mode=='shared-catalogue':
    stage='shared catalogue browser'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('shared catalogue requires BTHWANI_BROWSER=1')
    if os.environ.get('BTHWANI_POSTMAN'):
     category_id=sql("SELECT id FROM catalog.product_categories WHERE active ORDER BY id LIMIT 1")
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/catalogue-products',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenOperator':c[1],'tokenMerchant':a[1],
       'categoryId':category_id,'productRequest':str(uuidlib.uuid4())},check)
    legacy_id=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},'b7900000-0000-4000-8000-000000000001','حليب قديم','قطعة',240,'YER',4,true)"))
    check('historical Store identity prepared for Operator linking',legacy_id>0)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/shared-catalogue-browser.cjs'],
     input=json.dumps([url,a[2:],c[2:],f_store_id,'متجر سريع',legacy_id,b[2:]]),text=True,timeout=180,check=True)
    check('Shared catalogue operator and merchant browser recovery',True)
    if os.environ.get('BTHWANI_POSTMAN'):
     import base64
     workbook=base64.b64encode((JOURNEYS/'catalogue/fixtures/offers.xlsx').read_bytes()).decode()
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/catalogue-workbook',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'workbook':workbook},check)
     variant=int(sql("SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE p.title='أرز الاستيراد'"))
     job_id=str(uuidlib.uuid4())
     commands=[{'title':'أرز الاستيراد','input':{'requestId':str(uuidlib.uuid4()),'variantId':variant,
      'unit':'كيس','priceMinor':100,'currency':'YER','stockQty':4,'available':True}}]
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/catalogue-import',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'jobId':job_id,'commands':json.dumps(commands,ensure_ascii=False)},check)
     check('Postman import conflict and close leave the original offer intact',
      sql(f"SELECT count(*) FROM catalog.products WHERE store_id={f_store_id} AND shared_variant_id={variant}")=='1')
     item=json.loads(sql(f"SELECT to_jsonb(i) FROM catalog.owner_items i WHERE provider_subject='{a[0]}' AND store_id={f_store_id} AND shared_variant_id={variant}"))
     commands=[{'title':'أرز الاستيراد','input':{'requestId':str(uuidlib.uuid4()),'variantId':variant,
      'unit':item['unit'],'priceMinor':175,'currency':item['currency'],'stockQty':item['stock_qty'],'available':item['available']},
      'update':{'itemId':item['id'],'title':item['title'],'revision':str(item['revision'])}}]
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/catalogue-import-updates',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'storeId':f_store_id,'itemId':item['id'],
       'jobId':str(uuidlib.uuid4()),'commands':json.dumps(commands,ensure_ascii=False)},check)
     check('Postman update replay changes the offer once',
      sql(f"SELECT price_minor||','||revision FROM catalog.owner_items WHERE id={item['id']} AND provider_subject='{a[0]}'")==f"175,{item['revision']+1}")
     product_id,product_revision=sql("SELECT id||','||revision FROM catalog.shared_products WHERE title='سكر الاستيراد'").split(',')
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/product-categories',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenOperator':c[1],'tokenMerchant':a[1],
       'tokenCustomer':b[1],'storeId':f_store_id,'categoryRequest':str(uuidlib.uuid4()),
       'productId':product_id,'productRevision':product_revision},check)
     check('Postman category assignment survives retirement without a stale write',
      sql(f"SELECT p.revision||','||(c.active::text) FROM catalog.shared_products p JOIN catalog.product_categories c ON c.id=p.category_id WHERE p.id={product_id}")==f"{int(product_revision)+1},false")
    return
   if mode=='store-appearance':
    stage='focused store appearance'
    sql((JOURNEYS/'store-media/qualify.sql').read_text())
    check('Store media SQL authority, history and cleanup',True)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/store-media',
      P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':f_store_id,
       'tokenMerchant':a[1],'tokenOperator':c[1],'tokenCustomer':b[1]},check)
    path=f'/stores/{f_store_id}/appearance'
    initial=get(path,a[1])
    check('appearance starts at the default revision',initial[0]==200 and initial[1]['revision']=='0')
    check('appearance is private to its owner and active Operator',get(path,b[1])[0]==404 and get('/operator'+path,a[1])[0]==403)
    value={'template':'featured','accent':'#2455E6'}
    saved=call(url,path,'POST',{'revision':'0','command':'save','value':value},token(a[1]))
    check('appearance draft does not alter the public Store',saved[0]==200 and get(path+'/public')[1]!=value)
    check('stale and unauthorized publication denied',
     call(url,path,'POST',{'revision':'0','command':'save','value':value},token(a[1]))[0]==409 and
     call(url,path,'POST',{'revision':'1','command':'publish'},token(a[1]))[0]==403)
    check('appearance submission recorded',call(url,path,'POST',{'revision':'1','command':'submit'},token(a[1]))[0]==200)
    published=call(url,'/operator'+path,'POST',{'revision':'2','command':'publish'},token(c[1]))
    check('Operator publication reaches public Store',published[0]==200 and get(path+'/public')==(200,value))
    section_store=None
    if os.environ.get('BTHWANI_BROWSER')=='1':
     section_store=f_store_id
     sid=section_store
     st,item=seed_legacy_item(f'/stores/{sid}/items',{'requestId':str(uuidlib.uuid4()),'title':'منتج ترتيب الأقسام',
      'unit':'قطعة','priceMinor':250,'currency':'YER','stockQty':10,'available':True},token(a[1]))
     check('Section ordering fixture has a scoped product',st==200)
     st,_=seed_legacy_item(f'/stores/{sid}/items',{'requestId':str(uuidlib.uuid4()),'title':'منتج معاينة إضافي',
      'unit':'قطعة','priceMinor':125,'currency':'YER','stockQty':8,'available':True},token(a[1]))
     check('Appearance preview fixture has a second scoped product',st==200)
     st,coupon=call(url,f'/stores/{sid}/coupons','POST',{'code':'SECTION'+str(sid),'title':'خصم الأقسام',
      'discountType':'percent_bps','discountValue':1000,'minSubtotalMinor':0,'active':True},token(a[1]))
     check('Section ordering fixture has a coupon',st==201)
     now=datetimelib.datetime.now(datetimelib.timezone.utc)
     st,campaign=call(url,f'/stores/{sid}/marketing/campaigns','POST',{'couponId':coupon['id'],'title':'عرض ترتيب الأقسام',
      'startsAt':(now-datetimelib.timedelta(hours=1)).isoformat(),'endsAt':(now+datetimelib.timedelta(days=1)).isoformat(),
      'platformOptIn':False},token(a[1]))
     check('Section ordering fixture has a campaign',st==201)
     st,bundle=call(url,f'/stores/{sid}/bundle-recipes','POST',{'requestId':str(uuidlib.uuid4()),
      'name':'حزمة ترتيب الأقسام','components':[{'itemId':item['id'],'quantity':1}]},token(a[1]))
     check('Section ordering fixture has a bundle',st==200)
     st,_=call(url,f"/stores/{sid}/bundle-recipes/{bundle['id']}/publication",'POST',
      {'requestId':str(uuidlib.uuid4()),'expectedRevision':0,'published':True},token(a[1]))
     check('Section ordering fixture publishes its bundle',st==200)
     value={'template':'classic','accent':'#176344','sections':['bundles','campaigns']}
     st,current=get(f'/stores/{sid}/appearance',a[1])
     st,saved=call(url,f'/stores/{sid}/appearance','POST',{'revision':current['revision'],'command':'save','value':value},token(a[1]))
     check('Section ordering fixture saves its draft',st==200)
     st,submitted=call(url,f'/stores/{sid}/appearance','POST',{'revision':saved['revision'],'command':'submit'},token(a[1]))
     check('Section ordering fixture submits its draft',st==200)
     st,_=call(url,f'/operator/stores/{sid}/appearance','POST',{'revision':submitted['revision'],'command':'publish'},token(c[1]))
     check('Section ordering fixture publishes its order',st==200)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'store-appearance/browser.cjs','--fixture-global'],
            input=json.dumps([url,a[2:],c[2:],section_store,store_category_id('البقالات والسوبر ماركت')]),text=True,timeout=130,check=True)
     check('Merchant, Operator and Customer appearance browser journey',True)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'store-media/browser.cjs','--fixture'],
            input=json.dumps([url,a[2:],c[2:],f_store_id,'متجر سريع']),text=True,timeout=160,check=True)
     check('Merchant, Operator and Customer media review and recovery journey',True)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'application-appearance/browser.cjs','--fixture'],
            input=json.dumps([url,a[2:],c[2:]]),text=True,timeout=110,check=True)
     check('Operator application publication, Customer rendering and Merchant personal appearance journey',True)
    return
   if not historical_refund:
    st,f_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':'a0000000-0000-4000-8000-000000000002','title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER','stockQty':10,'available':True},token(a[1]))
    check('focused item created',st==200)
   if mode=='merchant-stock-signals':
    stage='Merchant stock attention priorities'
    low=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'صنف منخفض','قطعة',100,'YER',2,true)"))
    empty=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'صنف نافد','قطعة',100,'YER',0,true)"))
    status,items=get(f'/stores/{f_store_id}/items',a[1])
    signals={item['id']:item.get('stockAttention') for item in items}
    check('owner exposes separate current stock signals',status==200 and signals[low]=='low' and signals[empty]=='empty' and signals[f_item['id']] is None)
    check('stock signals deny foreign owner',get(f'/stores/{f_store_id}/items',b[1])[0]==404)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/merchant-activity-browser.cjs','--fixture'],
      input=json.dumps([url,*a[2:],'متجر سريع',f_store_id,None,low,empty]),text=True,timeout=110,check=True)
     check('Merchant stock signals open the matching filtered catalogue',True)
    return
   if mode=='city-hours':
    stage='Store city hours policy'
    city=int(sql(f"SELECT geography.create_city('{c[0]}'::uuid,'YE','مدينة ساعات المتجر')"))
    endpoint=f'/stores/{f_store_id}/availability'
    status,current=get(endpoint,a[1])
    check('owner reads default city policy',status==200 and current['outsidePlatformHoursPolicy']=='delivery_only' and 'platformCityId' not in current)
    body={key:current[key] for key in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
    check('foreign owner cannot set city policy',call(url,endpoint,'PUT',{**body,'platformCityId':city},token(b[1]))[0]==404)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/store-city-hours-browser.cjs'],
      input=json.dumps([url,a[2:],f_store_id,'متجر سريع','مدينة ساعات المتجر',city]),text=True,timeout=110,check=True)
     check('Merchant city policy browser saves the selected city',True)
     status,current=get(endpoint,a[1]);body={key:current[key] for key in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
    else:
     status,current=call(url,endpoint,'PUT',{**body,'platformCityId':city,'outsidePlatformHoursPolicy':'all_orders'},token(a[1]))
     check('owner saves city policy',status==200 and current['platformCityId']==city)
     body={key:current[key] for key in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
    request={'requestId':str(uuidlib.uuid4()),'storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':f_item['id'],'quantity':1}]}
    area=int(sql(f"SELECT geography.create_service_area('{c[0]}'::uuid,{city},'منطقة ساعات المتجر')"))
    status,current=call(url,endpoint,'PUT',{**body,'platformCityId':city,'outsidePlatformHoursPolicy':'all_orders','serviceAreaIds':[area]},token(a[1]))
    check('owner configures delivery area',status==200)
    body={key:current[key] for key in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
    delivery={**request,'requestId':str(uuidlib.uuid4()),'handoverMethod':'delivery','deliverySource':'store',
     'deliveryDestination':{'serviceAreaId':area,'address':'شارع الاختبار','recipientName':'اختبار'}}
    status,delivered_order=call(url,'/orders','POST',delivery,token(b[1]))
    check('open city accepts original delivery',status==200)
    status,order=call(url,'/orders','POST',request,token(b[1]))
    check('open city accepts original pickup',status==200)
    hours={'scheduleEnabled':True,'weeklyHours':[[],[],[],[],[],[],[]]}
    check('Operator closes city',call(url,f'/operator/cities/{city}/hours','PUT',hours,token(c[1]))[0]==200)
    check('closed city blocks new pickup',call(url,'/orders','POST',{**request,'requestId':str(uuidlib.uuid4())},token(b[1]))[0]==409)
    check('closed city preserves original receipt',call(url,'/orders','POST',request,token(b[1]))==(200,order))
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/store-city-hours',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenForeign':b[1],'storeId':f_store_id,'cityId':city},check)
    status,current=call(url,endpoint,'PUT',{**body,'platformCityId':city,'outsidePlatformHoursPolicy':'delivery_only'},token(a[1]))
    check('owner changes outside-hours policy',status==200 and current['outsidePlatformHoursPolicy']=='delivery_only')
    check('pickup allowed under delivery-only policy',call(url,'/orders','POST',{**request,'requestId':str(uuidlib.uuid4())},token(b[1]))[0]==200)
    check('delivery-only policy blocks new delivery',call(url,'/orders','POST',{**delivery,'requestId':str(uuidlib.uuid4())},token(b[1]))[0]==409)
    check('closed city preserves original delivery receipt',call(url,'/orders','POST',delivery,token(b[1]))==(200,delivered_order))
    return
   if mode=='notification-scope':
    st,second=call(url,'/stores','POST',{'requestId':str(uuidlib.uuid4()),'name':'متجر نطاق آخر'},token(a[1]))
    assert st==200
    second_id=second['id']
    assert call(url,f'/stores/{second_id}/draft','PUT',{'name':'متجر نطاق آخر','city':'عدن','address':'شارع 2','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(a[1]))[0]==200
    assert call(url,f'/operator/store-submissions/{second_id}/decision','POST',{'decision':'publish','note':'','revision':'2'},token(c[1]))[0]==200
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','notification-scope'],
     input=json.dumps([url,a[2:],b[2:],a[2:],{'first':f_store_id,'second':second_id},'متجر سريع']),text=True,timeout=100,check=True)
    check('Merchant notification scope changes discard prior Store results',True)
    return
   if mode=='customer-order-qualification':
    stage='Customer order qualification'
    foreign=register(4); unmapped=register(5)
    sql(f"INSERT INTO identity.people VALUES (4); INSERT INTO identity.identity_links VALUES ('{foreign[0]}',4);")
    sys.path.insert(0,str(JOURNEYS/'contract'))
    from order_qualification import verify_order_qualification
    verify_order_qualification(url,role_origins['customer'],a,b,c,foreign,unmapped,
      f_store_id,f_item['id'],call,sql,check,token,JOURNEYS,ROOT,credit_fixture)
    return
   if mode=='branch-bundle':
    qualify_branch_bundle(a,b,c,f_store_id,'متجر سريع')
    return
   if mode=='shipment-unit':
    qualify_shipment_unit(a,b,f_store_id,'متجر سريع',c)
    return
   if mode=='replenishment':
    other=register(4)
    sql(f"INSERT INTO identity.people VALUES(4); INSERT INTO identity.identity_links VALUES ('{other[0]}',4); INSERT INTO merchants.merchants VALUES(104,4,'active')")
    qualify_replenishment(a,other,b,f_store_id,'متجر سريع',f_item['id'])
    return
   if mode=='stock-count':
    qualify_stock_count(a,b,c,{'name':'متجر سريع'},f_store_id,f_item)
    return
   if mode=='catalogue-public':
    budget_path=f'/public/stores/{f_store_id}/basket-budget-preview'
    budget_input={'currency':'YER','budgetMinor':400,'items':[{'itemId':f_item['id'],'quantity':2}]}
    before=get(f'/public/stores/{f_store_id}/items')[1]
    status,preview=call(url,budget_path,'POST',budget_input)
    check('budget preview reads current requested public offer without stock writes',
     status==200 and preview['subtotalMinor']==500 and preview['remainingMinor']==-100 and
     get(f'/public/stores/{f_store_id}/items')[1]==before)
    check('budget preview rejects missing offers and insufficient quantity',
     call(url,budget_path,'POST',{**budget_input,'items':[{'itemId':9007199254740991,'quantity':1}]})[0]==409 and
     call(url,budget_path,'POST',{**budget_input,'items':[{'itemId':f_item['id'],'quantity':11}]})[0]==409)
    qualify_public_gtin(a,f_store_id,f_item)
    qualify_catalogue_pages(a,b,f_store_id,f_item,c)
    return
   if mode in ('favorites','account-security'):
    if mode=='favorites':
     sql((JOURNEYS/'offer-favorites/qualify.sql').read_text())
    sql((P/'database/tests/public_store_publication_dates.sql').read_text())
    if mode=='favorites':
     sql((P/'database/tests/store_discovery_locations.sql').read_text())
     check('Store discovery location authorization and lifecycle SQL',True)
     location_path=f'/stores/{f_store_id}/discovery-location'
     location=get(location_path,a[1])
     check('Store discovery location starts private',location[0]==200 and location[1]['latitude'] is None and location[1]['revision']=='0')
     location_input={'revision':location[1]['revision'],'profileRevision':location[1]['profileRevision'],'latitude':15.3,'longitude':44.2}
     check('foreign Store location is protected',get(location_path,b[1])[0]==404 and
       call(url,location_path,'PUT',location_input,token(b[1]))[0]==404)
     saved_location=call(url,location_path,'PUT',location_input,token(a[1]))
     check('Store location publishes explicitly and retries safely',saved_location[0]==200 and
       call(url,location_path,'PUT',location_input,token(a[1]))==saved_location and
       get(f'/public/stores/{f_store_id}')[1].get('discoveryLocation') is None and
       get(f'/public/stores/{f_store_id}?includeDiscoveryLocation=true')[1]['discoveryLocation']=={'latitude':15.3,'longitude':44.2})
     clear={**location_input,'revision':saved_location[1]['revision'],'latitude':None,'longitude':None}
     check('Store location withdrawal is durable',call(url,location_path,'PUT',clear,token(a[1]))[0]==200 and
       'discoveryLocation' not in get(f'/public/stores/{f_store_id}?includeDiscoveryLocation=true')[1])
     if os.environ.get('BTHWANI_NEARBY_BROWSER')=='1':
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'nearby-stores/merchant-operator-browser.cjs','--fixture'],
       input=json.dumps([url,a[2:],c[2:],f_store_id,'متجر سريع']),text=True,timeout=150,check=True)
      check('Merchant location publishing and Operator readback browser journey',True)
    publication=get(f'/public/stores/{f_store_id}?includePublicationTime=true')[1]['publishedAt']
    stored=sql(f"SELECT to_char(published_at AT TIME ZONE 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"') FROM merchants.store_drafts WHERE store_id={f_store_id}")
    public_list=get('/public/stores?includePublicationTime=true')[1]
    check('public Store publication dates match the Store owner',
     datetimelib.datetime.fromisoformat(publication.replace('Z','+00:00'))==datetimelib.datetime.fromisoformat(stored.replace('Z','+00:00'))
     and next(s for s in public_list if s['id']==f_store_id)['publishedAt']==publication
     and 'publishedAt' not in get(f'/public/stores/{f_store_id}')[1]
     and all('publishedAt' not in s for s in get('/public/stores')[1]))
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/store-publication-time',
      P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':f_store_id},check)
     check('Offer favorites and popularity SQL boundaries',True)
     if os.environ.get('BTHWANI_POSTMAN'):
      run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/offer-favorites',
       P/'contracts/http/openapi.json',{'baseUrl':url,'storeId':f_store_id,'itemId':f_item['id'],
        'tokenCustomer':b[1],'tokenOther':c[1]},check)
     if os.environ.get('BTHWANI_BROWSER')=='1':
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'favorites/live-browser.cjs','--fixture'],
       input=json.dumps([url,b[2:],c[2:]]),text=True,timeout=150,check=True)
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'offer-favorites/browser.cjs','--fixture'],
       input=json.dumps([url,b[2:],f_store_id,f_item['id'],f_item['title']]),text=True,timeout=130,check=True)
      check('Customer offer favorites, popularity and invoice browser journey',True)
     stage='private Store favorites'
     base='/me/favorite-stores'; path=base+'/'+str(f_store_id)
     put=lambda who:call(url,path,'PUT',None,token(who[1]))
     remove=lambda who:call(url,path,'DELETE',None,token(who[1]))
     check('favorite requires authentication and starts unsaved',call(url,path)[0]==401 and get(path,b[1])==(200,{'storeId':f_store_id,'saved':False}))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      saved=list(pool.map(put,[b,b]))
     check('concurrent saves are idempotent and private',saved[0]==saved[1] and saved[0][1]['saved'] and
      get(base,b[1])[1]['items'][0]['storeId']==f_store_id and get(base,c[1])[1]['items']==[])
     check('another Customer cannot remove the saved Store',remove(c)[0]==200 and get(path,b[1])[1]['saved'])
     selection=base+'?storeIds='+str(f_store_id)
     empty_favorites={'items':[],'more':False}
     check('favorite selection returns only the caller’s requested published Stores',
      get(selection,b[1])==(200,{'items':[{'storeId':f_store_id,'name':'متجر سريع'}],'more':False}) and
      get(selection,c[1])==(200,empty_favorites) and get(base+'?storeIds=9007199254740991',b[1])==(200,empty_favorites) and
      call(url,selection)[0]==401)
     check('favorite selection rejects malformed, repeated or combined inputs',
      all(get(base+'?'+query,b[1])[0]==400 for query in (
       'storeIds=', 'storeIds=01', 'storeIds=1,1', 'storeIds=1&storeIds=2', 'storeIds=1&before=2',
       'storeIds='+','.join(map(str,range(1,52))))))
     consent_path=f'/stores/{f_store_id}/marketplace-consent'
     consent=get(consent_path,a[1])[1]
     check('owner withdraws marketplace visibility',call(url,consent_path,'PUT',
      {'allowed':False,'revision':consent['revision']},token(a[1]))[0]==200)
     check('direct-only published Stores remain eligible for favorites',get('/public/stores')[1]==[] and get(path,b[1])[1]['saved'] and
      get(base,b[1])[1]['items'][0]['name']=='متجر سريع' and get('/public/stores/'+str(f_store_id))[0]==200)
     sql(f"UPDATE merchants.merchants SET state='suspended' WHERE id=(SELECT merchant_id FROM merchants.store_owners WHERE store_id={f_store_id})")
     check('unavailable Stores are hidden without losing private preference',get(base,b[1])[1]['items']==[] and
      get(selection,b[1])==(200,empty_favorites) and get(path,b[1])[0]==404 and put(b)[0]==404)
     sql(f"UPDATE merchants.merchants SET state='active' WHERE id=(SELECT merchant_id FROM merchants.store_owners WHERE store_id={f_store_id})")
     check('restored Store returns to favorites and exclusive cursor works',get(path,b[1])[1]['saved'] and
      get(base+'?before='+str(f_store_id),b[1])[1]['items']==[] and get(base+'?before=0',b[1])[0]==400)
     check('removal is idempotent and no Store existence is disclosed on delete',remove(b)==remove(b) and
      not get(path,b[1])[1]['saved'] and call(url,base+'/9007199254740991','DELETE',None,token(b[1]))[0]==200)
    if mode=='account-security' or os.environ.get('BTHWANI_PASSWORD_BROWSER')=='1':
     stage='synthetic password change'
     check('browser revocation rejects missing and foreign origins',
      call(url,'/sessions','DELETE')[0]==403 and call(url,'/sessions','DELETE',headers={'Origin':'https://example.invalid'})[0]==403)
     check('browser proxy rejects native token even with allowed origin',
      call(url,'/sessions','DELETE',headers={'Origin':url,**token(b[1])})[0]==401)

     new=secrets.token_urlsafe(30)
     d=register(4)
     with tempfile.TemporaryDirectory(prefix='bthwani-password-client-') as td:
      out=pathlib.Path(td)
      compiler=ROOT/'apps/merchant/node_modules/.bin/tsc'
      run(str(compiler),'--ignoreConfig','--module','Node16','--target','ES2022','--strict','--skipLibCheck','--esModuleInterop','--rootDir',str(ROOT/'packages/api-client/src'),'--outDir',str(out),str(ROOT/'packages/api-client/src/index.ts'))
      (out/'package.json').write_text('{"type":"commonjs"}')
      (out/'node_modules').symlink_to(ROOT/'packages/api-client/node_modules',target_is_directory=True)
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/password-native.cjs'],input=json.dumps([str(out/'index.js'),url,kurl,b[1],new]),text=True,timeout=30,check=True)
      st,flow=call(kurl,'/self-service/login/api');assert st==200
      st,extra=call(kurl,'/self-service/login?flow='+flow['id'],'POST',{'method':'password','identifier':d[2],'password':d[3]});assert st==200
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/password-native.cjs'],input=json.dumps([str(out/'index.js'),url,kurl,d[1],{'id':extra['session']['id']}]),text=True,timeout=30,check=True)
      check('native selective revocation preserves current and foreign sessions',call(kurl,'/sessions/whoami',headers=token(d[1]))[0]==200 and call(kurl,'/sessions/whoami',headers=token(extra['session_token']))[0]==401 and call(kurl,'/sessions/whoami',headers=token(a[1]))[0]==200)
      st,flow=call(kurl,'/self-service/login/api');assert st==200
      st,extra=call(kurl,'/self-service/login?flow='+flow['id'],'POST',{'method':'password','identifier':d[2],'password':d[3]});assert st==200
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/password-native.cjs'],input=json.dumps([str(out/'index.js'),url,kurl,d[1],None]),text=True,timeout=30,check=True)
      check('native revocation preserves current session and revokes other',call(kurl,'/sessions/whoami',headers=token(d[1]))[0]==200 and call(kurl,'/sessions/whoami',headers=token(extra['session_token']))[0]==401 and call(kurl,'/sessions/whoami',headers=token(a[1]))[0]==200)
      ids=[]
      for _ in range(6):
       st,flow=call(kurl,'/self-service/login/api');assert st==200
       st,extra=call(kurl,'/self-service/login?flow='+flow['id'],'POST',{'method':'password','identifier':d[2],'password':d[3]});assert st==200
       ids.append(extra['session']['id'])
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/session-list-native.cjs'],input=json.dumps([str(out/'index.js'),url,kurl,d[1],ids,call(kurl,'/sessions/whoami',headers=token(a[1]))[1]['id']]),text=True,timeout=30,check=True)
      check('foreign session remains valid after denied revocation',call(kurl,'/sessions/whoami',headers=token(a[1]))[0]==200)
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/password-native.cjs'],input=json.dumps([str(out/'index.js'),url,kurl,d[1],None]),text=True,timeout=30,check=True)


     def verify_password(who,password):
      st,flow=call(kurl,'/self-service/login/api')
      assert st==200
      st,result=call(kurl,'/self-service/login?flow='+flow['id'],'POST',{'method':'password','identifier':who[2],'password':password})
      return st,result
     check('native new password authenticates same identity',verify_password(b,new)[1]['session']['identity']['id']==b[0])
     check('old native password rejected',verify_password(b,b[3])[0] in (400,401))
     nexts=[secrets.token_urlsafe(30) for _ in range(4)]
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/password-browser.cjs'],
      input=json.dumps([url,kurl,f_store_id,[b[2],new,nexts[0]],[a[2],a[3],nexts[1]],[c[2],c[3],nexts[2]],[d[2],d[3],nexts[3]]]),text=True,timeout=180,check=True)
     for who,password in zip([b,a,c,d],nexts):
      check('browser new password authenticates same identity',verify_password(who,password)[1]['session']['identity']['id']==who[0])
     check('old browser password rejected',verify_password(b,new)[0] in (400,401))
    return

   if mode in ('after-delivery-review','return-review-upgrade','return-payment-evidence','inspected-refund','partial-inspected-refund','multiline-inspected-refund','coupon-inspected-refund'):
    stage='paid synthetic completion and review'
    store=f'/stores/{f_store_id}'
    coupon=mode=='coupon-inspected-refund'
    if coupon:
     sys.path.insert(0,str(JOURNEYS/'after-delivery'))
     import merchant_coupon_refund as coupon_refund
     coupon_refund.create_coupon(call,url,f_store_id,token(a[1]),check)
    if mode in ('inspected-refund','partial-inspected-refund','multiline-inspected-refund','coupon-inspected-refund') and not historical_refund:
     sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
       VALUES ('a2400000-0000-4000-8000-000000000001',{f_store_id},'YER',400,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
       INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,gen_random_uuid());
       INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES ('a2400000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
       INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
       SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='a2400000-0000-4000-8000-000000000001';""")
    multi=mode=='multiline-inspected-refund'
    extra_item=historical_extra
    if multi and not historical_refund:
     status,extra=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':str(uuidlib.uuid4()),'title':'صنف إضافي','unit':'قطعة','priceMinor':125,'currency':'YER','stockQty':10,'available':True},token(a[1]))
     assert status==200
     extra_item=extra['id']
    if historical_refund:
     order_id=historical_order
    else:
     req={'requestId':'d9730000-0000-4000-8000-000000000001','storeId':f_store_id,'handoverMethod':'pickup',
          'items':[{'itemId':f_item['id'],'quantity':2}]}
     if multi:req['items'].append({'itemId':extra_item,'quantity':1})
     if coupon:req=coupon_refund.order_with_coupon(req)
     st,order=call(url,'/orders','POST',req,token(b[1]))
     assert st==200
     if coupon:coupon_refund.check_order(order,check)
     order_id=order['id']
    order_path=f'/orders/{order_id}'
    review_path=order_path+'/after-delivery-review'
    store_orders=store+'/orders'
    ack=store_orders+f'/{order_id}/after-delivery-review'
    create=lambda who,reason='damaged_item':call(url,review_path,'PUT',{'reason':reason},token(who[1]))
    acknowledge=lambda who:call(url,ack,'PUT',{'action':'acknowledge'},token(who[1]))
    if not historical_refund:
     check('incomplete order cannot be reported and has no review',create(b)[0]==409 and acknowledge(a)[0]==404)
    if mode=='after-delivery-review':
     rating_path=f'/me/order-store-ratings/{order_id}'
     check('incomplete orders cannot receive Store ratings',
      get(rating_path,b[1])[0]==409 and call(url,rating_path,'PUT',{'score':4},token(b[1]))[0]==409)

    if not historical_refund:
     # The provider survives database resets between batched journeys.
     credit={'requestId':str(uuidlib.uuid4()),'personId':2,'amountMinor':1000 if multi else 500,'currency':'YER'}
     assert credit_fixture(credit,token(c[1]))[0]==200
     assert pay_order(call,url,order_id,'d9730000-0000-4000-8000-000000000003',token(b[1]))[0]==200
     for action in ('accept','mark_ready','complete'):
      revision=get(order_path,b[1])[1]['revision']
      st,done=call(url,store_orders+f'/{order_id}/transition','POST',{'action':action,'revision':revision},token(a[1]))
      assert st==200
     assert done['status']=='completed'
    else:
     check('upgraded historical order remains readable by Customer',
      get(order_path,b[1])[1]['status']=='completed' and get(order_path,a[1])[0]==404)
    if mode=='after-delivery-review':
     with (P/'database/tests/store_rating_breakdown.sql').open() as fixture:
      result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
     if result.returncode:print('Rating breakdown SQL fixture:',result.stderr,flush=True)
     check('rating breakdown exposes only published aggregate counts',result.returncode==0)
     rating=f'/me/order-store-ratings/{order_id}'
     public=f'/public/stores/{f_store_id}/rating'
     check('completed order rating is private and public summary starts empty',
      get(rating,b[1])==(200,{'orderId':order_id,'storeId':f_store_id,'score':None}) and
      get(rating,a[1])[0]==404 and call(url,rating)[0]==401 and get(public)==(200,{'storeId':f_store_id,'count':0,'total':0,'counts':[0,0,0,0,0]}))
     check('rating rejects foreign orders and invalid scores',
      call(url,rating,'PUT',{'score':4},token(a[1]))[0]==404 and
      call(url,rating,'PUT',{'score':0},token(b[1]))[0]==400 and
      call(url,rating,'PUT',{'score':6},token(b[1]))[0]==400)
     rating_browser=any(os.environ.get(flag)=='1' for flag in ('BTHWANI_BROWSER','BTHWANI_RATING_BROWSER'))
     if rating_browser:
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/store-rating-browser.cjs'],
       input=json.dumps([url,*b[2:],order_id,f_store_id,c[2:]]),text=True,timeout=100,check=True)
     rate=lambda score:call(url,rating,'PUT',{'score':score},token(b[1]))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      ratings=list(pool.map(rate,[4,4]))
     check('rating replay is idempotent and a conflicting score is rejected',
      ratings[0]==ratings[1] and ratings[0][0]==200 and rate(5)[0]==409 and
      get(public)==(200,{'storeId':f_store_id,'count':1,'total':4,'counts':[0,0,0,1,0]}) and get(rating,b[1])[1]['score']==4)

     review=f'/me/store-reviews/{order_id}'
     public_reviews=f'/public/stores/{f_store_id}/reviews'
     body='تجربة متجر جيدة'
     submit=lambda who,text:call(url,review,'POST',{'body':text},token(who[1]))
     check('written review rejects foreign access and invalid text',
      get(review,a[1])[0]==404 and submit(a,body)[0]==404 and submit(b,'سطر\nآخر')[0]==400 and
      get('/operator/store-reviews',b[1])[0]==403)
     submitted=submit(b,body)
     check('written review retries preserve the original content',submitted[0]==200 and
      submit(b,body)[0]==200 and submit(b,'تغيير')[0]==409)
     if not rating_browser:
      check('pending review is private until moderation',submitted[1]['state']=='pending' and get(public_reviews)[1]['items']==[])
     # The browser may already have completed moderation.
     rows=get('/operator/store-reviews',c[1])[1]['items']
     review_id=int(sql(f'SELECT id FROM discovery.store_reviews WHERE order_id={order_id}'))
     decision_path=f'/operator/store-reviews/{review_id}/decision'
     decide=lambda decision,note:call(url,decision_path,'POST',{'decision':decision,'note':note},token(c[1]))
     if rows:
      check('Operator sees the exact pending review',rows[0]['id']==review_id and rows[0]['body']==body and rows[0]['score']==4)
     decision=decide('published','مراجعة موثقة')
     check('moderation is attributable, idempotent and public without identity',
      decision[0]==200 and decide('published','مراجعة موثقة')==decision and decide('rejected','سبب آخر')[0]==409 and
      get(public_reviews)[1]['items'][0]['body']==body and
      set(get(public_reviews)[1]['items'][0])=={'id','score','body','publishedAt'} and
      get(review,b[1])[1]['state']=='published' and sql('SELECT count(*) FROM discovery.store_reviews')=='1')

    def state():
     return sql("""SELECT md5(concat_ws('|',
       (SELECT jsonb_agg(to_jsonb(o) ORDER BY id) FROM commerce.orders o),
       (SELECT jsonb_agg(to_jsonb(s) ORDER BY id) FROM inventory.stock s),
       (SELECT jsonb_agg(to_jsonb(m) ORDER BY id) FROM inventory.movements m),
       (SELECT jsonb_agg(to_jsonb(j) ORDER BY id) FROM finance.journal_entries j),
       (SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM finance.postings p),
       (SELECT jsonb_agg(to_jsonb(r) ORDER BY stock_id,order_id) FROM inventory.reservations r)))""")
    return_path=store_orders+f"/{order_id}/returns/{f_item['id']}"
    def record_return(body,who=a,path=return_path):return call(url,path,'PUT',body,token(who[1]))
    if mode in ('inspected-refund','partial-inspected-refund','multiline-inspected-refund','coupon-inspected-refund'):
     stage='synthetic inspected refund'
     evidence='/operator/returns/payment-evidence'
     assert create(b)[0]==200 and acknowledge(a)[0]==200
     assert record_return({'action':'receive','quantity':1 if mode=='partial-inspected-refund' else 2})[0]==200
     assert record_return({'action':'inspect','condition':'apparently_intact'})[0]==200
     assert call(url,f'/operator/orders/{order_id}/settle','POST',None,token(c[1]))[0]==200
     sql('INSERT INTO finance.synthetic_refund_approvers(person_id,enabled) VALUES (3,true)')
     evidence_query=evidence+'?includeAttestation=true'+('&includeCoupon=true' if coupon else '')
     current=get(evidence_query,c[1])[1]['items'][0]
     attestation_version=current['attestation']['version']
     item=f_item['id']
     att_path=f'/operator/returns/{order_id}/items/{item}/evidence-attestation'
     attest=lambda v:call(url,att_path,'PUT',{'version':v,**({'couponReviewed':True} if coupon else {})},token(c[1]))
     partial=mode in ('partial-inspected-refund','multiline-inspected-refund')
     check('settled inspected order is available',current['paymentState']=='settled' and (current['returnedQuantity']<current['soldQuantity'] if partial and not multi else current['returnedQuantity']==current['soldQuantity']))
     assert attest(attestation_version)[0]==200
     suffix='synthetic-partial-refund' if partial else 'synthetic-refund'
     op_path=f'/operator/orders/{order_id}/items/{item}/{suffix}'
     customer_path=f'/customer/orders/{order_id}/items/{item}/{suffix}'
     merchant_path=f'/merchant/orders/{order_id}/items/{item}/{suffix}'
     st,preview=get(op_path,c[1])
     check('authorized Operator reviews exact eligible refund',st==200 and preview['status']=='eligible')
     if coupon:coupon_refund.check_refund(preview,check)
     refund_version=preview['evidenceVersion']
     key=str(uuidlib.uuid4())
     command={'requestId':key,'version':refund_version,'reason':'partial_return_verified' if partial else 'full_return_verified'}
     def refund(body=command,who=c):
      return call(url,op_path,'PUT',body,token(who[1]))
     check('refund denies missing session, merchant and customer',call(url,op_path)[0]==401 and
       get(op_path,a[1])[0]==403 and refund(who=b)[0]==403 and refund(who=a)[0]==403)
     check('stale evidence cannot move money',refund({**command,'version':'0'*64})[0]==409)
     count=sql('SELECT count(*) FROM finance.journal_entries')
     # Deliberately simulate an unavailable Merchant share in the disposable database.
     # Restore the exact balance before any successful financial operation.
     account,balance=sql(f"""SELECT a.id::text||':'||a.balance_minor::text FROM finance.accounts a
       JOIN merchants.store_owners so ON so.merchant_id=a.owner_id
       WHERE so.store_id={f_store_id} AND a.owner_type='merchant' AND a.account_kind='available' AND a.currency='YER'""").split(':')
     sql(f'UPDATE finance.accounts SET balance_minor=0 WHERE id={account}')
     try:
      check('insufficient Merchant funds cannot be recovered',refund()[0]==409 and
       sql('SELECT count(*) FROM finance.journal_entries')==count and
       sql(f'SELECT balance_minor FROM finance.accounts WHERE id={account}')=='0')
     finally:
      sql(f'UPDATE finance.accounts SET balance_minor={int(balance)} WHERE id={account}')
     contenders=[command,{**command,'requestId':str(uuidlib.uuid4())}]
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      results=list(pool.map(refund,contenders))
     check('competing requests have exactly one financial effect',sorted(r[0] for r in results)==[200,409] and
       int(sql('SELECT count(*) FROM finance.journal_entries'))==int(count)+1)
     winner=next(i for i,r in enumerate(results) if r[0]==200)
     receipt=results[winner]
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      replay=list(pool.map(refund,[contenders[winner],contenders[winner]]))
     check('concurrent exact replay returns the original receipt',replay==[receipt,receipt] and
       int(sql('SELECT count(*) FROM finance.journal_entries'))==int(count)+1)
     check('changed evidence on same request is rejected',refund({**contenders[winner],'version':'0'*64})[0]==409)
     reads=[get(customer_path,b[1]),get(merchant_path,a[1]),get(customer_path,a[1]),get(merchant_path,b[1])]
     print('Refund role read statuses', [r[0] for r in reads], flush=True)
     if reads[0][0]!=200:
      print('Refund customer SQL diagnostic',sql(f"SELECT customer_person_id, (SELECT person_id FROM identity.identity_links WHERE provider_subject='{b[0]}') FROM commerce.orders WHERE id={order_id}"),flush=True)
     check('Customer and Merchant see authorized receipt',
       [r[0] for r in reads]==[200,200,404,404] and
       all(r[1]['refundEntryId']==receipt[1]['refundEntryId'] for r in reads[:2]))
     check('refund journal is balanced and includes original principal',
       sql(f"""SELECT count(*) FROM finance.journal_entries j JOIN
         (SELECT entry_id,sum(amount_minor) total FROM finance.postings GROUP BY entry_id) p ON p.entry_id=j.id
         WHERE j.reference_id={order_id} AND j.reference_type LIKE '%refund%' AND p.total=0""")=='1')
     stop_api(proc)
     proc=start_api(api_binary)
     check('refund receipt and exact replay survive API restart',
       get(op_path,c[1])==receipt and refund(contenders[winner])==receipt and
       get(customer_path,b[1])[1]['refundEntryId']==receipt[1]['refundEntryId'])
     if os.environ.get('BTHWANI_POSTMAN') and (not partial or multi):
      sys.path.insert(0,str(TEST))
      run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
       JOURNEYS/('contract/multiline-inspected-refund' if multi else 'contract/inspected-refund'),P/'contracts/http/openapi.json',
       {'baseUrl':url,'tokenOperator':c[1],'tokenCustomer':b[1],'tokenMerchant':a[1],
        'orderId':order_id,'itemId':item,'requestId':contenders[winner]['requestId'],'version':refund_version,
        'amountMinor':coupon_refund.NET if coupon else 500},check)
     if os.environ.get('BTHWANI_BROWSER')=='1':
      credit={'requestId':str(uuidlib.uuid4()),'personId':2,'amountMinor':1000 if multi else 500,'currency':'YER'}
      assert credit_fixture(credit,token(c[1]))[0]==200
      request={'requestId':str(uuidlib.uuid4()),'storeId':f_store_id,'handoverMethod':'pickup',
       'items':[{'itemId':item,'quantity':2}]}
      if multi:request['items'].append({'itemId':extra_item,'quantity':1})
      if coupon:request=coupon_refund.order_with_coupon(request)
      status,browser_order=call(url,'/orders','POST',request,token(b[1]))
      assert status==200
      bid=browser_order['id']
      bpath=f'/orders/{bid}'
      assert pay_order(call,url,bid,str(uuidlib.uuid4()),token(b[1]))[0]==200
      for action in ('accept','mark_ready','complete'):
       revision=get(bpath,b[1])[1]['revision']
       assert call(url,store_orders+f'/{bid}/transition','POST',{'action':action,'revision':revision},token(a[1]))[0]==200
      assert call(url,bpath+'/after-delivery-review','PUT',{'reason':'damaged_item'},token(b[1]))[0]==200
      assert call(url,store_orders+f'/{bid}/after-delivery-review','PUT',{'action':'acknowledge'},token(a[1]))[0]==200
      breturn=store_orders+f'/{bid}/returns/{item}'
      assert call(url,breturn,'PUT',{'action':'receive','quantity':1 if partial and not multi else 2},token(a[1]))[0]==200
      assert call(url,breturn,'PUT',{'action':'inspect','condition':'apparently_intact'},token(a[1]))[0]==200
      assert call(url,f'/operator/orders/{bid}/settle','POST',None,token(c[1]))[0]==200
      page=get(evidence_query,c[1])[1]['items']
      reviewed=next(row for row in page if row['orderId']==bid)['attestation']['version']
      assert call(url,f'/operator/returns/{bid}/items/{item}/evidence-attestation','PUT',
       {'version':reviewed,**({'couponReviewed':True} if coupon else {})},token(c[1]))[0]==200
      if coupon:
       observed=next(row for row in get(evidence_query,c[1])[1]['items']
                     if row['orderId']==bid and row['itemId']==item)
       check('Browser coupon refund has settled, currently attested evidence',
        observed['paymentState']=='settled' and observed['attestation']['state']=='recorded')
      if multi:
       extra_return=store_orders+f'/{bid}/returns/{extra_item}'
       assert call(url,extra_return,'PUT',{'action':'receive','quantity':1},token(a[1]))[0]==200
       assert call(url,extra_return,'PUT',{'action':'inspect','condition':'apparently_intact'},token(a[1]))[0]==200
       page=get(evidence+'?includeAttestation=true',c[1])[1]['items']
       reviewed=next(row for row in page if row['orderId']==bid and row['itemId']==extra_item)['attestation']['version']
       assert call(url,f'/operator/returns/{bid}/items/{extra_item}/evidence-attestation','PUT',{'version':reviewed},token(c[1]))[0]==200
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'after-delivery/inspected-refund-browser.cjs',*(['--partial'] if partial else []),*(['--multiline'] if multi else []),*(['--coupon'] if coupon else [])],
       input=json.dumps([role_origins,b[2:],a[2:],c[2:],{'id':bid},'متجر سريع',item,extra_item]),text=True,timeout=160,check=True)
      check('Browser confirmation recovery and role readback record one refund',
       sql(f"SELECT count(*) FROM finance.{'partial_inspected_wallet_refunds' if partial else 'inspected_wallet_refunds'} WHERE order_id={bid}")==('2' if multi else '1'))
     sql("UPDATE operators.operators SET state='suspended' WHERE person_id=3")
     check('revoked Operator cannot replay or read',refund(contenders[winner])[0]==403 and get(op_path,c[1])[0]==403)
     return
    if mode=='return-payment-evidence':
     stage='operator return evidence'
     evidence='/operator/returns/payment-evidence'
     check('operator evidence rejects Store and Customer accounts or a partial cursor',
       get(evidence,a[1])[0]==403 and get(evidence,b[1])[0]==403 and
       call(url,evidence)[0]==401 and get(evidence+'?beforeItem=1',c[1])[0]==400)
     assert create(b)[0]==200 and acknowledge(a)[0]==200
     check('an acknowledged report without inspection never appears on the evidence queue',get(evidence,c[1])==(200,{'items':[],'more':False}))
     assert record_return({'action':'receive','quantity':1})[0]==200
     check('a physically received but uninspected item is still excluded',get(evidence,c[1])==(200,{'items':[],'more':False}))
     assert record_return({'action':'inspect','condition':'damaged'})[0]==200
     paid=get(evidence,c[1])[1]['items'][0]
     check('operator sees the exact inspected line and original held payment journal',
      paid['orderId']==order_id and paid['itemId']==f_item['id'] and paid['returnedQuantity']==1 and paid['soldQuantity']==2 and
      paid['orderTotalMinor']==500 and paid['lineTotalMinor']==500 and paid['paymentState']=='held' and paid['settlementEntryId'] is None and
      paid['holdEntryId']==int(sql(f"SELECT id FROM finance.journal_entries WHERE idempotency_key='order_hold:{order_id}'")))
     att_path=f"/operator/returns/{order_id}/items/{f_item['id']}/evidence-attestation"
     attest=lambda version,who=c:call(url,att_path,'PUT',{'version':version},token(who[1]))
     old=get(evidence+'?includeAttestation=true',c[1])[1]['items'][0]['attestation']
     before_review=state()
     check('versioned review is opt-in and restricted to active Operators',
      'attestation' not in paid and old['state']=='pending' and old['recordedAt'] is None and
      attest(old['version'],a)[0]==403 and attest('not-a-version')[0]==400)
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      receipts=list(pool.map(attest,[old['version'],old['version']]))
     st,old_receipt=receipts[0]
     check('concurrent exact-version attestations return one immutable receipt',
      receipts[0]==receipts[1] and st==200 and sql('SELECT count(*) FROM finance.return_evidence_attestations')=='1')
     check('review records the exact presented version once, without financial effects',
      st==200 and old_receipt['state']=='recorded' and old_receipt['version']==old['version'] and old_receipt['recordedAt'] is not None and
      attest(old['version'])==(200,old_receipt) and sql('SELECT count(*) FROM finance.return_evidence_attestations')=='1' and state()==before_review)
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      settlement_future=pool.submit(call,url,f'/operator/orders/{order_id}/settle','POST',None,token(c[1]))
      replay_future=pool.submit(attest,old['version'])
      settle=settlement_future.result()
      raced_replay=replay_future.result()
     check('attestation replay racing settlement cannot record a stale new version',
      (raced_replay==(200,old_receipt) or raced_replay[0]==409) and
      sql('SELECT count(*) FROM finance.return_evidence_attestations')=='1')
     check('actual synthetic settlement is visible as its exact linked journal entry',settle[0]==200 and
      (current:=get(evidence,c[1])[1]['items'][0])['paymentState']=='settled' and current['holdEntryId']==paid['holdEntryId'] and
      current['settlementEntryId']==settle[1]['entryId'])
     current_review=get(evidence+'?includeAttestation=true',c[1])[1]['items'][0]['attestation']
     check('settlement invalidates a stale attestation version without rewriting its history',
      current_review['state']=='changed' and current_review['recordedAt'] is None and current_review['version']!=old['version'] and
      attest(old['version'])[0]==409 and sql("SELECT snapshot->'detail'->>'paymentState' FROM finance.return_evidence_attestations")=='held')
     # Historical read fixtures in the disposable DB. They are not commercial
     # operations and never touch the active development data.
     sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
       SELECT n,gen_random_uuid(),2,{f_store_id},'completed','YER',CASE WHEN n=9751 THEN 0 ELSE 250 END,'pickup'
       FROM generate_series(9750,9769) n;
       INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
       SELECT o.id,i.id,i.stock_id,i.stock_id,'سجل اختبار سابق','رغيف',o.total_minor,1,o.total_minor
       FROM commerce.orders o CROSS JOIN catalog.store_items i WHERE o.id BETWEEN 9750 AND 9769 AND i.id={f_item['id']};
       INSERT INTO commerce.after_delivery_reviews(order_id,reason,submitted_at,acknowledged_at,acknowledged_by)
       SELECT n,'wrong_item','2026-01-01 01:00+00','2026-01-01 02:00+00',1 FROM generate_series(9750,9769) n;
       INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
       SELECT n,{f_item['id']},1,'2026-01-01 03:00+00',1,'different_item','2026-01-01 04:00+00',1 FROM generate_series(9750,9769) n;
       SELECT finance.next_entry('order_hold:9750','order_hold',9750,'YER',249);
       SELECT finance.next_entry('order_hold:9753','order_hold',9753,'YER',250);
       SELECT finance.next_entry('order_release:9753','order_release',9753,'YER',250)""")
     first=get(evidence,c[1])[1]
     end=first['items'][-1]
     tail=f"{evidence}?beforeOrder={end['orderId']}&beforeItem={end['itemId']}"
     second=get(tail,c[1])[1]
     rows=first['items']+second['items']
     states={row['orderId']:row['paymentState'] for row in rows}
     check('pagination bounds the queue and breaks timestamp ties without overlap',
       first['more'] and len(first['items'])==20 and not second['more'] and [r['orderId'] for r in rows]==[order_id,*range(9769,9749,-1)])
     check('zero, no ledger evidence, conflicting principal and actual settlement remain distinct',
       states[9751]=='not_required' and states[9752]=='no_evidence' and states[9750]=='evidence_conflict' and states[9753]=='released' and states[order_id]=='settled')
     check('invalid and unrelated cursors never become the newest page',
       get(evidence+'?beforeOrder=01&beforeItem=2',c[1])[0]==400 and get(evidence+'?beforeOrder=99&beforeItem=99',c[1])[0]==404)
     before=state()
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--return-payment-evidence'],input=json.dumps([url,c[2:],{'orderId':order_id,'entryId':settle[1]['entryId'],'version':current_review['version'],'itemId':f_item['id']}]),text=True,timeout=100,check=True)
     check('browser evidence and retries do not change orders, inventory or money',state()==before)
     final=get(evidence+'?includeAttestation=true',c[1])[1]['items'][0]['attestation']
     check('the browser recorded only the new exact version and kept the old held snapshot',
      final['state']=='recorded' and final['version']==current_review['version'] and
      sql("SELECT string_agg(snapshot->'detail'->>'paymentState',',' ORDER BY attested_at) FROM finance.return_evidence_attestations")=='held,settled' and
      attest(final['version'])==(200,final))

     sql("UPDATE operators.operators SET state='suspended' WHERE person_id=3")
     check('revoked Operator is denied previous evidence cursors and attestation replay',get(tail,c[1])[0]==403 and attest(final['version'])[0]==403)
     check('runtime may execute the scoped read but cannot access raw payment entries',
      sql("SELECT has_function_privilege('scope_runtime','finance.read_return_payment_evidence(uuid,bigint,bigint)','EXECUTE') AND NOT has_table_privilege('scope_runtime','finance.journal_entries','SELECT,INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','finance.return_evidence_attestations','SELECT,INSERT,UPDATE,DELETE')")=='t')
     return
    if mode=='return-review-upgrade':
     check('v73 records an acknowledged report without a physical receipt',create(b,'wrong_item')[0]==200 and acknowledge(a)[0]==200)
     legacy=get(order_path+'?includeAfterDeliveryReview=true',b[1])[1]
     immutable=state()
     check('v74 schema upgrade keeps the v73 backend and acknowledged report compatible',
       migrate('74').returncode==0 and version()=='74' and get(order_path+'?includeAfterDeliveryReview=true',b[1])==(200,legacy))
     stop_api(proc)
     proc=start_api(api_binary)
     check('v74 backend does not infer return or inspection from previously acknowledged report',
       get(order_path+'?includeReturnInspection=true',b[1])==(200,legacy) and sql('SELECT count(*) FROM commerce.return_inspections')=='0')
     check('inspection before physical receipt is still denied on an acknowledged legacy report',
       record_return({'action':'inspect','condition':'different_item'})[0]==409)
     check('a Merchant may explicitly record a real handover fact on the same legacy report',
       record_return({'action':'receive','quantity':1})[0]==200 and record_return({'action':'inspect','condition':'different_item'})[0]==200)
     upgraded=get(order_path+'?includeReturnInspection=true',b[1])[1]
     check('new evidence extends but never changes the legacy report, order, prior stock or ledger',
       upgraded['returnedItems'][0]['condition']=='different_item' and {k:v for k,v in upgraded.items() if k!='returnedItems'}==legacy and state()==immutable)
     print('FOCUSED RESULT',checks,'checks passed',flush=True)
     raise SystemExit(0)
    check('return receipt requires an acknowledged review on the exact sold line',
     record_return({'action':'receive','quantity':1})[0]==409 and
     record_return({'action':'inspect','condition':'damaged'})[0]==409 and
     record_return({'action':'receive','quantity':1},path=store_orders+f"/{order_id}/returns/999999")[0]==404)
    unused={'requestId':'d9740000-0000-4000-8000-000000000003','title':'صنف لم يصل','unit':'حبة','priceMinor':0,'currency':'YER','stockQty':2,'available':True}
    st,empty_item=seed_legacy_item(store+'/items',unused,token(a[1]))
    assert st==200
    missing_req={**req,'requestId':'d9740000-0000-4000-8000-000000000004','items':[{'itemId':empty_item['id'],'quantity':1}]}
    st,missing_order=call(url,'/orders','POST',missing_req,token(b[1]))
    assert st==200
    missing_id=missing_order['id']
    for action in ('accept','mark_ready','complete'):
     st,missing_order=call(url,f"{store_orders}/{missing_id}/transition",'POST',{'action':action,'revision':missing_order['revision']},token(a[1]))
     assert st==200
    assert call(url,f'/orders/{missing_id}/after-delivery-review','PUT',{'reason':'missing_item'},token(b[1]))[0]==200
    assert call(url,f'{store_orders}/{missing_id}/after-delivery-review','PUT',{'action':'acknowledge'},token(a[1]))[0]==200
    check('an acknowledged missing item cannot be recorded as physically returned',
     record_return({'action':'receive','quantity':1},path=f"{store_orders}/{missing_id}/returns/{empty_item['id']}")[0]==409)
    before=state()
    check('foreign owner and invalid reason cannot create a report',create(a)[0]==404 and create(b,'refund_now')[0]==400 and sql(f'SELECT count(*) FROM commerce.after_delivery_reviews WHERE order_id={order_id}')=='0')
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'after-delivery/review-browser.cjs'],input=json.dumps([url,b[2:],a[2:],order,'متجر سريع']),text=True,timeout=100,check=True)
    customer=get(order_path+'?includeAfterDeliveryReview=true',b[1])[1]
    merchant=get(store_orders+'?includeAfterDeliveryReview=true',a[1])[1][0]
    persisted=customer['afterDeliveryReview']
    check('both actors see exactly one acknowledged review',persisted==merchant['afterDeliveryReview'] and persisted['orderId']==order_id and persisted['acknowledgedAt'] and persisted['reason']=='damaged_item')
    check('older clients retain identical order shape and status',get(order_path,b[1])[1]=={k:v for k,v in customer.items() if k!='afterDeliveryReview'} and 'afterDeliveryReview' not in get(store_orders,a[1])[1][0])
    check('exact retries do not replace reason or acknowledgement',create(b)==(200,persisted) and create(b,'wrong_item')[0]==409 and acknowledge(a)==(200,persisted))
    check('foreign users are denied the current report or acknowledgement',get(order_path+'?includeAfterDeliveryReview=true',a[1])[0]==404 and get(store_orders+'?includeAfterDeliveryReview=true',b[1])[0]==404 and acknowledge(b)[0]==404)
    store_follow_up=store_orders+'/page?state=follow_up'
    store_exact=store_orders+f'/{order_id}'
    check('follow-up is Merchant-only, and the exact owned read retains completed review facts',
     get(store_follow_up,a[1])==(200,{'items':[],'more':False}) and get(store_follow_up,b[1])[0]==404 and
     get('/orders/page?state=follow_up',b[1])[0]==400 and get(store_exact,b[1])[0]==404 and
     get(store_exact,a[1])[1]['afterDeliveryReview']==persisted)
    returned=get(order_path+'?includeReturnInspection=true',b[1])[1]['returnedItems'][0]
    assert returned['quantity']==1 and returned['condition']=='damaged' and returned['inspectedAt']
    receipt={'action':'receive','quantity':1}; inspection={'action':'inspect','condition':'damaged'}
    check('the physical receipt and inspection are exact scoped readback for both actors',
     get(store_orders+'?includeReturnInspection=true',a[1])[1][0]['returnedItems']==[returned] and
     'returnedItems' not in customer and 'returnedItems' not in merchant)
    check('receipt and inspection replay without changing quantity or outcome',
     record_return(receipt)==(200,returned) and record_return(inspection)==(200,returned) and
     record_return({**receipt,'quantity':2})[0]==409 and record_return({**inspection,'condition':'inconclusive'})[0]==409)
    check('computed sold quantity, input shape and Merchant scope independently constrain receipt',
     record_return({**receipt,'quantity':3})[0]==409 and record_return({'action':'inspect','condition':'damaged','quantity':1})[0]==400 and
     record_return(receipt,b)[0]==404 and get(order_path+'?includeReturnInspection=true',a[1])[0]==404)
    sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={f_store_id}")
    check('revoking the Merchant grant hides follow-up and exact readback',get(store_follow_up,a[1])[0]==404 and get(store_exact,a[1])[0]==404)
    check('revoking the Merchant grant denies receipt, inspection, and acknowledgement replay',acknowledge(a)[0]==404 and record_return(receipt)[0]==404 and record_return(inspection)[0]==404)
    check('physical intake and inspection do not mutate orders, inventory, reservations or money',state()==before and sql('SELECT count(*) FROM commerce.return_inspections')=='1' and sql('SELECT count(*) FROM commerce.after_delivery_reviews')=='2')
    if mode=='after-delivery-review':
     second_rating=f'/me/order-store-ratings/{missing_id}'
     second_review=f'/me/store-reviews/{missing_id}'
     assert call(url,second_rating,'PUT',{'score':2},token(b[1]))[0]==200
     assert call(url,second_review,'POST',{'body':'مراجعة مرفوضة للاختبار'},token(b[1]))[0]==200
     pending=get('/operator/store-reviews',c[1])[1]['items']
     check('pending moderation queue is scoped and contains the second review',
      len(pending)==1 and pending[0]['orderId']==missing_id and get('/operator/store-reviews',b[1])[0]==403)
     reject_path=f"/operator/store-reviews/{pending[0]['id']}/decision"
     rejection={'decision':'rejected','note':'بيانات غير مناسبة للنشر'}
     rejected=call(url,reject_path,'POST',rejection,token(c[1]))
     check('rejection is private, replayable and never published',
      rejected[0]==200 and call(url,reject_path,'POST',rejection,token(c[1]))==rejected and
      get(second_review,b[1])[1]['state']=='rejected' and
      all(v['body']!='مراجعة مرفوضة للاختبار' for v in get(public_reviews)[1]['items']))
     sql("UPDATE operators.operators SET state='suspended' WHERE person_id=3")
     check('suspended Operator cannot read or replay moderation',
      get('/operator/store-reviews',c[1])[0]==403 and call(url,reject_path,'POST',rejection,token(c[1]))[0]==403)

    return
   if mode=='stock-transfer':
    stage='branch stock transfer'
    item_id=f_item['id']; store_path=f'/stores/{f_store_id}'
    item_path=f'{store_path}/items/{item_id}'
    locations=item_path+'/stock/locations'
    st,city=call(url,'/operator/cities','POST',{'name':'مدينة المخزون','countryCode':'YE'},token(c[1]))
    assert st==200
    st,zone=call(url,f"/operator/cities/{city['id']}/service-areas",'POST',{'name':'منطقة المخزون'},token(c[1]))
    assert st==200
    branch_id='a0710000-0000-4000-8000-000000000001'; branch_name='فرع المخزون التجريبي'
    branch_path=store_path+'/branches/'+branch_id
    branch={'name':branch_name,'address':'شارع الفرع 7','serviceAreaId':zone['id'],'enabled':True,'revision':'0'}
    assert call(url,branch_path,'PUT',branch,token(a[1]))[0]==200
    order={'requestId':'a0710000-0000-4000-8000-000000000002','storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':item_id,'quantity':2}]}
    st,held=call(url,'/orders','POST',order,token(b[1]))
    assert st==200
    transfer_id='a0710000-0000-4000-8000-000000000003'
    def transfer(body,who=a):return call(url,locations,'POST',body,token(who[1]))
    balance=get(locations,a[1])[1]
    initial={'requestId':transfer_id,'branchId':branch_id,'direction':'to_branch','quantity':9,'revision':balance['revision']}
    check('only the current Store owner can read or transfer Stock, and held stock cannot move',
     get(locations,b[1])[0]==404 and call(url,locations)[0]==401 and transfer(initial,b)[0]==404 and transfer(initial)[0]==409)
    check('failed transfer does not create branch balance or receipt',get(locations,a[1])[1]==balance and sql('SELECT count(*) FROM inventory.branch_transfers')=='0')
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/stock-transfer-browser.cjs'],input=json.dumps([url,a[2],a[3],'متجر سريع',f_store_id,item_id,branch_name]),text=True,timeout=90,check=True)
    current=get(locations,a[1])[1]
    last=current['lastTransfer']
    check('one native receipt has exactly two matching legs and leaves hold untouched',
     current['availableQty']==5 and current['branches'][0]['availableQty']==3 and sql('SELECT count(*) FROM inventory.branch_transfers')=='1' and
     sql("SELECT string_agg(kind,',' ORDER BY kind) FROM inventory.movements WHERE transfer_id IS NOT NULL")=='transfer_in,transfer_out' and get(item_path+'/stock',a[1])[1]['heldQty']=='2')
    replay={**initial,'requestId':last['requestId'],'quantity':3}
    check('changed intent with the same request ID conflicts; replay is immutable',transfer({**replay,'quantity':4})[0]==409 and transfer(replay)==(200,last))
    check('branch stock does not increase new checkout availability',call(url,'/orders','POST',{**order,'requestId':'a0710000-0000-4000-8000-000000000004','items':[{'itemId':item_id,'quantity':6}]},token(b[1]))[0]==409)
    next_req={**initial,'quantity':1,'revision':current['revision']}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     races=list(pool.map(transfer,[next_req,{**next_req,'requestId':'a0710000-0000-4000-8000-000000000005'}]))
    check('two concurrent intents on the same revision produce exactly one transfer',sorted(r[0] for r in races)==[200,409] and sql('SELECT count(*) FROM inventory.branch_transfers')=='2')
    check('branch address and unit cannot relabel existing located stock',call(url,branch_path,'PUT',{**branch,'address':'عنوان مختلف','revision':'1'},token(a[1]))[0]==409 and
      call(url,item_path,'PUT',{'title':'خبز بر','unit':'كرتون','priceMinor':250,'currency':'YER','stockQty':4,'available':True,'revision':get(locations,a[1])[1]['revision']},token(a[1]))[0]==409)
    check('branch can be deactivated without losing its stock',call(url,branch_path,'PUT',{**branch,'enabled':False,'revision':'1'},token(a[1]))[0]==200)
    restore={**initial,'requestId':'a0710000-0000-4000-8000-000000000006','quantity':4,'revision':get(locations,a[1])[1]['revision']}
    check('disabled branch refuses inbound stock but can return it',transfer(restore)[0]==409 and transfer({**restore,'direction':'from_branch'})[0]==200)
    st,balanced=get(locations,a[1])
    check('return restores original unlocated free amount and preserves original order hold',st==200 and balanced['availableQty']==8 and balanced['branches'][0]['availableQty']==0 and get(item_path+'/stock',a[1])[1]['heldQty']=='2')
    import uuid
    supplier_path=f'/stores/{f_store_id}/suppliers'
    supplier_input={'requestId':str(uuid.uuid4()),'name':'مورد اختبار API'}
    def add_supplier(body,who=a):return call(url,supplier_path,'POST',body,token(who[1]))
    status,supplier=add_supplier(supplier_input)
    check('supplier directory is scoped and creation replays',status==200 and add_supplier(supplier_input)==(status,supplier) and
     add_supplier(supplier_input,b)[0]==404 and get(supplier_path,b[1])[0]==404 and add_supplier({**supplier_input,'requestId':str(uuid.uuid4())})[0]==409)
    supplier_status=supplier_path+'/'+supplier['id']+'/status'
    status,disabled=call(url,supplier_status,'POST',{'revision':supplier['revision'],'active':False},token(a[1]))
    check('supplier deactivation is revision guarded',status==200 and not disabled['active'] and
     call(url,supplier_status,'POST',{'revision':supplier['revision'],'active':False},token(a[1]))==(status,disabled))
    purchase_path=item_path+'/purchase-orders'
    purchase={'requestId':str(uuid.uuid4()),'supplier':'مورد اختبار','quantity':3}
    def create_purchase(body,who=a):return call(url,purchase_path,'POST',body,token(who[1]))
    status,po=create_purchase(purchase)
    check('purchase creation is scoped and replayable',status==200 and create_purchase(purchase)==(status,po) and
     create_purchase({**purchase,'quantity':4})[0]==409 and create_purchase(purchase,b)[0]==404)
    receipt_path=purchase_path+'/'+po['id']+'/receipts'
    def receive_purchase(body,who=a):return call(url,receipt_path,'POST',body,token(who[1]))
    delivery={'requestId':str(uuid.uuid4()),'stockId':po['stockId'],'quantity':2,'reference':'purchase-race-1'}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(receive_purchase,[delivery,{**delivery,'requestId':str(uuid.uuid4()),'reference':'purchase-race-2'}]))
    check('concurrent purchase receipts cannot exceed the ordered quantity',sorted(r[0] for r in results)==[200,409] and
     get(purchase_path,a[1])[1][0]['received']==2 and receive_purchase(delivery,b)[0]==404)
    winner=delivery if results[0][0]==200 else {**delivery,'requestId':results[1][1]['requestId'],'reference':'purchase-race-2'}
    check('purchase receipt replays exactly',receive_purchase(winner)[0]==200 and
     receive_purchase({**winner,'quantity':1})[0]==409)
    rejection_path=purchase_path+'/'+po['id']+'/rejections'
    rejection={'requestId':str(uuid.uuid4()),'stockId':po['stockId'],'quantity':1,'reference':'رفض API','reason':'تالف'}
    def reject_delivery(body,who=a):return call(url,rejection_path,'POST',body,token(who[1]))
    available_before=get(item_path+'/stock',a[1])[1]['availableQty']
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     rejected=list(pool.map(reject_delivery,[rejection,rejection]))
    available_after=get(item_path+'/stock',a[1])[1]['availableQty']
    check('concurrent purchase rejection replays without changing stock',
     rejected[0]==rejected[1] and rejected[0][0]==200 and available_after==available_before)
    check('purchase rejection rejects changed intent and other owners',reject_delivery({**rejection,'reason':'مختلف'})[0]==409 and
     reject_delivery(rejection,b)[0]==404 and get(rejection_path,b[1])[0]==404 and
     get(rejection_path,a[1])==(200,[rejected[0][1]]))
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/purchase-orders-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع',item_id,'خبز بر']),text=True,timeout=90,check=True)
    check('Merchant restores an uncertain purchase receipt',sql('SELECT count(*) FROM inventory.purchase_order_receipts')=='2')
    lots_path=item_path+'/stock/purchase-lots'
    lots=get(lots_path,a[1])
    check('purchase lot trace is scoped and records expiry',lots[0]==200 and len(lots[1])==1 and
     lots[1][0]['lotCode']=='LOT-BROWSER' and lots[1][0]['expiresOn']=='2090-12-31' and get(lots_path,b[1])[0]==404)

    second_status,second_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':str(uuid.uuid4()),'title':'صنف دفعة ثان','unit':'قطعة','priceMinor':100,'currency':'YER','stockQty':2,'available':True},token(a[1]))
    check('second purchase item created',second_status==200)
    second_item=second_item['id']
    status,batch_supplier=add_supplier({'requestId':str(uuid.uuid4()),'name':'مورد دفعات الاختبار'})
    check('batch supplier created',status==200)
    batch_path=f'/stores/{f_store_id}/purchase-batches'
    batch_input={'requestId':str(uuid.uuid4()),'supplierId':batch_supplier['id'],'lines':[{'itemId':item_id,'quantity':3},{'itemId':second_item,'quantity':5}]}
    def batch(body,who=a):return call(url,batch_path,'POST',body,token(who[1]))
    rejected=[batch(batch_input,b)[0],get(batch_path,b[1])[0],batch({**batch_input,'lines':[batch_input['lines'][0]]*2})[0]]
    check(f'batch rejects other owners and duplicate lines {rejected}',rejected==[404,404,400])
    before_count=sql('SELECT count(*) FROM inventory.purchase_orders')
    check('batch failure rolls back every line',batch({**batch_input,'lines':[batch_input['lines'][0],{'itemId':9007199254740991,'quantity':1}]})[0]==404 and
     sql('SELECT count(*) FROM inventory.purchase_orders')==before_count)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     batches=list(pool.map(batch,[batch_input,{**batch_input,'lines':list(reversed(batch_input['lines']))}]))
    check('concurrent batch retries produce one immutable result',batches[0]==batches[1] and batches[0][0]==200 and
     len(batches[0][1]['lines'])==2 and int(sql('SELECT count(*) FROM inventory.purchase_orders'))==int(before_count)+2)
    check('changed batch intent conflicts',batch({**batch_input,'lines':[batch_input['lines'][0]]})[0]==409)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/purchase-batches-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع','خبز بر','صنف دفعة ثان']),text=True,timeout=110,check=True)
    check('merchant recovers multi-line purchase after lost response',True)
    check('enable branch for shipment receiving',call(url,branch_path,'PUT',{**branch,'revision':'2'},token(a[1]))[0]==200)
    shipment_path=item_path+'/stock/shipments'
    stock_before=get(item_path+'/stock',a[1])[1]
    branch_before=get(locations,a[1])[1]['branches'][0]['availableQty']
    stock_id=stock_before['stockId']
    dispatch={'requestId':str(uuid.uuid4()),'action':'dispatch','stockId':stock_id,'branchId':branch_id,'quantity':2,'reference':'shipment-api'}
    def shipment(body,who=a):return call(url,shipment_path,'POST',body,token(who[1]))
    status,shipped=shipment(dispatch)
    check('dispatch removes central stock without making it available at the branch',status==200 and
     get(item_path+'/stock',a[1])[1]['availableQty']==stock_before['availableQty']-2 and get(locations,a[1])[1]['branches'][0]['availableQty']==branch_before and
     shipment(dispatch)==(status,shipped) and shipment(dispatch,b)[0]==404)
    expiry_path=shipment_path+'/'+shipped['id']+'/expiry-review'
    check('shipment expiry review is owner scoped and does not invent untracked lots',
     get(expiry_path,a[1])==(200,{'shipmentId':shipped['id'],'lots':[],'next':None}) and
     get(expiry_path,b[1])[0]==404 and call(url,expiry_path)[0]==401)
    arrival={'requestId':str(uuid.uuid4()),'action':'receive','shipmentId':shipped['id'],'quantity':1,'reference':'arrival-api'}
    status,arrived=shipment(arrival)
    check('partial arrival and replay preserve transit quantity',status==200 and arrived['received']==1 and
     shipment(arrival)==(status,arrived) and shipment({**arrival,'quantity':2})[0]==409)
    lost={'requestId':str(uuid.uuid4()),'action':'loss','shipmentId':shipped['id'],'quantity':1,'reference':'فرق مثبت'}
    check('loss closes the remaining shipment without adding stock',shipment(lost)[1]['lost']==1 and
     shipment({**lost,'requestId':str(uuid.uuid4())})[0]==409)
    _,second_shipment=shipment({**dispatch,'requestId':str(uuid.uuid4()),'quantity':1,'reference':'shipment-race'})
    race={'requestId':str(uuid.uuid4()),'action':'receive','shipmentId':second_shipment['id'],'quantity':1,'reference':'race-arrival'}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     outcomes=list(pool.map(shipment,[race,{**race,'requestId':str(uuid.uuid4()),'action':'loss','reference':'race-loss'}]))
    check('concurrent shipment resolution cannot exceed dispatched stock',sorted(x[0] for x in outcomes)==[200,409])
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/stock-shipments-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع',item_id,branch_name]),text=True,timeout=90,check=True)
    before_branch=get(locations,a[1])[1]['branches'][0]['availableQty']
    before_central=get(item_path+'/stock',a[1])[1]['availableQty']
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/purchase-orders-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع',item_id,'خبز بر',branch_name]),text=True,timeout=110,check=True)
    check('purchase lot can be received directly at the enabled branch',get(locations,a[1])[1]['branches'][0]['availableQty']==before_branch+1 and
     get(item_path+'/stock',a[1])[1]['availableQty']==before_central)
    sql(f'UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={f_store_id}')
    check('revoked grant cannot read location balance or replay previous receipt',get(locations,a[1])[0]==404 and transfer(replay)[0]==404)
    return
   if mode=='customer-order-action-recovery':
    stage='Customer order action recovery'
    sys.path.insert(0,str(JOURNEYS/'delivery'))
    from customer_order_action_recovery import verify
    verify(url,b,c,f_store_id,f_item['id'],call,sql,check,token,credit_fixture,JOURNEYS)
    return
   if mode in ('order-readback','support','favorites','order-history-browser'):
    stage='focused order readback/history setup'
    st,extra_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':'a0000000-0000-4000-8000-000000000007','title':'ماء','unit':'زجاجة','priceMinor':25,'currency':'YER','stockQty':10,'available':True},token(a[1]))
    check('second offer available for distinct order lines',st==200)
    original=[]
    for i,buyer in enumerate((b,b,c),1):
     payload={'requestId':f'e0000000-0000-4000-8000-{i:012d}','storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':extra_item['id'],'quantity':i},{'itemId':f_item['id'],'quantity':1}]}
     status,order=call(url,'/orders','POST',payload,token(buyer[1]))
     check(f'Customer creates scoped test order {i}',status==200 and order['status']=='pending')
     original.append(order)
    if mode=='support':
     stage='order support authorization and recovery'
     order_id=original[0]['id']
     item_path=f'/operator/orders/{order_id}/items'
     snapshot=get(item_path,c[1])
     check('Operator reads exact purchased line snapshots',snapshot[0]==200 and snapshot[1]['orderId']==order_id and
      snapshot[1]['items']==original[0]['items'] and len(snapshot[1]['items'])==2)
     check('Order item read denies other roles and missing orders',get(item_path,b[1])[0]==403 and
      call(url,item_path)[0]==401 and get('/operator/orders/9007199254740991/items',c[1])[0]==404 and
      get(item_path+'?extra=1',c[1])[0]==400)
     base='/me/support/cases'
     op='/operator/support/cases'
     payload={'orderId':order_id,'requestId':'f0830000-0000-4000-8000-000000000001','subject':'مشكلة الاختبار','body':'وصف المشكلة'}
     create=lambda value:call(url,base,'POST',value,token(b[1]))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      results=list(pool.map(create,[payload,payload]))
     check('concurrent identical support creation returns one case',results[0]==results[1] and results[0][0]==200 and sql('SELECT count(*) FROM support.cases')=='1')
     case_id=results[0][1]['id']; path=base+'/'+str(case_id); op_path=op+'/'+str(case_id)
     scoped=op+'?orderId='+str(order_id)
     check('Operator order support is exact and authorized',get(scoped,c[1])[1]['items'][0]['id']==case_id and
      get(op+'?orderId='+str(original[2]['id']),c[1])[1]['items']==[] and get(scoped,b[1])[0]==403 and
      get(op+'?orderId=0',c[1])[0]==400 and get(op+'?orderId=1&orderId=2',c[1])[0]==400)
     check('conflicting create and foreign order are denied',create({**payload,'body':'تغيير'})[0]==409 and
      create({**payload,'orderId':original[2]['id'],'requestId':'f0830000-0000-4000-8000-000000000002'})[0]==404)
     check('case privacy and Operator authorization',get(path,c[1])[0]==404 and get(op_path,b[1])[0]==403 and
      get(path,a[1])[0]==404 and call(url,path)[0]==401 and get(op_path,c[1])[0]==200)
     reply={'requestId':'f0830000-0000-4000-8000-000000000003','body':'رد المشغل'}
     send=lambda value:call(url,op_path+'/replies','POST',value,token(c[1]))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      replies=list(pool.map(send,[reply,reply]))
     check('concurrent replies are idempotent and visible to Customer',replies[0]==replies[1] and replies[0][0]==200 and
      [m['role'] for m in get(path,b[1])[1]['items']]==['operator','customer'])
     check('conflicting reply and malformed input rejected',send({**reply,'body':'تغيير'})[0]==409 and
      send({**reply,'body':'سطر\nآخر'})[0]==400 and get(path+'?before=0',b[1])[0]==400)
     for n in range(51):
      result=call(url,path+'/replies','POST',{'requestId':f'f0830000-0000-4000-8000-{n+10:012d}','body':f'رد {n}'},token(b[1]))
      assert result[0]==200
     first=get(path,b[1])[1]
     second=get(path+'?before='+str(first['items'][-1]['id']),b[1])[1]
     check('case messages have bounded exclusive pages',first['more'] and len(first['items'])==50 and not second['more'] and len(second['items'])==3 and second['items'][0]['id']<first['items'][-1]['id'])
     notes=op_path+'/notes'
     note={'requestId':'f0860000-0000-4000-8000-000000000001','body':'ملاحظة خاصة'}
     add=lambda value:call(url,notes,'POST',value,token(c[1]))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      notes_result=list(pool.map(add,[note,note]))
     check('internal notes are idempotent and private to active Operators',notes_result[0]==notes_result[1] and notes_result[0][0]==200 and
      get(notes,b[1])[0]==403 and call(url,notes,'POST',note,token(b[1]))[0]==403 and
      get(path,b[1])[1]['items'][0]['body']!='ملاحظة خاصة' and 'ملاحظة خاصة' not in json.dumps(get(path,b[1])[1],ensure_ascii=False))
     check('internal note conflicts and unknown cases are denied',add({**note,'body':'تغيير'})[0]==409 and
      get(op+'/9007199254740991/notes',c[1])[0]==404)
     for n in range(51):
      assert add({'requestId':f'f0860000-0000-4000-8000-{n+10:012d}','body':f'ملاحظة {n}'})[0]==200
     first_notes=get(notes,c[1])[1]
     older_notes=get(notes+'?before='+str(first_notes['items'][-1]['id']),c[1])[1]
     check('internal notes paginate with an exclusive cursor',first_notes['more'] and len(first_notes['items'])==50 and
      len(older_notes['items'])==2 and not older_notes['more'])
     sql("UPDATE operators.operators SET state='suspended' WHERE person_id=3")
     check('suspended Operator cannot read or write notes',get(notes,c[1])[0]==403 and add(note)[0]==403)
     check('suspended Operator cannot read or write',get(op_path,c[1])[0]==403 and send(reply)[0]==403 and call(url,op_path+'/resolve','POST',{'explanation':'تم توضيح الطلب'},token(c[1]))[0]==403)
     sql("UPDATE operators.operators SET state='active' WHERE person_id=3")
     escalation=op_path+'/escalation'
     intent={'requestId':'f0910000-0000-4000-8000-000000000001','reason':'تحتاج مراجعة إضافية'}
     escalate=lambda data:call(url,escalation,'POST',data,token(c[1]))
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      escalated=list(pool.map(escalate,[intent,intent]))
     check('escalation is private, attributable and idempotent',escalated[0]==escalated[1] and escalated[0][0]==200 and
      escalated[0][1]['actorId']==3 and get(escalation,c[1])==escalated[0] and get(escalation,b[1])[0]==403 and
      call(url,escalation,'POST',intent,token(b[1]))[0]==403 and 'تحتاج مراجعة إضافية' not in json.dumps(get(path,b[1])[1],ensure_ascii=False))
     check('escalated queue and conflicting escalation are scoped',
      [n['id'] for n in get(op+'?state=escalated',c[1])[1]['items']]==[case_id] and
      escalate({**intent,'reason':'تغيير'})[0]==409)
     resolve=lambda note:call(url,op_path+'/resolve','POST',{'explanation':note},token(c[1]))
     check('resolution requires a valid public explanation',call(url,op_path+'/resolve','POST',None,token(c[1]))[0]==400 and
      resolve('سطر\nآخر')[0]==400 and resolve(' ')[0]==400)
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      outcomes=list(pool.map(resolve,['تم توضيح الطلب','تمت المراجعة']))
     check('competing resolutions record exactly one explanation',sorted(x[0] for x in outcomes)==[200,409])
     resolved=next(x for x in outcomes if x[0]==200)
     resolution_text=resolved[1]['resolution']
     check('resolution is idempotent and does not mutate the order',resolved[1]['state']=='resolved' and
      resolve(resolution_text)==resolved and get(path,b[1])[1]['case']['resolution']==resolution_text and get('/orders/'+str(order_id),b[1])[1]==original[0])
     check('resolution removes escalation from active queue and preserves replay',
      get(op+'?state=escalated',c[1])[1]['items']==[] and escalate(intent)==escalated[0])
     check('resolved cases retain private notes but reject new notes',get(notes,c[1])[0]==200 and add(note)==notes_result[0] and
      add({**note,'requestId':'f0860000-0000-4000-8000-000000000099'})[0]==409)
     check('resolved cases reject new replies and preserve replay',send(reply)==replies[0] and
      send({**reply,'requestId':'f0830000-0000-4000-8000-000000000099'})[0]==409 and
      create(payload)[1]['state']=='resolved')
     check('support lists remain scoped',len(get(base,b[1])[1]['items'])==1 and get(base,c[1])[1]['items']==[] and
      len(get(op,c[1])[1]['items'])==1)
     notifications='/me/support/notifications'
     alerts=get(notifications,b[1])[1]
     check('only public operator events notify the owning Customer once',len(alerts['items'])==2 and
      [n['kind'] for n in alerts['items']]==['resolved','reply'] and all(n['caseId']==case_id for n in alerts['items']) and
      get(notifications,c[1])[1]['items']==[] and get(notifications,a[1])[1]['items']==[])
     alert=alerts['items'][0]['id']
     mark=lambda who:call(url,notifications+'/'+str(alert)+'/read','POST',None,token(who))
     check('notification reads are private and idempotent',mark(c[1])[0]==404 and mark(b[1])[0]==200 and
      mark(b[1])[0]==200 and len(get(notifications,b[1])[1]['items'])==1 and get(notifications+'?before=0',b[1])[0]==400)
     history='/me/support/notification-history'
     history_items=get(history,b[1])[1]['items']
     check('notification history retains read state and stays private',len(history_items)==2 and
      history_items[0]['id']==alert and history_items[0]['read'] and not history_items[1]['read'] and
      get(history,c[1])[1]['items']==[] and get(history+'?before=0',b[1])[0]==400)
     second=create({**payload,'requestId':'f0830000-0000-4000-8000-000000000091','subject':'حالة ثانية'})
     third=create({**payload,'requestId':'f0830000-0000-4000-8000-000000000092','subject':'حالة ثالثة'})
     second_id,third_id=second[1]['id'],third[1]['id']
     reply_second=call(url,op+'/'+str(second_id)+'/replies','POST',{'requestId':'f0830000-0000-4000-8000-000000000093','body':'رد حديث'},token(c[1]))
     activity=get(op,c[1])[1]['items']
     check('older cases with new replies return to the top of the inbox',reply_second[0]==200 and
      [x['id'] for x in activity][:2]==[second_id,third_id] and activity[0]['latestMessageId']==reply_second[1]['id'])
     check('activity cursor excludes its boundary and preserves customer scope',
      all(x['latestMessageId']<activity[0]['latestMessageId'] for x in get(op+'?before='+str(activity[0]['latestMessageId']),c[1])[1]['items']) and
      get(base,a[1])[1]['items']==[])
     sql(f"UPDATE support.cases SET state='resolved',resolved_by=3,resolved_at=now() WHERE id={third_id}")
     legacy=get(base+'/'+str(third_id),b[1])[1]['case']
     check('legacy resolutions remain unknown and cannot be rewritten',legacy['resolution'] is None and
      call(url,op+'/'+str(third_id)+'/resolve','POST',{'explanation':'سبب جديد'},token(c[1]))[0]==409)
     open_queue=get(op+'?state=open',c[1])[1]['items']
     resolved_queue=get(op+'?state=resolved',c[1])[1]['items']
     check('Operator queue filters by current state and denies invalid or unauthorized requests',
      [n['id'] for n in open_queue]==[second_id] and {n['id'] for n in resolved_queue}=={case_id,third_id} and
      get(op+'?state=invalid',c[1])[0]==400 and get(op+'?state=open&state=resolved',c[1])[0]==400 and get(op+'?state=open',b[1])[0]==403)
     filtered=get(op+'?state=resolved&before='+str(resolved_queue[0]['latestMessageId']),c[1])[1]['items']
     check('filtered queue uses exclusive activity cursor',len(filtered)==1 and filtered[0]['latestMessageId']<resolved_queue[0]['latestMessageId'])
     sql(f"""SELECT count(support.reply(l.provider_subject,true,{second_id},gen_random_uuid(),'رد اختبار'))
       FROM identity.identity_links l CROSS JOIN generate_series(1,51) WHERE l.person_id=3""")
     newest=get(notifications,b[1])[1]
     older=get(notifications+'?before='+str(newest['items'][-1]['id']),b[1])[1]
     hist_new=get(history,b[1])[1]
     hist_old=get(history+'?before='+str(hist_new['items'][-1]['id']),b[1])[1]
     check('notification history pages retain read entries with exclusive cursors',hist_new['more'] and
      len(hist_new['items'])==50 and not hist_old['more'] and any(n['read'] for n in hist_old['items']) and
      all(n['id']<hist_new['items'][-1]['id'] for n in hist_old['items']))
     check('notification pages are bounded and exclusive',newest['more'] and len(newest['items'])==50 and
      not older['more'] and all(n['id']<newest['items'][-1]['id'] for n in older['items']))
     if os.environ.get('BTHWANI_BROWSER')=='1':
      switched_customer=register(4)
      sql(f"INSERT INTO identity.people VALUES(4); INSERT INTO identity.identity_links VALUES ('{switched_customer[0]}',4)")
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/live-browser.cjs','--fixture'],
       input=json.dumps([url,b[2:],c[2:],original[1]['id'],switched_customer[2:]]),text=True,timeout=160,check=True)
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/order-monitor-browser.cjs'],
       input=json.dumps([url,c[2:],original[0]['id'],f_store_id]),text=True,timeout=90,check=True)
     return
    if mode=='order-history-browser':
     stage='focused Customer order history'
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/merchant-activity-browser.cjs','--fixture'],
      input=json.dumps([url,*a[2:],'متجر سريع',f_store_id]),text=True,timeout=80,check=True)
     check('Merchant performance browser reads only the selected Store, switches period and refreshes',True)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/customer-order-search-browser.cjs','--fixture'],
      input=json.dumps([url,*b[2:]]),text=True,timeout=80,check=True)
     check('Customer order page search preserves its authorized history',True)
     past=original[1]
     status,cancelled=call(url,f"/orders/{past['id']}/cancel",'POST',{'revision':past['revision']},token(b[1]))
     check('Customer has a current and a cancelled order',status==200 and cancelled['status']=='cancelled')
     active_id,old_id,foreign_id=[o['id'] for o in original]
     def append_history(start,end):
      # Paid-looking historical snapshots in the disposable test DB only.
      sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
        SELECT n,gen_random_uuid(),2,{f_store_id},'completed','YER',250,'pickup'
        FROM generate_series({start},{end}) n;
        INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
        SELECT o.id,i.id,i.stock_id,i.stock_id,'صنف سجل تجريبي','رغيف',250,1,250
        FROM commerce.orders o CROSS JOIN catalog.store_items i WHERE o.id BETWEEN {start} AND {end} AND i.id={f_item['id']};""")
     append_history(8100,8123)
     route='/orders/page'
     ids=lambda data:[o['id'] for o in data['items']]
     first=get(route+'?state=past',b[1])[1]
     check('first history page only has the newest 20 owned past orders',first['more'] and ids(first)==list(range(8123,8103,-1)))
     append_history(8124,8124)
     second=get(route+'?state=past&before=8104',b[1])[1]
     check('a newer order does not move an existing history boundary',not second['more'] and ids(second)==[8103,8102,8101,8100,old_id])
     check('active filter is applied on the server and does not mix customer identities',ids(get(route+'?state=active',b[1])[1])==[active_id] and ids(get(route+'?state=active',c[1])[1])==[foreign_id])
     check('a foreign or nonexistent cutoff discloses only caller results',get(route+f'?state=all&before={foreign_id}',b[1])==(200,{'items':[old for old in get('/orders',b[1])[1] if old['id']==old_id]+[original[0]],'more':False}))
     check('cursor errors are rejected rather than showing a false empty page',
       get(route+'?state=past&before=01',b[1])[0]==400 and get(route+'?state=all&before=',b[1])[0]==400 and get(route+'?state=unknown',b[1])[0]==400 and
       get(route+'?state=all&state=past',b[1])[0]==400 and get(route+f'?state=all&before={active_id}',b[1])==(200,{'items':[],'more':False}))
     stage='order conversation authorization and replay'
     customer_messages=f'/orders/{active_id}/conversation/messages'
     store_messages=f'/stores/{f_store_id}/orders/{active_id}/messages'
     message={'requestId':'f0800000-0000-4000-8000-000000000001','body':'رسالة اختبار العميل'}
     send=lambda path,who,body=message:call(url,path,'POST',body,token(who[1]))
     check('conversation begins empty and is scoped to its current participants',
       get(customer_messages,b[1])==(200,{'items':[],'more':False}) and get(store_messages,a[1])==(200,{'items':[],'more':False}) and
       get(customer_messages,c[1])[0]==404 and get(store_messages,b[1])[0]==404 and call(url,customer_messages)[0]==401)
     with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
      repeated=list(pool.map(lambda _:send(customer_messages,b),range(2)))
     check('concurrent identical messages produce one immutable record',
       repeated[0]==repeated[1] and repeated[0][0]==200 and sql(f'SELECT count(*) FROM commerce.order_messages WHERE order_id={active_id}')=='1')
     check('conflicting reuse, malformed text and closed orders are refused',
       send(customer_messages,b,{**message,'body':'تغيير'})[0]==409 and
       send(customer_messages,b,{**message,'body':'سطر\nآخر'})[0]==400 and
       send(f'/orders/{old_id}/conversation/messages',b)[0]==409)
     reply={**message,'requestId':'f0800000-0000-4000-8000-000000000002','body':'رد اختبار التاجر'}
     check('Merchant reply is visible to the Customer in reverse order',
       send(store_messages,a,reply)[0]==200 and [m['role'] for m in get(customer_messages,b[1])[1]['items']]==['merchant','customer'])
     inbox='/me/order-message-notifications'
     store_inbox=f'/stores/{f_store_id}/order-message-notifications'
     incoming=get(customer_messages,b[1])[1]['items']
     mark=lambda path,who,through:call(url,path,'POST',{'throughId':through},token(who[1]))
     read_path=f'/orders/{active_id}/conversation/read'
     check('unread notifications are isolated by role and current Store grant',
       get(inbox,b[1])[1]['items'][0]['count']==1 and get(store_inbox,a[1])[1]['items'][0]['count']==1 and
       get(store_inbox,b[1])[0]==404 and get(inbox,c[1])[1]['items']==[])
     check('read positions are monotonic and cannot target another order',
       mark(read_path,b,incoming[0]['id'])[0]==200 and mark(read_path,b,incoming[1]['id'])[0]==200 and
       get(inbox,b[1])[1]['items']==[] and mark(f'/orders/{old_id}/conversation/read',b,incoming[0]['id'])[0]==404)
     history='/me/order-message-history'
     store_history=f'/stores/{f_store_id}/order-message-history'
     check('notification history records read state without message bodies',
       get(history,b[1])[1]['items'][0]=={'id':incoming[0]['id'],'orderId':active_id,'sentAt':incoming[0]['sentAt'],'read':True} and
       get(store_history,a[1])[1]['items'][0]['read'] is False and get(history,c[1])[1]['items']==[])
     sql(f'UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={f_store_id}')
     check('revoked Merchant cannot read, replay, or see notifications',
       get(store_messages,a[1])[0]==404 and send(store_messages,a,reply)[0]==404 and get(store_inbox,a[1])[0]==404 and get(store_history,a[1])[0]==404 and
       mark(f'/stores/{f_store_id}/orders/{active_id}/messages/read',a,incoming[0]['id'])[0]==404)
     sql(f'UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={f_store_id}')
     with sp.Popen(['docker','exec','-i',db,'psql','-XqAt','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],
                   stdin=sp.PIPE,stdout=sp.PIPE,text=True) as revoke:
      revoke.stdin.write(f"BEGIN; UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={f_store_id}; SELECT pg_backend_pid();\n")
      revoke.stdin.flush()
      check('revocation acquired its transaction lock',bool(select.select([revoke.stdout],[],[],5)[0]))
      holder=int(revoke.stdout.readline().strip())
      with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
       pending=pool.submit(send,store_messages,a,{**reply,'requestId':'f0800000-0000-4000-8000-000000000003'})
       try:
        deadline=time.monotonic()+4
        while not pending.done() and time.monotonic()<deadline:
         if sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE {holder}=ANY(pg_blocking_pids(pid)))")=='t':break
        else: raise AssertionError('message did not wait for grant revocation')
       finally:revoke.communicate('COMMIT;\n',timeout=5)
       check('committed revocation denies an in-flight message',revoke.returncode==0 and pending.result()[0]==404)
     sql(f'UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={f_store_id}')
     other_messages=f'/orders/{foreign_id}/conversation/messages'
     for n in range(51):
      status,_=send(other_messages,c,{'requestId':f'f0800000-0000-4000-8000-{n+100:012d}','body':f'رسالة الصفحة {n}'})
      assert status==200
     first=get(other_messages,c[1])[1]
     second=get(other_messages+f"?before={first['items'][-1]['id']}",c[1])[1]
     check('message history pages are bounded, exclusive and owner-scoped',
       first['more'] and len(first['items'])==50 and not second['more'] and len(second['items'])==1 and
       second['items'][0]['id']<first['items'][-1]['id'] and get(other_messages,b[1])[0]==404 and
       get(other_messages+'?before=0',c[1])[0]==400)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','order-history-with-conversation'],input=json.dumps([url,b[2:],c[2:],a[2:],[active_id,8124,foreign_id,old_id],'متجر سريع']),text=True,timeout=130,check=True)
     check('browser messages persist once per actor after a lost reply',
       sql(f"SELECT count(*) FROM commerce.order_messages WHERE order_id={active_id}")=='4')
     check('messages acknowledged in both apps no longer appear as unread',
       get(inbox,b[1])[1]['items']==[] and all(x['orderId']!=active_id for x in get(store_inbox,a[1])[1]['items']))
     check('authenticated order history filters and recovers without side effects',True)
     merchant_route=f'/stores/{f_store_id}/orders/page'
     check('Merchant only sees orders for an owned Store and a current scoped grant',
      get(merchant_route+'?state=all',b[1])[0]==404 and get(merchant_route+'?state=all',c[1])[0]==404)
     first=get(merchant_route+'?state=past',a[1])[1]
     check('Merchant receives 20 historical order projections, newest first',
      first['more'] and ids(first)==list(range(8124,8104,-1)) and len(first['items'][0]['items'])==1)
     check('Merchant exclusive cutoff and status filter apply before projecting orders',
      ids(get(merchant_route+'?state=past&before=8105',a[1])[1])==[8104,8103,8102,8101,8100,old_id] and
      ids(get(merchant_route+'?state=active',a[1])[1])==[foreign_id,active_id])
     check('Merchant rejects malformed cursors and distinguishes an empty page',
      get(merchant_route+'?state=past&before=01',a[1])[0]==400 and
      get(merchant_route+'?state=all&state=past',a[1])[0]==400 and
      get(merchant_route+f'?state=active&before={active_id}',a[1])==(200,{'items':[],'more':False}))
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','merchant-order-pages'],
      input=json.dumps([url,b[2:],c[2:],a[2:],{'storeId':f_store_id,'newest':8124,'older':8104,'active':active_id},'متجر سريع']),text=True,timeout=90,check=True)
     check('authenticated Merchant pages recover from an unavailable read',True)
     sql(f"""INSERT INTO commerce.order_messages(order_id,sender_id,sender_role,request_id,body)
       SELECT o.id,1,'merchant',gen_random_uuid(),'رسالة تاريخية تجريبية'
       FROM commerce.orders o WHERE o.id BETWEEN 8100 AND 8124 AND o.store_id={f_store_id}""")
     first_inbox=get(inbox,b[1])[1]
     second_inbox=get(inbox+f"?before={first_inbox['items'][-1]['latestId']}",b[1])[1]
     check('unread inbox pages are bounded and exclusive across orders',
       first_inbox['more'] and len(first_inbox['items'])==20 and not second_inbox['more'] and len(second_inbox['items'])==5 and
       second_inbox['items'][0]['latestId']<first_inbox['items'][-1]['latestId'] and get(inbox,c[1])[1]['items']==[])
     first_history=get(history,b[1])[1]
     next_history=get(history+f"?before={first_history['items'][-1]['id']}",b[1])[1]
     check('notification history pages retain read state without crossing accounts',
       first_history['more'] and len(first_history['items'])==20 and not next_history['more'] and
       all(x['id']<first_history['items'][-1]['id'] for x in next_history['items']) and
       get(history,c[1])[1]['items']==[] and get(store_history,b[1])[0]==404)
     return
    sql('CREATE EXTENSION pg_stat_statements')
    def order_stat(prefix):
     return int(sql(f"SELECT coalesce(sum(calls),0) FROM pg_stat_statements WHERE userid=(SELECT oid FROM pg_roles WHERE rolname='scope_runtime') AND query LIKE '%commerce.{prefix}_order%'"))
    def scoped_read(path,buyer,prefix,expected):
     before=order_stat(prefix)
     status,actual=get(path,buyer[1])
     check(f'{path} returns the exact owned snapshot',status==200 and actual==expected)
     trips=order_stat(prefix)-before
     check(f'{path} uses one scoped order read (observed {trips})',trips==1)
    scoped_read('/orders',b,'customer',original[:2])
    scoped_read(f"/orders/{original[0]['id']}",b,'customer',original[0])
    scoped_read('/orders',c,'customer',original[2:])
    before=order_stat('customer')
    status,page=get('/orders/page?state=active',b[1])
    check('paged Customer status and order lines use one scoped statement',
     status==200 and page=={'items':list(reversed(original[:2])),'more':False} and order_stat('customer')-before==1)
    merchant_orders=[{k:v for k,v in row.items() if k!='paymentStatus'} for row in original]
    scoped_read(f'/stores/{f_store_id}/orders',a,'store',merchant_orders)
    store_route=f'/stores/{f_store_id}/orders/page'
    before=order_stat('store')
    status,page=get(store_route+'?state=active',a[1])
    check('paged Merchant orders retain exact owned lines in one projection',
     status==200 and page=={'items':list(reversed(merchant_orders)),'more':False} and order_stat('store')-before==1)
    check('Customer cannot read another account order or Merchant order list',
          get(f"/orders/{original[2]['id']}",b[1])[0]==404 and get(f'/stores/{f_store_id}/orders',b[1])[0]==404)
    return
   if mode=='customer-order-history-search':
    stage='Customer order history search'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('customer-order-history-search requires BTHWANI_BROWSER=1')
    from urllib.parse import urlencode
    st,second_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':'a0000000-0000-4000-8000-000000000009','title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER','stockQty':10,'available':True},token(a[1]))
    check('A second catalogue item is available for multi-line history search',st==200)
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
     SELECT n,gen_random_uuid(),CASE WHEN n=9425 THEN 1 ELSE 2 END,{f_store_id},'pending','YER',CASE WHEN n=9400 THEN 500 ELSE 250 END,'pickup'
     FROM generate_series(9400,9425) n;
     INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
     SELECT o.id,i.id,i.stock_id,i.stock_id,CASE WHEN o.id=9400 THEN 'أَرُز أبيض'
      WHEN o.id=9401 THEN 'خبز بُرّ' WHEN o.id=9425 THEN 'أرز أبيض سري' ELSE 'صنف معتاد' END,
      'قطعة',250,1,250 FROM commerce.orders o CROSS JOIN catalog.store_items i
     WHERE o.id BETWEEN 9400 AND 9425 AND i.id={f_item['id']};
     INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
     SELECT 9400,i.id,i.stock_id,i.stock_id,'خبز بُرّ','رغيف',250,1,250 FROM catalog.store_items i WHERE i.id={second_item['id']};""")
    city=sql(f"SELECT geography.create_city('{c[0]}','YE','مدينة تصفية الطلبات')")
    area=sql(f"SELECT geography.create_service_area('{c[0]}',{city},'منطقة تصفية الطلبات')")
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
      handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
      SELECT n,gen_random_uuid(),CASE WHEN n=9391 THEN 1 ELSE 2 END,{f_store_id},
       CASE WHEN n=9392 THEN 'completed' ELSE 'pending' END,'YER',250,'delivery',
       {area},'مدينة تصفية الطلبات','منطقة تصفية الطلبات','عنوان تجريبي','مستلم تجريبي','bthwani'
      FROM generate_series(9390,9392) n;
      INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
      SELECT o.id,i.id,i.stock_id,i.stock_id,'طلب توصيل اختباري','قطعة',250,1,250 FROM commerce.orders o
      CROSS JOIN catalog.store_items i WHERE o.id BETWEEN 9390 AND 9392 AND i.id={f_item['id']};""")
    try:
     route='/orders/page'
     def search(text,**params):
      return get(route+'?'+urlencode({'state':'all','search':text,**params}),b[1])
     ids=lambda result:[o['id'] for o in result[1]['items']]
     check('Arabic variants and digits find the owned order beyond the first page',
      ids(search('ارز ابيض'))==[9400] and ids(search('٩٤٠٠'))==[9400] and ids(search('ارز خبز'))==[9400] and
      9400 not in ids(get(route+'?state=all',b[1])))
     check('Search respects state, store identity and private customer ownership',
      ids(search('ارز ابيض',state='past'))==[] and len(ids(search(str(f_store_id))))==20 and
      ids(search('سري'))==[] and ids(get(route+'?state=all&search=%D8%B3%D8%B1%D9%8A',a[1]))==[9425])
     first=search('صنف معتاد'); second=search('صنف معتاد',before=ids(first)[-1])
     check('Search paginates newest first with an exclusive cursor',
      first[0]==second[0]==200 and first[1]['more'] and not second[1]['more'] and
      ids(first)==list(range(9424,9404,-1)) and ids(second)==[9404,9403,9402])
     check('Handover filters combine with state and search before pagination and enforce ownership',
      ids(get(route+'?state=all&handover=delivery',b[1]))==[9392,9390] and
      ids(get(route+'?state=active&handover=delivery',b[1]))==[9390] and
      ids(get(route+'?state=past&handover=delivery',b[1]))==[9392] and
      ids(search('توصيل',handover='delivery'))==[9392,9390] and
      ids(search('توصيل',handover='pickup'))==[] and
      ids(get(route+'?state=all&handover=delivery',a[1]))==[9391] and
      ids(get(route+'?state=all&handover=pickup',b[1]))==ids(get(route+'?state=all',b[1])))
     check('Handover filters reject invalid and duplicate values',
      get(route+'?state=all&handover=',b[1])[0]==400 and
      get(route+'?state=all&handover=delivery&handover=pickup',b[1])[0]==400 and
      get(route+'?state=all&handover=unknown',b[1])[0]==400)
     check('Search rejects duplicates, excess words, controls and anonymous callers',
      get(route+'?state=all&search=one&search=two',b[1])[0]==400 and search('a'*81)[0]==400 and
      search('1 2 3 4 5 6 7 8 9')[0]==400 and search('a\nb')[0]==400 and call(url,route+'?state=all')[0]==401)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'customer-order-history-search/browser.cjs'],
      input=json.dumps([url,*b[2:]]),text=True,timeout=100,check=True)
     check('Customer browser searches across pages and recovers unavailable reads',True)
     if os.environ.get('BTHWANI_POSTMAN'):
      run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/customer-order-history-search',
       P/'contracts/http/openapi.json',{'baseUrl':url,'tokenCustomer':b[1]},check)
    finally:
     sql('DELETE FROM commerce.order_items WHERE order_id BETWEEN 9390 AND 9392 OR order_id BETWEEN 9400 AND 9425; DELETE FROM commerce.orders WHERE id BETWEEN 9390 AND 9392 OR id BETWEEN 9400 AND 9425')
    return
   if mode=='operator-expired-offer-attention':
    stage='Operator expired offer attention'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('operator-expired-offer-attention requires BTHWANI_BROWSER=1')
    city=sql(f"SELECT geography.create_city('{c[0]}','YE','مدينة متابعة العروض')")
    area=sql(f"SELECT geography.create_service_area('{c[0]}',{city},'منطقة متابعة العروض')")
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
     handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source,created_at)
     SELECT n,gen_random_uuid(),2,{f_store_id},CASE WHEN n=9291 THEN 'pending' ELSE 'ready' END,'YER',250,
     'delivery',{area},'مدينة متابعة العروض','منطقة متابعة العروض','عنوان تجريبي','مستلم تجريبي','bthwani',
     CASE WHEN n=9290 THEN '2020-01-01T00:00:00Z'::timestamptz
      WHEN n IN (9291,9292) THEN '2019-01-01T00:00:00Z'::timestamptz
      ELSE '2025-01-01T00:00:00Z'::timestamptz+n*interval '1 second' END
     FROM (SELECT 9290 AS n UNION ALL SELECT 9291 UNION ALL SELECT 9292 UNION ALL SELECT generate_series(9300,9324)) x;
     INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
     SELECT id,'offered',CASE WHEN id=9292 THEN now()+interval '1 hour' ELSE now()-interval '1 hour' END
     FROM commerce.orders WHERE id BETWEEN 9290 AND 9324;""")
    try:
     path='/operator/orders/expired-offer-attention'
     status,attention=get(path,c[1])
     monitor_status,monitor=get('/operator/orders/monitor?status=ready&stage=expired',c[1])
     check('Operator attention finds oldest ready expired offers beyond the monitor page',
      status==monitor_status==200 and attention['more'] and len(attention['items'])==5 and
      attention['items'][0]['id']==9290 and all(x['id'] not in (9291,9292) for x in attention['items']) and
      all(x['id']!=9290 for x in monitor['items']))
     check('Expired offer attention rejects anonymous, Customer, Merchant and unexpected filters',
      call(url,path)[0]==401 and get(path,b[1])[0]==403 and get(path,a[1])[0]==403 and
      get(path+'?storeId=1',c[1])[0]==400)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator-expired-offer-attention/browser.cjs'],
      input=json.dumps([url,*c[2:]]),text=True,timeout=100,check=True)
     check('Operator opens exact and filtered dispatch views and recovers failed and stale reads',True)
     if os.environ.get('BTHWANI_POSTMAN'):
      run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/operator-expired-offer-attention',
       P/'contracts/http/openapi.json',{'baseUrl':url,'tokenOperator':c[1],'tokenCustomer':b[1]},check)
    finally:
     sql('DELETE FROM fulfillment.pickup_locations WHERE order_id BETWEEN 9290 AND 9324; DELETE FROM fulfillment.deliveries WHERE order_id BETWEEN 9290 AND 9324; DELETE FROM commerce.orders WHERE id BETWEEN 9290 AND 9324')
    return
   if mode=='shopping-attention':
    stage='Operator shopping attention'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('shopping-attention requires BTHWANI_BROWSER=1')
    from types import SimpleNamespace
    from harness import SyntheticIdentity
    actors=[SyntheticIdentity(*register(i)) for i in range(301,307)]
    def shopping_check(name,condition):
     fixture.checks+=1
     check(name,condition)
    fixture=SimpleNamespace(url=url,worktree=ROOT,stage=stage,sql=sql,check=shopping_check,checks=0,
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/'shopping-groups/verify.py'))['verify'](fixture,*actors)
    return
   if mode=='merchant-order-attention':
    stage='Merchant Store order attention'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('merchant-order-attention requires BTHWANI_BROWSER=1')
    status,actionable=call(url,'/orders','POST',{'requestId':'a0000000-0000-4000-8000-000000000031',
     'storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':f_item['id'],'quantity':1}]},token(b[1]))
    check('Customer creates an order for dashboard action',status==200 and actionable['status']=='pending')
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
      SELECT n,gen_random_uuid(),2,{f_store_id},'pending','YER',250,'pickup' FROM generate_series(9200,9224) n;
      INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
      SELECT o.id,i.id,i.stock_id,i.stock_id,'صنف تجريبي','قطعة',250,1,250 FROM commerce.orders o
      CROSS JOIN catalog.store_items i WHERE o.id BETWEEN 9200 AND 9224 AND i.id={f_item['id']};""")
    try:
     attention_path=f'/stores/{f_store_id}/orders/attention'
     status,attention=get(attention_path,a[1])
     page_status,page=get(f'/stores/{f_store_id}/orders/page?state=pending',a[1])
     check('Store attention finds older pending work across pages without exposing other roles',
      status==page_status==200 and attention['storeId']==f_store_id and attention['more'] and
      len(attention['items'])==5 and all(item['reason']=='accept' for item in attention['items']) and
      all(item['orderId']<page['items'][-1]['id'] for item in attention['items']) and
      get(attention_path,b[1])[0]==404 and call(url,attention_path)[0]==401)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/merchant-priority-browser.cjs'],
      input=json.dumps([url,*a[2:],'متجر سريع',f_store_id,actionable['id']]),text=True,timeout=90,check=True)
     check('Merchant attention opens an older owned order and recovers denied and unavailable reads',True)
     if os.environ.get('BTHWANI_POSTMAN'):
      run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/store-order-attention',
       P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],'storeId':f_store_id},check)
    finally:
     sql("DELETE FROM commerce.order_items WHERE order_id BETWEEN 9200 AND 9224; DELETE FROM commerce.orders WHERE id BETWEEN 9200 AND 9224")
    return
   if mode=='merchant-orders':
    stage='focused Merchant order recovery'
    payload={'requestId':'a0000000-0000-4000-8000-000000000003','storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':f_item['id'],'quantity':1}]}
    status,order=call(url,'/orders','POST',payload,token(b[1]))
    check('Customer places one synthetic pickup order',status==200 and order['status']=='pending')
    status,rejected_order=call(url,'/orders','POST',{**payload,'requestId':'a0000000-0000-4000-8000-000000000004'},token(b[1]))
    check('A second pending order is available for Merchant rejection',status==200 and rejected_order['status']=='pending')
    stock_review=f"/stores/{f_store_id}/orders/{order['id']}/stock-review"
    check('Store owner reads current held lot review without changing the order',
          get(stock_review,a[1])==(200,{'orderId':order['id'],'lots':[],'next':None}) and get(f"/orders/{order['id']}",b[1])==(200,order))
    check('Customer and anonymous callers cannot read the Store stock review',
          get(stock_review,b[1])[0]==404 and call(url,stock_review)[0]==401)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','merchant-order-recovery'],input=json.dumps([url,b[2:],b[2:],a[2:],{'accept':order,'reject':rejected_order,'stockBefore':8},'متجر سريع']),text=True,timeout=110,check=True)
    status,rejected=get(f"/orders/{rejected_order['id']}",b[1])
    check('Confirmed rejection advances only the rejected order once',status==200 and rejected['status']=='rejected' and int(rejected['revision'])==int(rejected_order['revision'])+1)
    check('Confirmed rejection releases exactly its reservation',sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={rejected_order['id']} AND kind='release'")=='1')
    status,row=get(f"/orders/{order['id']}",b[1])
    check('Customer reads the same accepted order at the next revision',status==200 and row['status']=='accepted' and int(row['revision'])==int(order['revision'])+1)
    check('lost reply did not duplicate reservation',sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={order['id']} AND kind='reserve'")=='1')
    summary_path=f'/stores/{f_store_id}/orders/summary'
    before=get(summary_path,a[1])
    check('Store order summary is scoped and rejects other roles',before[0]==200 and
      get(summary_path,b[1])[0]==404 and call(url,summary_path)[0]==401)
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
      SELECT n,gen_random_uuid(),2,{f_store_id},'pending','YER',250,'pickup' FROM generate_series(9200,9224) n;
      INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
      SELECT o.id,i.id,i.stock_id,i.stock_id,'صنف تجريبي','قطعة',250,1,250 FROM commerce.orders o
      CROSS JOIN catalog.store_items i WHERE o.id BETWEEN 9200 AND 9224 AND i.id={f_item['id']};""")
    pending_path=f'/stores/{f_store_id}/orders/page?state=pending'
    pending_status,pending_page=get(pending_path,a[1])
    check('Pending order page filters before pagination and denies foreign access',pending_status==200 and
      pending_page['more'] and all(row['status']=='pending' and row['storeId']==f_store_id for row in pending_page['items']) and
      get(pending_path,b[1])[0]==404 and call(url,pending_path)[0]==401)
    next_pending=get(pending_path+'&before='+str(pending_page['items'][-1]['id']),a[1])[1]
    check('Pending order cursor is exclusive',all(row['id']<pending_page['items'][-1]['id'] for row in next_pending['items']))
    status,summary=get(summary_path,a[1])
    check('Summary counts all current orders across pages',status==200 and summary['storeId']==f_store_id and
      summary['pending']==before[1]['pending']+25 and summary['accepted']==before[1]['accepted'] and
      summary['ready']==before[1]['ready'] and get(f'/stores/{f_store_id}/orders/page?state=active',a[1])[1]['more'])
    sql(f"""INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
      VALUES(9199,gen_random_uuid(),2,{f_store_id},'completed','YER',250);
      INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
      SELECT 9199,i.id,s.catalog_stock_id,i.stock_id,'صنف تجريبي','قطعة',250,1,250
      FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id={f_item['id']};""")
    low_item=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'صنف مراجعة المخزون','قطعة',100,'YER',2,true)"))
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/merchant-activity-browser.cjs','--fixture'],
      input=json.dumps([url,*a[2:],'متجر سريع',f_store_id]),text=True,timeout=110,check=True)
    check('Merchant overview opens the owned pending order page',True)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/merchant-activity-browser.cjs','--fixture'],
      input=json.dumps([url,*a[2:],'متجر سريع',f_store_id,f_item['id'],low_item]),text=True,timeout=90,check=True)
    sql("DELETE FROM commerce.order_items WHERE order_id=9199; DELETE FROM commerce.orders WHERE id=9199")
    check('Merchant overview recovers its current order summary',True)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/store-order-summary',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],'storeId':f_store_id},check)

    # These synthetic rows exercise pagination only and must not enter later journeys.
    sql("DELETE FROM commerce.order_items WHERE order_id BETWEEN 9200 AND 9224; DELETE FROM commerce.orders WHERE id BETWEEN 9200 AND 9224")
    # Establish a separate tracked offer and expire its first held lot.
    item_id=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'صنف دفعات','قطعة',0,'YER',0,true)"))
    stock_id=sql(f'SELECT stock_id FROM catalog.store_items WHERE id={item_id}')
    purchase=sql(f"SELECT inventory.create_purchase_order('{a[0]}',{f_store_id},{item_id},gen_random_uuid(),'مورد',4)->>'id'")
    for code,days in [('A',10),('B',20)]:
     sql(f"SELECT inventory.receive_purchase_lot('{a[0]}',{f_store_id},{item_id},'{purchase}',gen_random_uuid(),'{stock_id}',NULL,2,'test-{code}','{code}',current_date+{days})")
    status,tracked=call(url,'/orders','POST',{**payload,'requestId':str(uuidlib.uuid4()),'items':[{'itemId':item_id,'quantity':2}]},token(b[1]))
    check('Customer reserves the earliest recorded lot',status==200)
    sql(f"UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE root_stock_id='{stock_id}' AND code='A'")
    transition=f"/stores/{f_store_id}/orders/{tracked['id']}/transition"
    check('Customer cannot replace held lots',call(url,transition,'POST',{'action':'replace_expired_lots','revision':tracked['revision']},token(b[1]))[0]==404)
    status,accepted=call(url,transition,'POST',{'action':'accept','revision':tracked['revision']},token(a[1]))
    check('Expired hold cannot be marked ready',status==200 and call(url,transition,'POST',{'action':'mark_ready','revision':accepted['revision']},token(a[1]))[0]==409)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','expired-held-lot-replacement'],
     input=json.dumps([url,b[2:],b[2:],a[2:],{'order':accepted},'متجر سريع']),text=True,timeout=110,check=True)
    check('Lost replacement reply leaves one durable allocation receipt',sql(f"SELECT count(*) FROM inventory.expired_hold_replacements WHERE order_id={tracked['id']}")=='1')
    check('Replacement clears expired holds without changing order status',get(f"/stores/{f_store_id}/orders/{tracked['id']}/stock-review",a[1])[1]['lots']==[] and get(f"/orders/{tracked['id']}",b[1])[1]['status']=='accepted')
    status,again=call(url,transition,'POST',{'action':'replace_expired_lots','revision':accepted['revision']},token(a[1]))
    check('Original replacement revision replays without a second write',status==200 and int(again['revision'])==int(accepted['revision'])+1)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/expired-held-lot-replacement',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'orderId':tracked['id'],'revision':accepted['revision']},check)
    check('Postman replay cannot create another replacement receipt',sql(f"SELECT count(*) FROM inventory.expired_hold_replacements WHERE order_id={tracked['id']}")=='1')
    source=int(sql(f"SELECT catalog.create_item('{a[0]}',{f_store_id},gen_random_uuid(),'مكوّن الدفعات','قطعة',100,'YER',0,true)"))
    output=int(sql(f"SELECT catalog.create_item('{a[0]}',{f_store_id},gen_random_uuid(),'ناتج الدفعات','حزمة',500,'YER',0,true)"))
    source_stock=sql(f'SELECT stock_id FROM catalog.store_items WHERE id={source}')
    recipe=sql(f"SELECT catalog.save_bundle_recipe('{a[0]}',{f_store_id},gen_random_uuid(),'حزمة الدفعات',ARRAY[{source}]::bigint[],ARRAY[2])->>'id'")
    purchase=sql(f"SELECT inventory.create_purchase_order('{a[0]}',{f_store_id},{source},gen_random_uuid(),'مورد',4)->>'id'")
    for code,days in [('A',10),('B',20)]:
     sql(f"SELECT inventory.receive_purchase_lot('{a[0]}',{f_store_id},{source},'{purchase}',gen_random_uuid(),'{source_stock}',NULL,2,'assembly-{code}','{code}',current_date+{days})")
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','tracked-bundle-assembly'],
     input=json.dumps([url,b[2:],b[2:],a[2:],{'store':f_store_id,'output':output},'متجر سريع']),text=True,timeout=110,check=True)
    assembly_request=sql(f"SELECT request_id FROM inventory.bundle_assemblies WHERE output_item_id={output} AND recipe_id='{recipe}'")
    assembly_path=f'/stores/{f_store_id}/bundle-assemblies/{assembly_request}'
    status,assembly=get(assembly_path,a[1])
    check('Tracked assembly has durable lot provenance after lost response',status==200 and assembly['lotTrace']['output']['code']=='OUT' and
     sum(x['quantity'] for x in assembly['lotTrace']['inputs'])==4 and len(assembly['lotTrace']['inputs'])==2)
    check('Customer cannot read tracked assembly receipt',get(assembly_path,b[1])[0]==404)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/tracked-bundle-assembly',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'requestId':assembly_request,'recipeId':recipe,'outputItemId':output},check)
    check('Tracked assembly replay creates no second output',sql(f"SELECT count(*) FROM inventory.bundle_assemblies WHERE output_item_id={output} AND recipe_id='{recipe}'")=='1')
    city=sql(f"SELECT geography.create_city('{c[0]}','YE','مدينة الشحنة')")
    area=sql(f"SELECT geography.create_service_area('{c[0]}',{city},'منطقة الشحنة')")
    branch='92404500-0000-4000-8000-000000000001'
    sql(f"SELECT merchants.save_store_branch('{a[0]}',{f_store_id},'{branch}',0,'فرع الشحنة','شارع',{area},true)")
    shipment_item=int(sql(f"SELECT catalog.create_item('{a[0]}',{f_store_id},gen_random_uuid(),'صنف شحنة','قطعة',100,'YER',1,true)"))
    shipment_stock=sql(f"SELECT stock_id FROM catalog.store_items WHERE id={shipment_item}")
    purchase=sql(f"SELECT inventory.create_purchase_order('{a[0]}',{f_store_id},{shipment_item},gen_random_uuid(),'مورد',5)->>'id'")
    for code,quantity,days in [('A',2,10),('B',3,20)]:
     sql(f"SELECT inventory.receive_purchase_lot('{a[0]}',{f_store_id},{shipment_item},'{purchase}',gen_random_uuid(),'{shipment_stock}',NULL,{quantity},'shipment-{code}','{code}',current_date+{days})")
    shipment_path=f'/stores/{f_store_id}/items/{shipment_item}/stock/shipments'
    dispatch={'requestId':str(uuidlib.uuid4()),'action':'dispatch','stockId':shipment_stock,'branchId':branch,'quantity':6,'reference':'شحنة اختبار'}
    status,shipment=call(url,shipment_path,'POST',dispatch,token(a[1]))
    check('Mixed tracked and untracked shipment dispatches',status==200)
    lot_path=shipment_path+'/'+shipment['id']+'/lots'
    status,page=get(lot_path,a[1])
    check('Shipment lots preserve quantities and owner scope',status==200 and page['untracked']==1 and len(page['lots'])==2 and
     get(lot_path,b[1])[0]==404 and call(url,lot_path)[0]==401)
    check('Ambiguous shipment resolution is rejected',call(url,shipment_path,'POST',
     {'requestId':str(uuidlib.uuid4()),'action':'receive','shipmentId':shipment['id'],'quantity':1,'reference':'ambiguous'},token(a[1]))[0]==409)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/shipment-lot-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع',shipment_item]),text=True,timeout=100,check=True)
    status,page=get(lot_path,a[1])
    check('Recovered shipment consumes only the selected lot',status==200 and page['untracked']==1 and
     {l['code']:l['quantity'] for l in page['lots']}=={'A':2,'B':2})
    if os.environ.get('BTHWANI_POSTMAN'):
     lot_ids={l['code']:l['lotId'] for l in page['lots']}
     request_id=sql(f"SELECT request_id FROM inventory.stock_shipment_events WHERE shipment_id='{shipment['id']}' AND intent->>'action'='receive'")
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/shipment-lot-resolution',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'itemId':shipment_item,'shipmentId':shipment['id'],'requestId':request_id,
       'lotId':lot_ids['B'],'otherLotId':lot_ids['A']},check)
     check('Postman replay preserves the selected shipment lot',
      sql(f"SELECT count(*) FROM inventory.stock_shipment_events WHERE shipment_id='{shipment['id']}' AND intent->>'action'='receive'")=='1')
    count_item=int(sql(f"SELECT catalog.create_item('{a[0]}',{f_store_id},gen_random_uuid(),'صنف جرد','قطعة',100,'YER',1,true)"))
    count_stock=sql(f"SELECT stock_id FROM catalog.store_items WHERE id={count_item}")
    purchase=sql(f"SELECT inventory.create_purchase_order('{a[0]}',{f_store_id},{count_item},gen_random_uuid(),'مورد',5)->>'id'")
    for code,quantity,days in [('A',2,10),('B',3,20)]:
     sql(f"SELECT inventory.receive_purchase_lot('{a[0]}',{f_store_id},{count_item},'{purchase}',gen_random_uuid(),'{count_stock}',NULL,{quantity},'count-{code}','{code}',current_date+{days})")
    status,order=call(url,'/orders','POST',{**payload,'requestId':str(uuidlib.uuid4()),'items':[{'itemId':count_item,'quantity':2}]},token(b[1]))
    check('Tracked count fixture holds the earliest lot',status==200)
    count_path=f'/stores/{f_store_id}/items/{count_item}/stock/{count_stock}/count-lots'
    status,basis=get(count_path,a[1])
    check('Count basis includes held-only lots and is owner scoped',status==200 and
     any(l['code']=='A' and l['held']=='2' and l['available']==0 for l in basis['lots']) and get(count_path,b[1])[0]==404)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/lot-count-browser.cjs'],
     input=json.dumps([url,a[2],a[3],'متجر سريع',count_item]),text=True,timeout=100,check=True)
    check('Count recovery writes one receipt and preserves the held allocation',
     sql(f"SELECT count(*) FROM inventory.lot_counts WHERE stock_id='{count_stock}'")=='1' and
     sql(f"SELECT (inventory.count_lot_quantities('{count_stock}',(SELECT id FROM inventory.stock_lots WHERE root_stock_id='{count_stock}' AND code='A'))->>'held')")=='2')
    if os.environ.get('BTHWANI_POSTMAN'):
     count_receipt=json.loads(sql(f"SELECT receipt FROM inventory.lot_counts WHERE stock_id='{count_stock}'"))
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/lot-stock-counts',
      P/'contracts/http/openapi.json',{'baseUrl':url,'tokenMerchant':a[1],'tokenCustomer':b[1],
       'storeId':f_store_id,'itemId':count_item,'stockId':count_stock,'requestId':count_receipt['requestId'],
       'movement':count_receipt['expectedMovement'],'lotId':count_receipt['lotId']},check)
     check('Postman count replay preserves one receipt',sql(f"SELECT count(*) FROM inventory.lot_counts WHERE stock_id='{count_stock}'")=='1')




    return
   st,f_city=call(url,'/operator/cities','POST',{'countryCode':'YE','name':'عدن'},token(c[1]))
   check('focused city created',st==200)
   st,f_zone=call(url,f"/operator/cities/{f_city['id']}/service-areas",'POST',{'name':'خورمكسر'},token(c[1]))
   check('focused area created',st==200)
   avail_rev=get(f'/stores/{f_store_id}/availability',a[1])[1]['revision']
   check('focused store assigned area',call(url,f'/stores/{f_store_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'serviceAreaIds':[f_zone['id']],'revision':avail_rev},token(a[1]))[0]==200)
   focused_req={'storeId':f_store_id,'items':[{'itemId':f_item['id']}]}
   if mode=='store-agreement-gap':
    stage='Store agreement gap qualification'
    from types import SimpleNamespace
    from harness import SyntheticIdentity
    foreign=register(4)
    sql(f"INSERT INTO identity.people VALUES (4); INSERT INTO identity.identity_links VALUES ('{foreign[0]}',4); "
        "INSERT INTO merchants.merchants VALUES (104,4,'active')")
    fixture=SimpleNamespace(url=url,stage=stage,sql=sql,check=check,
     call=lambda path,method='GET',body=None,headers=None:call(url,path,method,body,headers))
    runpy.run_path(str(JOURNEYS/'store-agreement-gap/verify.py'))['verify'](
     fixture,*(SyntheticIdentity(*actor) for actor in (a,b,c,foreign)),f_store_id,f_item['id'],f_zone['id'])
    return
   if mode=='commerce-admin-foundations':
    stage='coupon preview, Store staff and fleet HTTP boundaries'
    owner, other, operator = a[1], b[1], c[1]
    store=f'/stores/{f_store_id}'
    coupons=store+'/coupons'
    staff=store+'/staff'
    preview=f'/public/stores/{f_store_id}/coupons/validate'
    coupon={'code':'save500','title':'خصم تجريبي','discountType':'fixed_minor','discountValue':500,
            'currency':'YER','minSubtotalMinor':1000,'active':True}
    check('coupon owner APIs deny other Merchants',
          get(coupons,other)[0]==404 and call(url,coupons,'POST',coupon,token(other))[0]==404)
    check('invalid coupon calculation is rejected',
          call(url,coupons,'POST',{**coupon,'discountType':'percent_bps','discountValue':10001,'currency':None},token(owner))[0]==400)
    st,created=call(url,coupons,'POST',coupon,token(owner))
    check('Merchant creates exactly one normalized funded coupon',
          st==201 and created['code']=='SAVE500' and created['fundingSource']=='merchant' and get(coupons,owner)==(200,[created]))
    check('duplicate coupon cannot create another record',
          call(url,coupons,'POST',coupon,token(owner))[0]==409 and get(coupons,owner)==(200,[created]))
    request={'code':'save500','subtotalMinor':2000,'currency':'YER'}
    st,discount=call(url,preview,'POST',request)
    check('public preview calculates exact savings without changing coupon state',
          st==200 and discount['valid'] and discount['discountMinor']==500 and discount['finalSubtotalMinor']==1500 and
          get(coupons,owner)==(200,[created]))
    check('public preview distinguishes minimum spend from currency mismatch',
          call(url,preview,'POST',{**request,'subtotalMinor':500})[1]['reason']=='min_subtotal_not_met' and
          call(url,preview,'POST',{**request,'currency':'USD'})[1]['reason']=='currency_mismatch')
    toggle=f"{coupons}/{created['id']}/state"
    st,disabled=call(url,toggle,'POST',{'revision':1,'active':False},token(owner))
    check('disabled coupons cannot be previewed or overwritten by a stale revision',
          st==200 and not disabled['active'] and call(url,toggle,'POST',{'revision':1,'active':True},token(owner))[0]==409 and
          call(url,preview,'POST',request)[1]['reason']=='inactive')
    check('Operator receives coupon status without granting Merchant writes',
          any(r['code']=='SAVE500' and not r['active'] for r in get('/operator/promotions/coupons',operator)[1]) and
          get('/operator/promotions/coupons',other)[0]==403)
    grant={'personId':2,'role':'orders'}
    check('foreign Merchants and owner self-grants cannot manage staff',
          get(staff,other)[0]==404 and call(url,staff,'POST',grant,token(other))[0]==404 and
          call(url,staff,'POST',{**grant,'personId':1},token(owner))[0]==400)
    st,assigned=call(url,staff,'POST',grant,token(owner))
    check('staff grant persists with no ownership escalation',st in (200,201) and
          assigned['personId']==2 and assigned['active'] and get(staff,owner)==(200,[assigned]) and get(staff,other)[0]==404)
    st,changed=call(url,staff,'POST',{**grant,'role':'manager'},token(owner))
    revoke=f'{staff}/2/revoke'
    check('staff revision protects the updated role',
          st in (200,201) and changed['role']=='manager' and call(url,revoke,'POST',{'revision':1},token(owner))[0]==409)
    st,revoked=call(url,revoke,'POST',{'revision':changed['revision']},token(owner))
    check('revocation is durable and retains the staff record',st==200 and not revoked['active'] and get(staff,owner)==(200,[revoked]))
    check('only admitted Captains can manage a personal vehicle',
          get('/captain/vehicle',other)[0]==404 and call(url,'/operator/captains/3','PUT',{'active':True},token(operator))[0]==200)
    vehicle={'vehicleType':'car','plateNumber':'SYNTH123','makeModel':'اختبار','color':'أبيض','revision':0}
    st,registered=call(url,'/captain/vehicle','PUT',vehicle,token(operator))
    check('new vehicle is retained for verification',st==200 and registered['verificationState']=='pending' and
          get('/captain/vehicle',operator)==(200,registered))
    review='/operator/fleet/vehicles/3/review'
    check('only the Operator can review fleet and rejection requires a reason',
          get('/operator/fleet/vehicles',other)[0]==403 and
          call(url,review,'POST',{'revision':1,'state':'rejected','note':''},token(operator))[0]==400)
    st,verified=call(url,review,'POST',{'revision':1,'state':'verified','note':''},token(operator))
    check('fleet verification is visible in both authorized views',st==200 and verified['verificationState']=='verified' and
          get('/captain/vehicle',operator)==(200,{k:v for k,v in verified.items() if k!='captainActive'}) and
          any(row['captainPersonId']==3 and row['verificationState']=='verified' and row['revision']==verified['revision']
              for row in get('/operator/fleet/vehicles',operator)[1]))
    st,edited=call(url,'/captain/vehicle','PUT',{**vehicle,'revision':verified['revision'],'color':'أسود'},token(operator))
    check('vehicle edits revoke prior verification and reject stale reviews',
          st==200 and edited['verificationState']=='pending' and
          call(url,review,'POST',{'revision':verified['revision'],'state':'verified','note':''},token(operator))[0]==409)
    contexts='/operator/fleet/vehicles/document-reviews'
    check('vehicle review contexts require Operator authority and return a list',
          get(contexts,other)[0]==403 and get(contexts,operator)[0]==200 and
          isinstance(get(contexts,operator)[1],list))
    inspections='/captain/vehicle/inspections'
    inspection={'requestId':'92706000-0000-4000-8000-000000000006',
                'vehicleRevision':edited['revision'],'findings':'reported','notes':'ملاحظة اختبار'}
    check('inspection access is scoped to Captains and Operators',
          get(inspections,other)[0]==404 and get('/operator/fleet/vehicle-inspections',other)[0]==403 and
          call(url,inspections,'POST',inspection,token(other))[0]==404)
    st,report=call(url,inspections,'POST',inspection,token(operator))
    check('inspection records the current vehicle and replays the original report',
          st==200 and report['plateNumber']==vehicle['plateNumber'] and
          call(url,inspections,'POST',inspection,token(operator))==(200,report) and
          get(inspections,operator)[1]==[report] and
          report in get('/operator/fleet/vehicle-inspections',operator)[1])
    check('inspection rejects changed retries without changing vehicle qualification',
          call(url,inspections,'POST',{**inspection,'notes':'تغيير'},token(operator))[0]==409 and
          get('/captain/vehicle',operator)==(200,edited))
    sql("INSERT INTO fulfillment.vehicle_inspection_reports(captain_person_id,request_id,vehicle_revision,vehicle_type,plate_number,make_model,findings,notes,reported_at) SELECT captain_person_id,md5('history-browser-'||i)::uuid,revision,vehicle_type,plate_number,make_model,'reported','تقرير تاريخي '||i,'2020-01-01'::timestamptz+i*interval '1 second' FROM fulfillment.captain_vehicles CROSS JOIN generate_series(1,105) i WHERE captain_person_id=3")
    captain_page=get(inspections,operator)[1]
    older=get(inspections+'?before='+str(captain_page[-1]['id']),operator)[1]
    operator_page=get('/operator/fleet/vehicle-inspections',operator)[1]
    operator_older=get('/operator/fleet/vehicle-inspections?before='+str(operator_page[-1]['id']),operator)[1]
    check('inspection history pages are disjoint and role-scoped',
          len(captain_page)==50 and len(older)==50 and len(operator_page)==100 and len(operator_older)==6 and
          not ({r['id'] for r in captain_page}&{r['id'] for r in older}) and
          get(inspections+'?before='+str(captain_page[-1]['id']),other)[0]==404 and
          get('/operator/fleet/vehicle-inspections?before='+str(captain_page[-1]['id']),other)[0]==403 and
          get(inspections+'?before=0',operator)[0]==400)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sys.path.insert(0,str(JOURNEYS/'commerce-admin'))
     from store_grant_fixture import scoped_store_grant_control
     with scoped_store_grant_control(sql,1,f_store_id) as control:
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'commerce-admin/foundations-browser.cjs'],
             input=json.dumps([url,a[2:],b[2:],c[2:],f_store_id,f_item['id'],control]),text=True,timeout=150,check=True)
     check('coupon preview, staff revocation and fleet review verified through the actual workspaces',True)
    return
   if mode=='mobility-logistics':
    with (P/'database/tests/enterprise_service_retirement.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],
      stdin=fixture,capture_output=True,text=True,timeout=30)
    check('retired enterprise privileges and parcel quote access verified',result.returncode==0)
    stage='independent passenger rides and parcel lifecycle'
    customer, other, operator = b[1], a[1], c[1]
    address={'pickupAreaId':f_zone['id'],'pickupAddress':'شارع اختبار الانطلاق',
             'dropoffAreaId':f_zone['id'],'dropoffAddress':'شارع اختبار الوصول'}
    rides='/mobility/rides'
    parcels='/logistics/parcels'
    ride={**address,'vehicleClass':'economy'}
    parcel={**address,'recipientName':'مستلم اختبار','parcelDescription':'مستندات اختبار',
            'pickupLatitude':15.35,'pickupLongitude':44.20,'dropoffLatitude':15.36,'dropoffLongitude':44.21}
    missing_pins={key:value for key,value in parcel.items() if key not in {
     'pickupLatitude','pickupLongitude','dropoffLatitude','dropoffLongitude'}}
    check('unverified and foreign roles cannot read protected service queues',
          call(url,rides)[0]==401 and call(url,parcels)[0]==401 and
          get('/operator/mobility/rides',other)[0]==403 and get('/operator/logistics/parcels',other)[0]==403)
    check('bad service requests fail without a durable effect',
          call(url,rides,'POST',{**ride,'vehicleClass':'unknown'},token(customer))[0]==400 and
          call(url,parcels,'POST',{**parcel,'parcelDescription':' '},token(customer))[0]==400 and
          get(rides,customer)==(200,[]) and get(parcels,customer)==(200,[]))
    check('parcel creation rejects missing, null and partial pins without writes',
          call(url,parcels,'POST',missing_pins,token(customer))[0]==400 and
          call(url,parcels,'POST',{**parcel,'pickupLatitude':None},token(customer))[0]==400 and
          call(url,parcels,'POST',{**parcel,'dropoffLongitude':None},token(customer))[0]==400 and
          get(parcels,customer)==(200,[]))
    check('synthetic Captain admitted for ride qualification',
          call(url,'/operator/captains/3','PUT',{'active':True},token(operator))[0]==200)
    check('synthetic Captain starts receiving offers',
          call(url,'/captain/availability','PUT',{'revision':'1','minutes':60},token(operator))[0]==200)
    st,requested=call(url,rides,'POST',ride,token(customer))
    check('ride records an unassigned request',st==201 and requested['status']=='requested' and requested.get('captainPersonId') is None)
    check('unapproved ride is hidden from Captains',
          all(x['id']!=requested['id'] for x in get('/captain/rides',operator)[1]) and
          call(url,f"/captain/rides/{requested['id']}/transition",'POST',{'revision':1,'action':'accept'},token(operator))[0]==409)
    quote_path=f"/operator/mobility/rides/{requested['id']}/quote"
    check('ride quote requires Operator',call(url,quote_path,'POST',{'revision':1,'fareMinor':1500,'fareCurrency':'YER'},token(customer))[0]==403)
    st,quoted=call(url,quote_path,'POST',{'revision':1,'fareMinor':1500,'fareCurrency':'YER'},token(operator))
    check('ride quote is visible to owner and requires approval',st==200 and quoted['revision']==2 and not quoted['fareApproved'] and
          all(x['id']!=requested['id'] for x in get('/captain/rides',operator)[1]))
    approval=f"{rides}/{requested['id']}/approve-fare"
    check('foreign customer cannot approve ride fare',call(url,approval,'POST',{'revision':2},token(other))[0]==404)
    st,requested=call(url,approval,'POST',{'revision':2},token(customer))
    check('ride fare approval is durable and replayable',st==200 and requested['fareApproved'] and requested['revision']==3 and
          call(url,approval,'POST',{'revision':2},token(customer))==(200,requested))
    ride_offer=next(x for x in get('/captain/rides',operator)[1] if x['id']==requested['id'])
    check('unassigned ride offer excludes private customer and address details',
          set(ride_offer)=={'id','status','revision','pickupAreaId','dropoffAreaId','pickupAreaName','dropoffAreaName','vehicleClass','fareMinor','fareCurrency','createdAt','updatedAt'} and
          ride_offer['pickupAreaName'] is not None)
    check('stopping availability hides and rejects new ride offers',
          call(url,'/captain/availability','PUT',{'revision':'2','minutes':0},token(operator))[0]==200 and
          all(x['id']!=requested['id'] for x in get('/captain/rides',operator)[1]) and
          call(url,f"/captain/rides/{requested['id']}/transition",'POST',{'revision':3,'action':'accept'},token(operator))[0]==409)
    check('Captain can resume receiving offers',
          call(url,'/captain/availability','PUT',{'revision':'3','minutes':60},token(operator))[0]==200)
    ride_id=requested['id']
    transition=f'/captain/rides/{ride_id}/transition'
    cancel=f'{rides}/{ride_id}/cancel'
    check('only the owner can cancel and only a Captain can see offers',
          call(url,cancel,'POST',{'revision':1},token(other))[0]==404 and get(rides,other)==(200,[]) and
          get('/captain/rides',other)[0]==403 and any(x['id']==ride_id for x in get('/captain/rides',operator)[1]))
    for rev,(action,result) in enumerate((('accept','assigned'),('arrive','arrived'),('start','in_progress'),('complete','completed')),3):
     if rev==5:
      check('stale ride revision is rejected',call(url,transition,'POST',{'revision':1,'action':action},token(operator))[0]==409)
     if rev==6:
      check('ride already in progress cannot be cancelled',call(url,cancel,'POST',{'revision':rev},token(customer))[0]==400)
     st,updated=call(url,transition,'POST',{'revision':rev,'action':action},token(operator))
     check('authorized ride transition '+action,st==200 and updated['status']==result and updated['revision']==rev+1)
    check('owner and Operator read the exact completed ride',get(rides,customer)==(200,[updated]) and
          any(x==updated for x in get('/operator/mobility/rides',operator)[1]))
    rating_path=f'{rides}/{ride_id}/rating'
    check('foreign customer cannot rate a completed ride',call(url,rating_path,'POST',{'rating':5},token(other))[0]==404)
    check('invalid ride ratings are rejected',call(url,rating_path,'POST',{'rating':0},token(customer))[0]==400)
    def rate_same_ride(_):
     return call(url,rating_path,'POST',{'rating':5},token(customer))
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
     ratings=list(pool.map(rate_same_ride,range(4)))
    updated=ratings[0][1]
    check('concurrent rating retries return one durable receipt',all(result==(200,updated) for result in ratings) and
          updated['rating']==5 and updated['revision']==8 and get(rides,customer)==(200,[updated]))
    check('committed ride rating cannot change',call(url,rating_path,'POST',{'rating':1},token(customer))[0]==409)
    st,to_cancel=call(url,rides,'POST',ride,token(customer))
    assert st==201
    st,cancelled=call(url,f"{rides}/{to_cancel['id']}/cancel",'POST',{'revision':1},token(customer))
    check('request cancellation is visible to its owner',st==200 and cancelled['status']=='cancelled' and cancelled in get(rides,customer)[1])
    ride_history=rides+'/history'
    status,history=get(ride_history,customer)
    check('ride history returns owned terminal rows and no active work',status==200 and history['active']==[] and
          [x['id'] for x in history['items']]==[cancelled['id'],updated['id']] and not history['more'])
    check('ride history exact lookup and cursor preserve ownership',get(ride_history+'?id='+str(ride_id),customer)[1]['items']==[updated] and
          get(ride_history+'?id='+str(ride_id),other)[1]['items']==[] and
          get(ride_history+'?before='+str(ride_id),customer)[1]['items']==[] and get(ride_history)[0]==401)
    check('ride history rejects ambiguous and invalid cursors',get(ride_history+'?before=1&id=1',customer)[0]==400 and
          get(ride_history+'?id=0',customer)[0]==400 and get(ride_history+'?id=1&id=2',customer)[0]==400)
    parcel={**parcel,'requestId':'13200000-0000-4000-8000-000000000001'}
    def create_same_parcel(_):
     return call(url,parcels,'POST',parcel,token(customer))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     replayed=list(pool.map(create_same_parcel,range(2)))
    st,requested=replayed[0]
    check('concurrent parcel retries retain exactly one record',st==201 and replayed[1]==(st,requested) and
          get(parcels,customer)==(200,[requested]))
    check('parcel request key cannot change the original intent',
          call(url,parcels,'POST',{**parcel,'parcelDescription':'محتوى مختلف'},token(customer))[0]==409 and
          call(url,parcels,'POST',{**parcel,'pickupLatitude':15.351},token(customer))[0]==409 and
          call(url,parcels,'POST',{**parcel,'pickupLatitude':None},token(customer))[0]==400 and
          get(parcels,customer)==(200,[requested]))
    check('parcel starts with an unquoted durable request',st==201 and requested['status']=='requested' and requested.get('quoteMinor') is None)
    parcel_id=requested['id']
    receipt=parcels+'/submissions/'+parcel['requestId']
    check('owner can recover exact parcel while foreign and missing IDs return 404',
          get(receipt,customer)==(200,requested) and get(receipt,other)[0]==404 and
          get(parcels+'/submissions/13200000-0000-4000-8000-000000000099',customer)[0]==404 and
          get(receipt)[0]==401)
    parcel_status=f'/operator/logistics/parcels/{parcel_id}/status'
    parcel_cancel=f'{parcels}/{parcel_id}/cancel'
    transition=f'/captain/parcels/{parcel_id}/transition'
    check('unquoted parcels cannot be assigned to a Captain',
          call(url,transition,'POST',{'revision':1,'action':'accept'},token(operator))[0]==400 and
          all(p['id']!=parcel_id for p in get('/captain/parcels',operator)[1]))
    quote={'revision':1,'status':'quoted','quoteMinor':1500,'quoteCurrency':'YER','operatorNote':'عرض تجريبي'}
    check('parcel owner and Operator roles stay separate',get(parcels,other)==(200,[]) and
          call(url,parcel_cancel,'POST',{'revision':1},token(other))[0]==404 and
          call(url,parcel_status,'POST',quote,token(customer))[0]==403)
    check('parcel quotes require both nonnegative amount and currency',
          call(url,parcel_status,'POST',{**quote,'quoteCurrency':None},token(operator))[0]==400 and
          call(url,parcel_status,'POST',{**quote,'quoteMinor':-1},token(operator))[0]==400)
    st,quoted=call(url,parcel_status,'POST',quote,token(operator))
    check('Customer reads the exact Operator quote',st==200 and quoted['quoteMinor']==1500 and get(parcels,customer)==(200,[quoted]))
    parcel_history=parcels+'/history'
    check('parcel history keeps active work separate and private',
          get(parcel_history,customer)[1]=={'active':[quoted],'items':[],'more':False} and
          get(parcel_history,other)[1]=={'active':[],'items':[],'more':False} and
          get(parcel_history)[0]==401 and get(parcel_history+'?before=0',customer)[0]==400)

    approve_path=f'{parcels}/{parcel_id}/approve-quote'
    check('unapproved quotes are hidden and cannot be accepted',
          all(x['id']!=parcel_id for x in get('/captain/parcels',operator)[1]) and
          call(url,transition,'POST',{'revision':2,'action':'accept'},token(operator))[0]==400 and
          call(url,approve_path,'POST',{'revision':2},token(other))[0]==404)
    st,approved=call(url,approve_path,'POST',{'revision':2},token(customer))
    check('Customer approval is scoped and replayable',st==200 and approved['quoteApproved'] and approved['revision']==3 and
          call(url,approve_path,'POST',{'revision':2},token(customer))==(200,approved))
    quoted=approved
    parcel_offer=next(x for x in get('/captain/parcels',operator)[1] if x['id']==parcel_id)
    check('unassigned parcel offer excludes recipient, addresses, description and notes',
          set(parcel_offer)=={'id','status','revision','pickupAreaId','dropoffAreaId','pickupAreaName','dropoffAreaName','itemType','sizeClass','weightGrams','fragile','quoteMinor','quoteCurrency','quoteExpiresAt','createdAt','updatedAt'} and
          parcel_offer['quoteMinor']==1500 and parcel_offer['quoteExpiresAt'] is None and parcel_offer['fragile'] is False)
    check('stale cancellation leaves the parcel quote intact',
          call(url,parcel_cancel,'POST',{'revision':1},token(customer))[0]==409 and get(parcels,customer)==(200,[quoted]))
    check('Operator cannot bypass Captain custody',
          call(url,parcel_status,'POST',{'revision':2,'status':'delivered','operatorNote':''},token(operator))[0]==400 and
          get(receipt,customer)==(200,quoted))
    check('stopping availability hides and rejects new parcel offers',
          call(url,'/captain/availability','PUT',{'revision':'4','minutes':0},token(operator))[0]==200 and
          all(x['id']!=parcel_id for x in get('/captain/parcels',operator)[1]) and
          call(url,transition,'POST',{'revision':3,'action':'accept'},token(operator))[0]==409)
    check('Captain resumes parcel offers',
          call(url,'/captain/availability','PUT',{'revision':'5','minutes':60},token(operator))[0]==200)
    def accept_parcel(_):
     return call(url,transition,'POST',{'revision':3,'action':'accept'},token(operator))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     accepted=list(pool.map(accept_parcel,range(2)))
    check('concurrent Captain acceptance assigns exactly once',sorted(r[0] for r in accepted)==[200,409])
    assigned=next(x for x in get('/captain/parcels',operator)[1] if x['id']==parcel_id)
    check('assigned Captain receives the exact parcel details',
          assigned['recipientName']==parcel['recipientName'] and assigned['pickupAddress']==parcel['pickupAddress'])
    check('assigned parcel cannot be repriced or cancelled by Operator',
          call(url,parcel_status,'POST',{**quote,'revision':3,'quoteMinor':1},token(operator))[0]==409 and
          call(url,parcel_status,'POST',{'revision':4,'status':'cancelled','operatorNote':''},token(operator))[0]==409 and
          call(url,parcel_cancel,'POST',{'revision':4},token(customer))[0]==400)
    st,in_transit=call(url,transition,'POST',{'revision':4,'action':'pickup'},token(operator))
    check('in-transit parcel cannot be cancelled',st==200 and in_transit['status']=='in_transit' and
          call(url,parcel_cancel,'POST',{'revision':5},token(customer))[0]==400)
    proof=next(x for x in get('/captain/parcels',operator)[1] if x['id']==parcel_id)['handoffCode']
    confirm_path=f'{parcels}/{parcel_id}/confirm-delivery'
    check('parcel delivery requires the owning Customer and never exposes the code in ordinary reads',
          len(proof)==8 and 'handoffCode' not in get(receipt,customer)[1] and
          all('handoffCode' not in x for x in get('/operator/logistics/parcels',operator)[1]) and
          call(url,transition,'POST',{'revision':5,'action':'deliver'},token(operator))[0]==400 and
          call(url,confirm_path,'POST',{'revision':5,'handoffCode':proof},token(other))[0]==404)
    def confirm_parcel(_):
     return call(url,confirm_path,'POST',{'revision':5,'handoffCode':proof},token(customer))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     confirmations=list(pool.map(confirm_parcel,range(2)))
    st,delivered=confirmations[0]
    check('concurrent delivery confirmations return one durable result',confirmations[0]==confirmations[1] and st==200 and delivered['revision']==6)
    check('parcel receipt retains the original quote',st==200 and delivered['status']=='delivered' and
          delivered['quoteMinor']==1500 and delivered in get('/operator/logistics/parcels',operator)[1])
    check('parcel replay after delivery returns the current receipt without re-creating',
          call(url,parcels,'POST',parcel,token(customer))==(201,delivered) and get(receipt,customer)==(200,delivered) and get(parcels,customer)==(200,[delivered]))
    st,foreign=call(url,parcels,'POST',parcel,token(other))
    check('parcel request key and replay are private to their owner',
          st==201 and foreign['id']!=parcel_id and get(parcels,other)==(200,[foreign]) and
          get(parcels,customer)==(200,[delivered]))
    if os.environ.get('BTHWANI_BROWSER')=='1':
     st,saved=call(url,'/me/addresses','POST',{'label':'عنوان اختبار المسار','serviceAreaId':f_zone['id'],
       'address':'شارع محفوظ للاختبار','recipientName':'مستلم محفوظ','isDefault':False,
       'latitude':15.1234567,'longitude':44.1234567},token(customer))
     check('synthetic saved address created for service journeys',st==201)
     st,duplicate=call(url,'/me/addresses','POST',{'label':'عنوان اختبار المسار','serviceAreaId':f_zone['id'],
       'address':'شارع محفوظ آخر','recipientName':'مستلم آخر','isDefault':False},token(customer))
     check('duplicate address labels remain distinguishable',st==201)
     twins=[]
     for lat in (15.2,15.3):
      st,twin=call(url,'/me/addresses','POST',{'label':'عنوان متطابق','serviceAreaId':f_zone['id'],
       'address':'شارع متطابق','recipientName':'مستلم متطابق','isDefault':False,
       'latitude':lat,'longitude':44.2},token(customer))
      check('same street with distinct saved pin created',st==201)
      twins.append(twin)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'mobility/ride-browser.cjs','--fixture'],
            input=json.dumps({'customerOrigin':url,'captainOrigin':url,'customer':b[2:],'captain':c[2:],'operator':c[2:]}),
            text=True,timeout=180,check=True)
     check('browser ride recovers writes and reads the completed lifecycle across both roles',True)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'mobility/parcel-browser.cjs'],
            input=json.dumps([url,b[2:],c[2:],f"{f_city['name']} — {f_zone['name']}"]),
            text=True,timeout=150,check=True)
     check('browser parcel quote and cancellation agree across Customer and Operator',True)
     check('second synthetic service address removed',call(url,f"/me/addresses/{duplicate['id']}?revision={duplicate['revision']}",'DELETE',None,token(customer))[0]==204)
     check('synthetic service address removed',call(url,f"/me/addresses/{saved['id']}?revision={saved['revision']}",'DELETE',None,token(customer))[0]==204)
     for twin in twins:
      status,addresses=call(url,'/me/addresses','GET',None,token(customer))
      current=next((row for row in addresses if row['id']==twin['id']),None) if status==200 else None
      check('duplicate saved pin removed',current is not None and
       call(url,f"/me/addresses/{current['id']}?revision={current['revision']}",'DELETE',None,token(customer))[0]==204)
    st,area=call(url,f"/operator/cities/{f_city['id']}/service-areas",'POST',{'name':'منطقة نقل مؤقتة'},token(operator))
    check('temporary service area created',st==200)
    temporary_ride={**ride,'dropoffAreaId':area['id']}
    temporary_parcel={**parcel,'requestId':'13200000-0000-4000-8000-000000000002','dropoffAreaId':area['id']}
    check('active area permits ride and parcel creation',
          call(url,rides,'POST',temporary_ride,token(customer))[0]==201)
    st,original=call(url,parcels,'POST',temporary_parcel,token(customer))
    check('active area parcel has a durable receipt',st==201)
    eligibility_parcels=[]
    for key in ('13200000-0000-4000-8000-000000000005','13200000-0000-4000-8000-000000000006'):
     status,item=call(url,parcels,'POST',{**temporary_parcel,'requestId':key},token(customer))
     assert status==201
     status,item=call(url,f"/operator/logistics/parcels/{item['id']}/status",'POST',
       {'revision':1,'status':'quoted','quoteMinor':1500,'quoteCurrency':'YER','operatorNote':''},token(operator))
     assert status==200
     eligibility_parcels.append(item)
    approval_path=lambda item:f"{parcels}/{item['id']}/approve-quote"
    status,approved=call(url,approval_path(eligibility_parcels[1]),'POST',{'revision':2},token(customer))
    check('active area permits parcel approval',status==200 and approved['revision']==3)
    st,_=call(url,f"/operator/service-areas/{area['id']}",'PUT',
              {'name':area['name'],'active':False,'revision':area['revision']},token(operator))
    check('retired area blocks new requests while exact parcel replay survives',
          st==200 and call(url,rides,'POST',temporary_ride,token(customer))[0]==400 and
          call(url,parcels,'POST',{**temporary_parcel,'requestId':'13200000-0000-4000-8000-000000000003'},token(customer))[0]==400 and
          call(url,parcels,'POST',temporary_parcel,token(customer))==(201,original))
    check('retired area blocks new approval and assignment while preserving approval replay',
          call(url,approval_path(eligibility_parcels[0]),'POST',{'revision':2},token(customer))[0]==409 and
          call(url,approval_path(eligibility_parcels[1]),'POST',{'revision':2},token(customer))==(200,approved) and
          call(url,f"/captain/parcels/{approved['id']}/transition",'POST',{'revision':3,'action':'accept'},token(operator))[0]==409 and
          get(f"{parcels}/submissions/13200000-0000-4000-8000-000000000006",customer)==(200,approved))
    check('unknown areas cannot create requests',
          call(url,rides,'POST',{**ride,'pickupAreaId':9007199254740991},token(customer))[0]==400 and
          call(url,parcels,'POST',{**parcel,'requestId':'13200000-0000-4000-8000-000000000004','pickupAreaId':9007199254740991},token(customer))[0]==400)
    keyed_ride={**ride,'requestId':'13300000-0000-4000-8000-000000000001'}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     retries=list(pool.map(lambda _:call(url,rides,'POST',keyed_ride,token(customer)),range(2)))
    status,original_ride=retries[0]
    ride_receipt=rides+'/submissions/'+keyed_ride['requestId']
    check('concurrent ride retries return one original identity',
          status==201 and retries[1]==retries[0] and get(ride_receipt,customer)==(200,original_ride))
    check('ride submission readback is owner scoped and intent cannot change',
          get(ride_receipt,other)[0]==404 and get(ride_receipt)[0]==401 and
          call(url,rides,'POST',{**keyed_ride,'pickupAddress':'عنوان مختلف'},token(customer))[0]==409)
    st,cancelled_ride=call(url,f"/mobility/rides/{original_ride['id']}/cancel",'POST',{'revision':1},token(customer))
    check('ride replay returns the current original receipt after cancellation',
          st==200 and call(url,rides,'POST',keyed_ride,token(customer))==(201,cancelled_ride) and
          get(ride_receipt,customer)==(200,cancelled_ride))
    return
   if mode=='pickup-upgrade':
    stage='v71 historical branch checkout before upgrade'
    branch='d9720000-0000-4000-8000-000000000001'
    store=f'/stores/{f_store_id}'
    path=store+'/branches/'+branch
    assert call(url,path,'PUT',{'name':'فرع قبل الترقية','address':'شارع قبل الترقية 1','serviceAreaId':f_zone['id'],'enabled':True,'pickupPublic':True,'revision':'0'},token(a[1]))[0]==200
    payload={'requestId':'d9720000-0000-4000-8000-000000000002','storeId':f_store_id,'handoverMethod':'pickup',
       'pickupSelection':{'branchId':branch,'revision':'1'},'items':[{'itemId':f_item['id'],'quantity':1}]}
    st,original=call(url,'/orders','POST',payload,token(b[1]))
    assert st==200
    order_id=original['id']
    scope=f"{store}/items/{f_item['id']}/stock/locations"
    stock=sql(f"SELECT r.stock_id FROM inventory.reservations r JOIN inventory.stock s ON s.id=r.stock_id WHERE r.order_id={order_id} AND s.branch_id IS NULL AND r.state='held'")
    check('v71 branch address order originally held unlocated Stock',original['pickupLocation']['branchId']==branch and bool(stock) and get(scope,a[1])[1]['availableQty']==9)
    stage='v71 branch checkout upgrade and replay'
    check('v72 migration succeeds on active historical branch checkout',migrate('72').returncode==0 and version()=='72')
    check('historical branch checkout replays the same immutable result although branch Stock is empty',call(url,'/orders','POST',payload,token(b[1]))==(200,original) and
        call(url,'/orders','POST',{**payload,'requestId':'d9720000-0000-4000-8000-000000000003'},token(b[1]))[0]==409 and
        sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={order_id} AND kind='reserve'")=='1')
    check('upgrade preserves original allocation and cancellation restores only that original unlocated Stock',
       sql(f"SELECT stock_id::text||':'||catalog_stock_id::text FROM commerce.order_items WHERE order_id={order_id}")==stock+':'+stock and
       call(url,f"/orders/{order_id}/cancel",'POST',{'revision':original['revision']},token(b[1]))[0]==200 and
       get(scope,a[1])[1]['availableQty']==10 and get(scope,a[1])[1]['branches'][0]['availableQty']==0 and
       sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={order_id} AND kind='release' AND stock_id='{stock}'")=='1')
    return
   if mode=='captain-payout':
    stage='synthetic Captain payout qualification'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('captain-payout requires BTHWANI_BROWSER=1')
    sys.path.insert(0,str(JOURNEYS/'contract'))
    from captain_payouts import qualify_captain_payouts
    def restart_payout_provider():
     docker('restart',tag+'-payments')
     wait(lambda:call(provider_url,'/health')[0]==200)
    qualify_captain_payouts(url,role_origins,a,b,c,f_store_id,f_zone,f_item,
      call,get,sql,check,token,register,credit_fixture,seed_legacy_item,provider_url,provider_admin,
      restart_payout_provider)
    return
   if mode=='captain-earnings':
    stage='synthetic Captain earnings qualification'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('captain-earnings requires BTHWANI_BROWSER=1')
    sys.path.insert(0,str(JOURNEYS/'contract'))
    from captain_earnings import qualify_captain_earnings
    qualify_captain_earnings(url,role_origins,a,b,c,f_store_id,f_zone,f_item,
      call,get,sql,check,token,register,credit_fixture,seed_legacy_item)
    return
   if mode=='merchant-payout':
    stage='synthetic Merchant payout fixtures'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('merchant-payout requires BTHWANI_BROWSER=1')
    delegate=register(4); reviewer=register(5); customer=register(6)
    sql(f"INSERT INTO identity.people VALUES (4),(5),(6); INSERT INTO identity.identity_links VALUES ('{delegate[0]}',4),('{reviewer[0]}',5),('{customer[0]}',6); INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (4,10); INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active'),(5,5,'active'); INSERT INTO finance.synthetic_payout_reviewers(person_id) VALUES (1),(5); INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (5)")
    wallet='23700000-0000-4000-8000-000000000001'
    sql(f"INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES ('synthetic-a','{wallet}',1,101),('synthetic-a','23700000-0000-4000-8000-000000000002',2,102); INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES (101,1,'synthetic-a',0,'{wallet}'),(102,2,'synthetic-a',0,'23700000-0000-4000-8000-000000000002')")
    # Seed a synthetic opening balance in the isolated database as its owner.
    sql("SELECT finance.ensure_account('merchant',101,'available','YER')")
    sql("UPDATE finance.accounts SET balance_minor=100000 WHERE owner_type='merchant' AND owner_id=101 AND account_kind='available' AND currency='YER'")
    sql("UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND revoked_at IS NULL")
    destinations=get('/merchant/payout-destinations',a[1])
    check('active Merchant sees only its approved payout destination',destinations==(200,[{'provider':'synthetic-a','walletReference':wallet,'bindingVersion':0}]))
    def payout_command(amount=100,version=0):
     return {'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','currency':'YER','amountMinor':amount,'bindingVersion':version}
    def payout_request(command,session):
     return call(url,'/merchant/payouts','POST',command,token(session))
    def payout_review(rid,decision,reason='تمت المراجعة',session=None):
     return call(url,'/operator/payouts/'+rid+'/review','POST',{'decision':decision,'reason':reason},token(session or reviewer[1]))
    def payout_reconcile(rid,session=None):
     return call(url,'/operator/payouts/'+rid+'/reconcile','POST',None,token(session or reviewer[1]))
    def available():
     return sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=101 AND account_kind='available' AND currency='YER'")
    def held():
     return sql("SELECT coalesce((SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=101 AND account_kind='payout_escrow' AND currency='YER'),0)")
    sample=payout_command()
    check('delegated Store employee and Customer cannot request or read Merchant payouts',
      payout_request(sample,delegate[1])[0]==403 and payout_request(sample,customer[1])[0]==403 and
      get('/merchant/payout-destinations',delegate[1])[0]==403 and get('/merchant/payouts',customer[1])[0]==403)
    check('ungranted operator cannot read payout queue',get('/operator/payouts',c[1])[0]==403)
    stage='Merchant payout browser'
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/merchant-payout-browser.cjs'],
      input=json.dumps([role_origins['merchant'],role_origins['operator'],a[2:],reviewer[2:],a[0],provider_url,provider_admin,wallet,c[2:]]),
      text=True,timeout=180,check=True)
    confirmed_id=sql("SELECT request_id FROM finance.synthetic_merchant_payouts WHERE merchant_id=101 AND amount=300")
    check('browser confirmation and rejection post once and release their holds',
      bool(confirmed_id) and available()=='99700' and held()=='0' and
      sql("SELECT count(*) FROM finance.synthetic_merchant_payout_results WHERE request_id='"+confirmed_id+"' AND status='confirmed'")=='1' and
      sql("SELECT count(*) FROM finance.synthetic_merchant_payout_reviews r JOIN finance.synthetic_merchant_payouts p USING(request_id) WHERE p.merchant_id=101 AND r.decision='rejected'")=='1')
    check('foreign Merchant and requester cannot review or read another payout',
      get('/merchant/payouts/'+confirmed_id,b[1])[0]==404 and get('/merchant/payouts/'+confirmed_id,delegate[1])[0]==403 and
      payout_review(confirmed_id,'reject',session=a[1])[0]==403)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),JOURNEYS/'contract/merchant-payout',
       P/'contracts/http/openapi.json',{'baseUrl':url,'requestId':confirmed_id,'tokenOperator':reviewer[1],
       'tokenMerchant':a[1],'tokenForeign':b[1]},check)
    else: print('NOT RUN optional Merchant payout Postman checks (BTHWANI_POSTMAN unset)',flush=True)
    stage='Merchant payout failure and original destination'
    failure=payout_command(200); status,receipt=payout_request(failure,a[1]); fid=failure['requestId']
    check('payout reserves once and replays identical intent',status==200 and receipt['status']=='pending' and
      payout_request(failure,a[1])==(200,receipt) and available()=='99500' and held()=='200')
    check('changed payout intent and self review are denied',
      payout_request({**failure,'amountMinor':201},a[1])[0]==409 and payout_review(fid,'approve',session=a[1])[0]==403)
    check('unapproved payout cannot dispatch',payout_reconcile(fid)[0]==409)
    check('payout approval records authorization without dispatch',payout_review(fid,'approve')[1]['status']=='approved' and held()=='200')
    replacement='23700000-0000-4000-8000-000000000003'; wid=str(uuidlib.uuid4())
    status,change=call(url,'/merchant/wallet-changes','POST',
      {'requestId':wid,'provider':'synthetic-a','walletReference':replacement},token(a[1]))
    proof={'requestId':wid,'provider':'synthetic-a','walletReference':replacement,'ownerSubject':a[0],
      'proofId':str(uuidlib.uuid4()),'status':'verified',
      'expiresAt':(datetimelib.datetime.now(datetimelib.timezone.utc)+datetimelib.timedelta(minutes=5)).isoformat().replace('+00:00','Z')}
    check('wallet replacement approved after payout capture',status==200 and
      call(provider_url,'/admin/ownership','POST',proof,{'Authorization':'Bearer '+provider_admin})[0]==200 and
      call(url,'/operator/merchant-wallet-changes/'+wid+'/review','POST',{'decision':'approve','reason':'تم التحقق'},token(reviewer[1]))[0]==200)
    check('stale payout destination rejected',payout_request(payout_command(1,0),a[1])[0]==409)
    check('provider pending retains reservation and captured destination',
      payout_reconcile(fid)[1]['status']=='approved' and held()=='200' and
      call(provider_url,'/payouts/'+fid,headers={'Authorization':'Bearer '+provider_payout})[1]['walletReference']==wallet)
    result={'provider':'synthetic-a','reference':fid,'walletReference':wallet,'ownerSubject':a[0],
      'amountMinor':200,'currency':'YER','status':'failed'}
    check('confirmed failure releases once and replays',
      call(provider_url,'/admin/payouts','POST',result,{'Authorization':'Bearer '+provider_admin})[0]==200 and
      payout_reconcile(fid)[1]['status']=='failed' and payout_reconcile(fid)[1]['status']=='failed' and
      available()=='99700' and held()=='0')
    stage='Merchant payout concurrent reservation'
    commands=[payout_command(80000,1) for _ in range(2)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(lambda command:payout_request(command,a[1]),commands))
    check('concurrent payouts cannot reserve more than available',sorted(st for st,_ in results)==[200,409] and
      available()=='19700' and held()=='80000')
    winner=commands[next(i for i,(st,_) in enumerate(results) if st==200)]['requestId']
    check('rejection releases the concurrent reservation',payout_review(winner,'reject')[1]['status']=='rejected' and
      available()=='99700' and held()=='0')
    check('payout journals are balanced and have one hold per request',
      sql("SELECT count(*) FROM (SELECT j.id FROM finance.journal_entries j JOIN finance.postings p ON p.entry_id=j.id WHERE j.reference_type IN ('payout_hold','payout_release','payout_settle') GROUP BY j.id HAVING sum(p.amount_minor)<>0 OR count(*)<>2) bad")=='0' and
      sql("SELECT count(*) FROM finance.synthetic_merchant_payouts WHERE merchant_id=101")== '4')
    return
   if mode=='merchant-wallet-ownership':
    stage='synthetic Merchant wallet ownership fixtures'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('merchant-wallet-ownership requires BTHWANI_BROWSER=1')
    delegate=register(4); reviewer=register(5); customer=register(6)
    sql(f"INSERT INTO identity.people VALUES (4),(5),(6); INSERT INTO identity.identity_links VALUES ('{delegate[0]}',4),('{reviewer[0]}',5),('{customer[0]}',6); INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (4,10); INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active'),(5,5,'active'); INSERT INTO finance.synthetic_wallet_reviewers(person_id,enabled) VALUES (1,true),(5,true)")
    sql("INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES ('synthetic-a','23500000-0000-4000-8000-000000000001',1,101),('synthetic-b','23500000-0000-4000-8000-000000000002',1,101),('synthetic-a','23500000-0000-4000-8000-000000000003',2,102); INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES (101,1,'synthetic-a',0,'23500000-0000-4000-8000-000000000001'),(101,1,'synthetic-b',0,'23500000-0000-4000-8000-000000000002'),(102,2,'synthetic-a',0,'23500000-0000-4000-8000-000000000003')")
    # An active Merchant can manage the account wallet without any Store access.
    sql("UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND revoked_at IS NULL")
    ledger=lambda:sql("SELECT (SELECT count(*) FROM finance.journal_entries)::text||':'||(SELECT count(*) FROM finance.postings)::text")
    before=ledger()
    sample={'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','walletReference':'55555555-5555-4555-8555-555555555555'}
    check('delegated Store employee and Customer cannot request Merchant ownership changes',
      call(url,'/merchant/wallet-changes','POST',sample,token(delegate[1]))[0]==403 and
      call(url,'/merchant/wallet-changes','POST',sample,token(customer[1]))[0]==403)
    check('delegated Store employee cannot read Merchant ownership list',get('/merchant/wallet-changes',delegate[1])[0]==403)
    stage='Merchant ownership browser'
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/merchant-wallet-ownership-browser.cjs'],
      input=json.dumps([role_origins['merchant'],role_origins['operator'],a[2:],reviewer[2:],a[0],provider_url,provider_admin]),
      text=True,timeout=150,check=True)
    approved_id=sql("SELECT request_id FROM finance.synthetic_merchant_wallet_change_requests WHERE merchant_id=101 AND wallet_ref='55555555-5555-4555-8555-555555555555'")
    rejected_id=sql("SELECT request_id FROM finance.synthetic_merchant_wallet_change_requests WHERE merchant_id=101 AND wallet_ref='66666666-6666-4666-8666-666666666666'")
    check('Merchant approval and rejection persist with one new version',
      bool(approved_id) and bool(rejected_id) and sql("SELECT count(*) FROM finance.synthetic_merchant_wallet_versions WHERE merchant_id=101 AND provider='synthetic-a' AND version>0")=='1')
    check('foreign Merchant, delegate and Customer cannot read owner receipt',
      get('/merchant/wallet-changes/'+approved_id,b[1])[0]==404 and
      get('/merchant/wallet-changes/'+approved_id,delegate[1])[0]==403 and
      get('/merchant/wallet-changes/'+approved_id,customer[1])[0]==403)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
       JOURNEYS/'contract/merchant-wallet-ownership',P/'contracts/http/openapi.json',
       {'baseUrl':url,'requestId':approved_id,'tokenOperator':reviewer[1],'tokenMerchant':a[1],'tokenForeign':b[1]},check)
    else:
     print('NOT RUN optional Merchant wallet ownership Postman checks (BTHWANI_POSTMAN unset)',flush=True)
    review_path='/operator/merchant-wallet-changes/'+approved_id+'/review'
    check('requester cannot review own request despite Finance grant',
      call(url,review_path,'POST',{'decision':'reject','reason':'قرار ذاتي'},token(a[1]))[0]==403)
    check('ungranted operator cannot list or review Merchant changes',
      get('/operator/merchant-wallet-changes',c[1])[0]==403 and
      call(url,review_path,'POST',{'decision':'reject','reason':'غير مصرح'},token(c[1]))[0]==403)
    decision={'decision':'approve','reason':'تم التحقق من ملكية المحفظة'}
    replay=call(url,review_path,'POST',decision,token(reviewer[1]))
    check('Merchant approval replay is durable and conflicting decision rejected',
      replay[0]==200 and replay[1]['status']=='approved' and replay[1]['merchantId']==101 and
      call(url,review_path,'POST',{'decision':'reject','reason':'قرار مختلف'},token(reviewer[1]))[0]==409)
    stage='Merchant ownership concurrent request and proof validation'
    commands=[{'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','walletReference':str(uuidlib.uuid4())} for _ in range(2)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(lambda command:call(url,'/merchant/wallet-changes','POST',command,token(a[1])),commands))
    check('concurrent Merchant requests admit exactly one pending change',sorted(status for status,_ in results)==[200,409])
    command=commands[next(i for i,(status,_) in enumerate(results) if status==200)]
    request_id=command['requestId']; path='/operator/merchant-wallet-changes/'+request_id+'/review'
    proof={'requestId':request_id,'provider':'synthetic-a','walletReference':command['walletReference'],
      'ownerSubject':b[0],'proofId':str(uuidlib.uuid4()),'status':'verified',
      'expiresAt':(datetimelib.datetime.now(datetimelib.timezone.utc)+datetimelib.timedelta(minutes=5)).isoformat().replace('+00:00','Z')}
    seed_proof=lambda value:call(provider_url,'/admin/ownership','POST',value,{'Authorization':'Bearer '+provider_admin})
    review=lambda decision,reason:call(url,path,'POST',{'decision':decision,'reason':reason},token(reviewer[1]))
    check('wrong owner provider proof cannot approve Merchant change',seed_proof(proof)[0]==200 and review('approve','تحقق')[0] in (400,409))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     decisions=list(pool.map(lambda _:review('reject','تعذّر إثبات الملكية'),range(2)))
    check('concurrent Merchant decisions replay one result',
      decisions[0][0]==200 and decisions[0]==decisions[1] and decisions[0][1]['status']=='rejected' and
      sql(f"SELECT count(*) FROM finance.synthetic_merchant_wallet_change_decisions WHERE request_id='{request_id}'")=='1')
    check('Merchant wallet changes never post ledger entries',ledger()==before)
    return
   if mode=='captain-wallet-ownership':
    stage='synthetic Captain wallet ownership fixtures'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('captain-wallet-ownership requires BTHWANI_BROWSER=1')
    delegate=register(4); reviewer=register(5); customer=register(6)
    sql(f"INSERT INTO identity.people VALUES (4),(5),(6); INSERT INTO identity.identity_links VALUES ('{delegate[0]}',4),('{reviewer[0]}',5),('{customer[0]}',6); INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (4,10); INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active'),(5,5,'active'); INSERT INTO finance.synthetic_wallet_reviewers(person_id,enabled) VALUES (1,true),(5,true)")
    sql("INSERT INTO fulfillment.captains(person_id,active) VALUES (1,true),(2,true); INSERT INTO finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id) VALUES ('synthetic-a','23600000-0000-4000-8000-000000000001',1),('synthetic-b','23600000-0000-4000-8000-000000000002',1),('synthetic-a','23600000-0000-4000-8000-000000000003',2); INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES (1,'synthetic-a',0,'23600000-0000-4000-8000-000000000001'),(1,'synthetic-b',0,'23600000-0000-4000-8000-000000000002'),(2,'synthetic-a',0,'23600000-0000-4000-8000-000000000003')")
    # Captain admission alone grants access to the wallet.
    ledger=lambda:sql("SELECT (SELECT count(*) FROM finance.journal_entries)::text||':'||(SELECT count(*) FROM finance.postings)::text")
    before=ledger()
    sample={'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','walletReference':'55555555-5555-4555-8555-555555555555'}
    check('Store employee and Customer cannot request Captain ownership changes',
      call(url,'/captain/wallet-changes','POST',sample,token(delegate[1]))[0]==403 and
      call(url,'/captain/wallet-changes','POST',sample,token(customer[1]))[0]==403)
    check('Store employee cannot read Captain ownership list',get('/captain/wallet-changes',delegate[1])[0]==403)
    stage='Captain ownership browser'
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/captain-wallet-ownership-browser.cjs'],
      input=json.dumps([role_origins['captain'],role_origins['operator'],a[2:],reviewer[2:],a[0],provider_url,provider_admin]),
      text=True,timeout=150,check=True)
    approved_id=sql("SELECT request_id FROM finance.synthetic_captain_wallet_change_requests WHERE person_id=1 AND wallet_ref='55555555-5555-4555-8555-555555555555'")
    rejected_id=sql("SELECT request_id FROM finance.synthetic_captain_wallet_change_requests WHERE person_id=1 AND wallet_ref='66666666-6666-4666-8666-666666666666'")
    check('Captain approval and rejection persist with one new version',
      bool(approved_id) and bool(rejected_id) and sql("SELECT count(*) FROM finance.synthetic_captain_wallet_versions WHERE person_id=1 AND provider='synthetic-a' AND version>0")=='1')
    check('foreign Captain, delegate and Customer cannot read owner receipt',
      get('/captain/wallet-changes/'+approved_id,b[1])[0]==404 and
      get('/captain/wallet-changes/'+approved_id,delegate[1])[0]==403 and
      get('/captain/wallet-changes/'+approved_id,customer[1])[0]==403)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
       JOURNEYS/'contract/captain-wallet-ownership',P/'contracts/http/openapi.json',
       {'baseUrl':url,'requestId':approved_id,'tokenOperator':reviewer[1],'tokenCaptain':a[1],'tokenForeign':b[1]},check)
    else:
     print('NOT RUN optional Captain wallet ownership Postman checks (BTHWANI_POSTMAN unset)',flush=True)
    review_path='/operator/captain-wallet-changes/'+approved_id+'/review'
    check('requester cannot review own request despite Finance grant',
      call(url,review_path,'POST',{'decision':'reject','reason':'قرار ذاتي'},token(a[1]))[0]==403)
    check('ungranted operator cannot list or review Captain changes',
      get('/operator/captain-wallet-changes',c[1])[0]==403 and
      call(url,review_path,'POST',{'decision':'reject','reason':'غير مصرح'},token(c[1]))[0]==403)
    decision={'decision':'approve','reason':'تم التحقق من ملكية المحفظة'}
    replay=call(url,review_path,'POST',decision,token(reviewer[1]))
    check('Captain approval replay is durable and conflicting decision rejected',
      replay[0]==200 and replay[1]['status']=='approved' and replay[1]['personId']==1 and
      call(url,review_path,'POST',{'decision':'reject','reason':'قرار مختلف'},token(reviewer[1]))[0]==409)
    stage='Captain ownership concurrent request and proof validation'
    commands=[{'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','walletReference':str(uuidlib.uuid4())} for _ in range(2)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(lambda command:call(url,'/captain/wallet-changes','POST',command,token(a[1])),commands))
    check('concurrent Captain requests admit exactly one pending change',sorted(status for status,_ in results)==[200,409])
    command=commands[next(i for i,(status,_) in enumerate(results) if status==200)]
    request_id=command['requestId']; path='/operator/captain-wallet-changes/'+request_id+'/review'
    proof={'requestId':request_id,'provider':'synthetic-a','walletReference':command['walletReference'],
      'ownerSubject':b[0],'proofId':str(uuidlib.uuid4()),'status':'verified',
      'expiresAt':(datetimelib.datetime.now(datetimelib.timezone.utc)+datetimelib.timedelta(minutes=5)).isoformat().replace('+00:00','Z')}
    seed_proof=lambda value:call(provider_url,'/admin/ownership','POST',value,{'Authorization':'Bearer '+provider_admin})
    review=lambda decision,reason:call(url,path,'POST',{'decision':decision,'reason':reason},token(reviewer[1]))
    check('wrong owner provider proof cannot approve Captain change',seed_proof(proof)[0]==200 and review('approve','تحقق')[0] in (400,409))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     decisions=list(pool.map(lambda _:review('reject','تعذّر إثبات الملكية'),range(2)))
    check('concurrent Captain decisions replay one result',
      decisions[0][0]==200 and decisions[0]==decisions[1] and decisions[0][1]['status']=='rejected' and
      sql(f"SELECT count(*) FROM finance.synthetic_captain_wallet_change_decisions WHERE request_id='{request_id}'")=='1')
    check('Captain wallet changes never post ledger entries',ledger()==before)
    return
   if mode=='wallet-ownership':
    stage='synthetic wallet ownership authority and historical transfer fixtures'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('wallet-ownership requires BTHWANI_BROWSER=1')
    reviewer=register(4)
    sql(f"INSERT INTO identity.people VALUES (4); INSERT INTO identity.identity_links VALUES ('{reviewer[0]}',4); INSERT INTO operators.operators(id,person_id,state) VALUES (4,4,'active'); INSERT INTO finance.synthetic_wallet_reviewers(person_id,enabled) VALUES (4,true)")
    old_reference='23400000-0000-4000-8000-000000000001'
    new_old_reference='23400000-0000-4000-8000-000000000002'
    new_reference='23400000-0000-4000-8000-000000000003'
    new_wallet='55555555-5555-4555-8555-555555555555'
    reconcile=lambda reference:call(url,'/operator/wallets/reconcile','POST',{'provider':'synthetic-a','reference':reference},token(c[1]))
    check('historical pending transfer seeded',seed_transfer(old_reference,2,100,fee=2,status='pending')[0]==200)
    st,original=reconcile(old_reference)
    check('historical transfer captured before wallet change',st==200 and original['status']=='pending')
    stage='wallet ownership browser and scoped authority'
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/wallet-ownership-browser.cjs'],
      input=json.dumps([role_origins['customer'],role_origins['operator'],b[2:],reviewer[2:],b[0],provider_url,provider_admin]),
      text=True,timeout=150,check=True)
    approved_id=sql("SELECT request_id FROM finance.synthetic_wallet_change_requests WHERE person_id=2 AND wallet_ref='55555555-5555-4555-8555-555555555555'")
    rejected_id=sql("SELECT request_id FROM finance.synthetic_wallet_change_requests WHERE person_id=2 AND wallet_ref='66666666-6666-4666-8666-666666666666'")
    check('approval and rejection persist with one new wallet version',
      bool(approved_id) and bool(rejected_id) and
      sql("SELECT count(*) FROM finance.synthetic_customer_wallet_versions WHERE person_id=2 AND provider='synthetic-a' AND wallet_ref='55555555-5555-4555-8555-555555555555'")=='1')
    check('foreign customer cannot read or replay the request',
      get('/me/wallet-changes/'+approved_id,a[1])[0]==404 and
      call(url,'/me/wallet-changes','POST',{'requestId':approved_id,'provider':'synthetic-a','walletReference':new_wallet},token(a[1]))[0] in (403,409))
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
       JOURNEYS/'contract/wallet-ownership',P/'contracts/http/openapi.json',
       {'baseUrl':url,'requestId':approved_id,'tokenOperator':reviewer[1],'tokenCustomer':b[1],'tokenForeign':a[1]},check)
    else:
     print('NOT RUN optional wallet ownership Postman contract checks (BTHWANI_POSTMAN unset)',flush=True)
    review_path='/operator/wallet-changes/'+approved_id+'/review'
    check('ungranted operator cannot list or review ownership changes',
      get('/operator/wallet-changes',c[1])[0]==403 and
      call(url,review_path,'POST',{'decision':'approve','reason':'تم التحقق من ملكية المحفظة'},token(c[1]))[0]==403)
    decision={'decision':'approve','reason':'تم التحقق من ملكية المحفظة'}
    replay=call(url,review_path,'POST',decision,token(reviewer[1]))
    check('recorded approval replays without provider proof or another version',
      replay[0]==200 and replay[1]['status']=='approved' and
      call(url,review_path,'POST',{'decision':'reject','reason':'قرار مختلف'},token(reviewer[1]))[0]==409 and
      sql("SELECT count(*) FROM finance.synthetic_customer_wallet_versions WHERE person_id=2 AND provider='synthetic-a'")=='1')
    stage='retired and new wallet transfer qualification'
    check('previously captured transfer can settle after retirement',
      seed_transfer(old_reference,2,100,fee=2,status='confirmed')[0]==200 and
      reconcile(old_reference)[1]['status']=='confirmed')
    check('new transfer to retired wallet rejected',
      seed_transfer(new_old_reference,2,200,fee=4)[0]==200 and reconcile(new_old_reference)[0]==409)
    evidence={'provider':'synthetic-a','reference':new_reference,'walletReference':new_wallet,
      'status':'confirmed','currency':'YER','grossMinor':300,'feeMinor':6,'netMinor':294}
    check('new approved wallet accepts transfer',
      call(provider_url,'/admin/transfers','POST',evidence,{'Authorization':'Bearer '+provider_admin})[0]==200 and
      reconcile(new_reference)[1]['status']=='confirmed' and
      sql("SELECT count(*) FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id WHERE e.reference_type='topup' AND e.reference_id=2")!='0')
    check('financial postings remain balanced',
      sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad")=='0')
    stage='concurrent wallet requests and provider proof validation'
    commands=[{'requestId':str(uuidlib.uuid4()),'provider':'synthetic-a','walletReference':str(uuidlib.uuid4())} for _ in range(2)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(lambda command:call(url,'/me/wallet-changes','POST',command,token(b[1])),commands))
    check('concurrent requests admit exactly one pending change',sorted(status for status,_ in results)==[200,409])
    command=commands[next(i for i,(status,_) in enumerate(results) if status==200)]
    request_id=command['requestId']
    path='/operator/wallet-changes/'+request_id+'/review'
    proof={'requestId':request_id,'provider':'synthetic-a','walletReference':command['walletReference'],
      'ownerSubject':a[0],'proofId':str(uuidlib.uuid4()),'status':'pending',
      'expiresAt':(datetimelib.datetime.now(datetimelib.timezone.utc)+datetimelib.timedelta(minutes=5)).isoformat().replace('+00:00','Z')}
    seed_proof=lambda value:call(provider_url,'/admin/ownership','POST',value,{'Authorization':'Bearer '+provider_admin})
    review=lambda decision,reason:call(url,path,'POST',{'decision':decision,'reason':reason},token(reviewer[1]))
    check('pending provider proof cannot approve',seed_proof(proof)[0]==200 and review('approve','تحقق')[0]==409)
    proof['status']='verified'
    check('proof for a different subject cannot approve',seed_proof(proof)[0]==200 and review('approve','تحقق')[0] in (400,409))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     decisions=list(pool.map(lambda _:review('reject','تعذّر إثبات الملكية'),range(2)))
    check('concurrent identical decisions replay one durable result',
      decisions[0][0]==200 and decisions[0]==decisions[1] and decisions[0][1]['status']=='rejected' and
      sql(f"SELECT count(*) FROM finance.synthetic_wallet_change_decisions WHERE request_id='{request_id}'")=='1')
    check('conflicting decision cannot replace recorded result',review('reject','سبب مختلف')[0]==409)
    return
   if mode=='wallet-recovery':
    stage='focused wallet credit recovery through Chrome reload'
    for suffix,gross,fee,outcome in [(1,250,5,'confirmed'),(2,300,6,'pending'),(3,400,8,'failed')]:
     reference=f'23300000-0000-4000-8000-{suffix:012d}'
     check('synthetic provider transfer '+outcome,seed_transfer(reference,2,gross,fee=fee,status=outcome)[0]==200)
    second_operator=register(4)
    sql(f"INSERT INTO identity.people VALUES (4); INSERT INTO identity.identity_links VALUES ('{second_operator[0]}',4); INSERT INTO operators.operators(id,person_id,state) VALUES (4,4,'active')")
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--wallet-recovery'],input=json.dumps([url,c[2:],None,2,second_operator[2:]]),text=True,timeout=95,check=True)
    references=[f'23300000-0000-4000-8000-{n:012d}' for n in (1,2,3)]
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'support/wallet-receipt-browser.cjs'],
      input=json.dumps([role_origins['customer'],b[2:],a[2:],{'provider':'synthetic-a',
       'reference':references[0],'pendingReference':references[1],'failedReference':references[2]}]),
      text=True,timeout=95,check=True)
    if os.environ.get('BTHWANI_POSTMAN'):
     run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
       JOURNEYS/'contract/wallet-confirmation',P/'contracts/http/openapi.json',
       {'baseUrl':url,'tokenOperator':c[1],'tokenCustomer':b[1],'tokenForeign':a[1]},check)
    else:
     print('NOT RUN optional wallet Postman contract checks (BTHWANI_POSTMAN unset)',flush=True)
    st,wallet=get('/wallet',b[1])
    check('recovered top-up credits the exact amount once',st==200 and len(wallet)==1 and wallet[0]['balanceMinor']==250 and sql("SELECT count(*) FROM finance.journal_entries WHERE reference_type='topup' AND reference_id=2")=='1')
    check('wallet credit remains balanced after browser reload and replay',sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad")=='0')
    reconcile=lambda provider,ref:call(url,'/operator/wallets/reconcile','POST',
      {'provider':provider,'reference':ref},token(c[1]))
    original=reconcile('synthetic-a',references[0])
    postings=sql('SELECT count(*) FROM finance.postings')
    docker('restart',tag+'-payments')
    wait(lambda:call(provider_url,'/health')[0]==200)
    check('terminal receipt survives provider restart without reposting',
      original[0]==200 and reconcile('synthetic-a',references[0])==original and
      sql('SELECT count(*) FROM finance.postings')==postings)
    check('unavailable pending transfer remains unknown after restart',reconcile('synthetic-a',references[1])[0]==404)
    check('pending transfer can be restored under its original reference',
      seed_transfer(references[1],2,300,fee=6,status='pending')[0]==200)
    fault={'provider':'synthetic-a','reference':references[1],'unavailable':True}
    check('synthetic read fault is authorized and scheduled',
      call(provider_url,'/admin/read-faults','POST',fault,{'Authorization':'Bearer '+provider_admin})[0]==200)
    check('provider outage preserves the original reference without posting',
      reconcile('synthetic-a',references[1])[0]==503 and sql('SELECT count(*) FROM finance.postings')==postings)
    check('pending transfer may be reseeded and reconciled without posting',
      seed_transfer(references[1],2,300,fee=6,status='pending')[0]==200 and
      reconcile('synthetic-a',references[1])[1]['status']=='pending' and sql('SELECT count(*) FROM finance.postings')==postings)
    b_reference='23300000-0000-4000-8000-000000000004'
    check('second provider transfer seeded',seed_transfer(b_reference,1,600,fee=12,provider='synthetic-b')[0]==200)
    st,b_receipt=reconcile('synthetic-b',b_reference)
    receipt_path='/me/wallet-topups/synthetic-b/'+b_reference
    check('second provider protocol reconciles and reads only for its owner',
      st==200 and b_receipt['grossMinor']==600 and b_receipt['feeMinor']==12 and b_receipt['netMinor']==588 and
      get(receipt_path,a[1])==(200,b_receipt) and get(receipt_path,b[1])[0]==404 and
      reconcile('synthetic-b',b_reference)==(200,b_receipt))
   elif mode in ('live-location','mission-history'):
    stage='focused authorized live delivery location'
    check('synthetic Captain admitted',call(url,'/operator/captains/3','PUT',{'active':True},token(c[1]))[0]==200)
    check('synthetic Captain available',call(url,'/captain/availability','PUT',{'revision':'1','minutes':60},token(c[1]))[0]==200)
    check('synthetic Customer funded',credit_fixture({'requestId':'b1020000-0000-4000-8000-000000000001','personId':2,'amountMinor':10000 if mode=='mission-history' else 1000,'currency':'YER'},token(c[1]))[0]==200)
    if mode=='mission-history':
     status,f_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':'b1050000-0000-4000-8000-000000000001','title':'صنف سجل المهام','unit':'وحدة','priceMinor':250,'currency':'YER','stockQty':30,'available':True},token(a[1]))
     check('synthetic history stock created',status==200)
    status,order=call(url,'/orders','POST',{'requestId':'b1020000-0000-4000-8000-000000000002','storeId':f_store_id,'handoverMethod':'delivery','deliverySource':'bthwani','deliveryDestination':{'serviceAreaId':f_zone['id'],'address':'شارع الاختبار','recipientName':'اختبار'},'items':[{'itemId':f_item['id'],'quantity':1}]},token(b[1]))
    check('synthetic delivery created',status==200)
    oid=order['id']
    check('synthetic delivery paid',pay_order(call,url,oid,'b1020000-0000-4000-8000-000000000003',token(b[1]))[0]==200)
    def step(action,rev):
     return call(url,f'/stores/{f_store_id}/orders/{oid}/transition','POST',{'action':action,'revision':str(rev)},token(a[1]))
    def delivery(who,action,rev):
     return call(url,f'/orders/{oid}/delivery','POST',{'action':action,'revision':str(rev)},token(who[1]))
    check('delivery prepared',step('accept',1)[0]==200 and step('mark_ready',2)[0]==200)
    check('Customer requests and Captain claims',delivery(b,'request',3)[0]==200 and delivery(c,'claim',4)[0]==200)
    check('Merchant authorizes pickup',step('authorize',5)[0]==200)
    if mode=='mission-history':
     history='/captain/mission-history'
     check('uncompleted missions do not appear in history',get(history,c[1])==(200,{'items':[],'more':False}))
     check('assigned Captain picks up',delivery(c,'pickup',6)[0]==200)
     task=get('/orders/deliveries',c[1])[1][0]
     status,_=call(url,f'/orders/{oid}/delivery','POST',{'action':'receive','revision':'7','handoffCode':task['handoffCode']},token(b[1]))
     check('Customer confirms delivery',status==200)
     status,page=get(history,c[1])
     check('history contains only the Captain receipt projection',status==200 and not page['more'] and len(page['items'])==1 and
       set(page['items'][0])=={'orderId','storeId','completedAt'} and page['items'][0]['orderId']==oid and page['items'][0]['storeId']==f_store_id)
     check('history is scoped and cursors are exclusive',get(history,a[1])==(200,{'items':[],'more':False}) and
       get(history,b[1])==(200,{'items':[],'more':False}) and call(url,history)[0]==401 and
       get(history+'?before='+str(oid),c[1])==(200,{'items':[],'more':False}))
     check('invalid history cursors are rejected',all(get(history+'?before='+v,c[1])[0]==400 for v in ('0','invalid','','01','1&before=2')))
     for i in range(20):
      def request_id(n):return f'b1050000-0000-4000-8000-{n:012d}'
      status,extra=call(url,'/orders','POST',{'requestId':request_id(2+i*2),'storeId':f_store_id,'handoverMethod':'delivery','deliverySource':'bthwani','deliveryDestination':{'serviceAreaId':f_zone['id'],'address':'شارع الاختبار','recipientName':'اختبار'},'items':[{'itemId':f_item['id'],'quantity':1}]},token(b[1]))
      assert status==200
      extra_id=extra['id']
      assert pay_order(call,url,extra_id,request_id(3+i*2),token(b[1]))[0]==200
      def extra_step(action,rev):
       return call(url,f'/stores/{f_store_id}/orders/{extra_id}/transition','POST',{'action':action,'revision':str(rev)},token(a[1]))[0]
      def extra_delivery(who,action,rev):
       return call(url,f'/orders/{extra_id}/delivery','POST',{'action':action,'revision':str(rev)},token(who[1]))[0]
      assert extra_step('accept',1)==extra_step('mark_ready',2)==200
      assert extra_delivery(b,'request',3)==extra_delivery(c,'claim',4)==extra_step('authorize',5)==extra_delivery(c,'pickup',6)==200
      proof=get('/orders/deliveries',c[1])[1][0]['handoffCode']
      assert call(url,f'/orders/{extra_id}/delivery','POST',{'action':'receive','revision':'7','handoffCode':proof},token(b[1]))[0]==200
     status,first_page=get(history,c[1])
     status2,older=get(history+'?before='+str(first_page['items'][-1]['orderId']),c[1])
     check('history pages are bounded and exclusive across completed deliveries',status==status2==200 and first_page['more'] and
       len(first_page['items'])==20 and not older['more'] and len(older['items'])==1 and older['items'][0]['orderId']==oid and
       all(row['orderId']>older['items'][0]['orderId'] for row in first_page['items']))
     if os.environ.get('BTHWANI_BROWSER')=='1':
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/captain-history-browser.cjs'],input=json.dumps([url,c[2:],first_page['items'][0]['orderId'],f_store_id,oid]),text=True,timeout=80,check=True)
      check('Captain history browser shows authorized receipt',True)
      sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/captain-directions-browser.cjs'],input=json.dumps([url,c[2:]]),text=True,timeout=80,check=True)
      check('Captain directions require confirmation before synthetic map handoff',True)
     check('revoked Captain cannot read completed history',call(url,'/operator/captains/3','PUT',{'active':False},token(c[1]))[0]==200 and
       get(history,c[1])==(200,{'items':[],'more':False}))
     return
    path=f'/delivery-locations/{oid}'
    key='b1020000-0000-4000-8000-000000000004'
    point={'sessionId':key,'latitude':12.8,'longitude':45.0}
    check('location unavailable before consent',get(path,b[1])[0]==404 and call(url,path,'PUT',point,token(c[1]))[0]==404)
    check('only assigned Captain may start sharing',call(url,path,'POST',{'sessionId':key},token(a[1]))[0]==404 and call(url,path,'POST',{'sessionId':key},token(c[1]))[0]==200)
    check('assigned Captain writes location',call(url,path,'PUT',point,token(c[1]))[0]==200)
    status,location=get(path,b[1])
    check('only owning Customer can read location',status==200 and location['latitude']==12.8 and location['longitude']==45.0 and get(path,a[1])[0]==404 and get(path,c[1])[0]==404 and call(url,path)[0]==401)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/live-location-browser.cjs'],input=json.dumps([url,b[2:],oid]),text=True,timeout=80,check=True)
     check('Customer tracking shows and hides authorized location',True)
    newer='b1020000-0000-4000-8000-000000000005'
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     start_new=pool.submit(call,url,path,'POST',{'sessionId':newer},token(c[1]))
     stop_old=pool.submit(call,url,path+'?sessionId='+key,'DELETE',headers=token(c[1]))
     check('new sharing and old stop can race safely',start_new.result()[0]==200 and stop_old.result()[0]==200 and get(path,b[1])[0]==404)
    check('new session writes a fresh point',call(url,path,'PUT',{**point,'sessionId':newer,'latitude':12.9},token(c[1]))[0]==200)
    check('late stop from an older session cannot clear the new point',call(url,path+'?sessionId='+key,'DELETE',headers=token(c[1]))[0]==200 and
      get(path,b[1])[1]['latitude']==12.9 and call(url,path,'PUT',point,token(c[1]))[0]==404)
    check('invalid session stop is rejected without clearing the point',call(url,path+'?sessionId=invalid','DELETE',headers=token(c[1]))[0]==400 and
      call(url,path+'?sessionId=','DELETE',headers=token(c[1]))[0]==400 and
      call(url,path+'?sessionId='+key+'&sessionId='+newer,'DELETE',headers=token(c[1]))[0]==400 and
      call(url,path+'?sessionId=00000000-0000-0000-0000-000000000000','DELETE',headers=token(c[1]))[0]==400 and get(path,b[1])[0]==200)
    sql(f"UPDATE fulfillment.live_locations SET updated_at=clock_timestamp()-interval '91 seconds' WHERE order_id={oid}")
    check('stale location is unavailable',get(path,b[1])[0]==404)
    check('sharing stops and cannot be resumed by an old write',call(url,path+'?sessionId='+newer,'DELETE',headers=token(c[1]))[0]==200 and
      call(url,path+'?sessionId='+newer,'DELETE',headers=token(c[1]))[0]==200 and call(url,path,'PUT',{**point,'sessionId':newer},token(c[1]))[0]==404 and get(path,b[1])[0]==404)
   elif mode=='captain-assignment':
    stage='focused Captain assignment concurrency'
    from captain_assignment import verify
    verify(db,P,check)
   elif mode=='coupon-concurrency':
    stage='focused coupon concurrency'
    from coupon_concurrency import verify
    verify(db,P,check)
   elif mode=='store-index-html':
    stage='initial Customer Store HTML'
    def store_html(store_id,query=''):
     try:
      with urllib.request.urlopen(url+'/store/'+str(store_id)+query,timeout=5) as response:
       return response.status,response.headers,response.read().decode('utf-8')
     except urllib.error.HTTPError as error:
      return error.code,error.headers,error.read().decode('utf-8')
    status,headers,body=store_html(f_store_id,'?campaign=123')
    check('marketplace consent alone never grants external indexing',
      status==200 and headers['X-Robots-Tag']=='noindex,follow' and 'content="noindex,follow"' in body)
    indexing_path=f'/stores/{f_store_id}/search-indexing'
    status,indexing=get(indexing_path,a[1])
    check('search indexing starts disabled and is owner scoped',status==200 and indexing=={'allowed':False,'revision':'1'} and
      get(indexing_path,b[1])[0]==404 and call(url,indexing_path,'PUT',{'allowed':True,'revision':'1'},token(b[1]))[0]==404 and
      call(url,indexing_path,'PUT',{'allowed':True,'revision':'1'})[0]==401)
    check('invalid search preferences never write',
      call(url,indexing_path,'PUT',{'allowed':True,'revision':'01'},token(a[1]))[0]==400 and
      call(url,indexing_path,'PUT',{'allowed':True,'revision':'1','extra':True},token(a[1]))[0]==400 and
      get(indexing_path,a[1])[1]==indexing)
    enable={'allowed':True,'revision':indexing['revision']}
    status,indexing=call(url,indexing_path,'PUT',enable,token(a[1]))
    check('explicit search setting grants indexing with idempotent replay',status==200 and indexing['allowed'] and
      call(url,indexing_path,'PUT',enable,token(a[1]))==(200,indexing))
    status,headers,body=store_html(f_store_id,'?campaign=123')
    detail=get(f'/public/stores/{f_store_id}')[1]
    seo=detail['searchMetadata']
    check('initial HTML and API share canonical metadata',status==200 and headers['X-Robots-Tag']==seo['robots']=='index,follow' and
      headers['Cache-Control']=='no-store' and f'href="{url}{seo["path"]}"' in body and
      '<title data-bthwani-store-title' in body and seo['title'] in body and seo['description'] in body and
      '<h1>متجر سريع</h1>' in body and 'campaign=123' not in body)
    consent_path=f'/stores/{f_store_id}/marketplace-consent'
    consent=get(consent_path,a[1])[1]
    status,withdrawn=call(url,consent_path,'PUT',{'allowed':False,'revision':consent['revision']},token(a[1]))
    check('market withdrawal does not change search permission or direct access',status==200 and not withdrawn['allowed'] and
      store_html(f_store_id)[1]['X-Robots-Tag']=='index,follow' and get(f'/public/stores/{f_store_id}')[1]['indexable'] is True)
    status,consent=call(url,consent_path,'PUT',{'allowed':True,'revision':withdrawn['revision']},token(a[1]))
    check('market can be restored independently',status==200 and consent['allowed'])
    disable={'allowed':False,'revision':indexing['revision']}
    status,disabled=call(url,indexing_path,'PUT',disable,token(a[1]))
    check('search withdrawal immediately removes indexing while preserving market',status==200 and not disabled['allowed'] and
      store_html(f_store_id)[1]['X-Robots-Tag']=='noindex,follow' and
      get(f'/public/stores/{f_store_id}')[1]['indexable'] is False and
      any(v['id']==f_store_id for v in get('/public/stores')[1]))
    check('stale opposite search intent is rejected',call(url,indexing_path,'PUT',enable,token(a[1]))[0]==409)
    restore={'allowed':True,'revision':disabled['revision']}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     restored=list(pool.map(lambda _:call(url,indexing_path,'PUT',restore,token(a[1])),range(2)))
    indexing=restored[0][1]
    check('concurrent search restoration changes the revision once',all(result==(200,indexing) for result in restored) and
      indexing['allowed'] and int(indexing['revision'])==int(disabled['revision'])+1 and
      store_html(f_store_id)[1]['X-Robots-Tag']=='index,follow')
    stop_api(proc);proc=start_api(api_binary)
    check('search preference and HTML survive API restart',get(indexing_path,a[1])==(200,indexing) and
      store_html(f_store_id)[1]['X-Robots-Tag']=='index,follow')
    status,draft=call(url,'/stores','POST',{'requestId':str(uuidlib.uuid4()),'name':'متجر مسودة'},token(a[1]))
    if status==200:
     call(url,f'/stores/{draft["id"]}/search-indexing','PUT',{'allowed':True,'revision':'1'},token(a[1]))
    check('draft Store has no public HTML even with search enabled',status==200 and store_html(draft['id'])[0]==404 and
      store_html(draft['id'])[1]['X-Robots-Tag']=='noindex,follow')
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'marketing/store-index-browser.cjs'],
      input=json.dumps([url,f_store_id,'متجر سريع',a[2:]]),text=True,timeout=100,check=True)
     check('Customer Web replaces initial metadata and Merchant manages search separately',True)
   elif mode=='marketing-campaigns':
    stage='campaign source reviewed checkout'
    source_coupon=int(sql(f"SELECT (promotions.create_store_coupon('{a[0]}'::uuid,{f_store_id},'SOURCE10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')"))
    source_campaign=int(sql(f"SELECT (promotions.create_campaign('{a[0]}'::uuid,{f_store_id},{source_coupon},'حملة المصدر',now()-interval '1 day',now()+interval '1 day',false)->>'id')"))
    source_item=int(sql(f"SELECT catalog.create_item('{a[0]}'::uuid,{f_store_id},gen_random_uuid(),'خبز بر','رغيف',250,'YER',10,true)"))
    request_id=str(uuidlib.uuid4())
    reviewed={'requestId':request_id,'storeId':f_store_id,'campaignId':source_campaign,
      'items':[{'itemId':source_item,'quantity':1,'expected':{'title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER'}}]}
    source_headers={**token(b[1]),'X-BTHWANI-Campaign-Source':'v1'}
    attempt='/orders/checkout-attempt'
    check('campaign source requires compatible client',
      call(url,attempt,'PUT',reviewed,token(b[1]))[0]==400)
    saved=call(url,attempt,'PUT',reviewed,source_headers)
    check('campaign source is saved in reviewed intent',saved[0]==200 and saved[1]['campaignId']==source_campaign)
    check('legacy client cannot discard saved campaign source',call(url,attempt+'?includeHandover=true','GET',None,token(b[1]))[0]==409)
    restored=call(url,attempt+'?includeHandover=true','GET',None,source_headers)
    check('campaign source survives readback and prevents changed replay',
      restored==saved and call(url,attempt,'PUT',{**reviewed,'campaignId':source_campaign+1},source_headers)[0]==409)
    check('campaign source attempt closes without creating an order',
      call(url,attempt+'/'+request_id+'/close','POST',None,source_headers)[0]==200)
    # Complete a real synthetic order without applying the coupon. The link
    # must survive creation and settlement independently of coupon use.
    agreement=str(uuidlib.uuid4())
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('{agreement}',{f_store_id},'YER',400,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('{agreement}',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES ('{agreement}',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
      SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='{agreement}';""")
    check('synthetic customer funds the campaign order',
      credit_fixture({'requestId':str(uuidlib.uuid4()),'personId':2,'amountMinor':1000,'currency':'YER'},token(c[1]))[0]==200)
    order_review={**reviewed,'requestId':str(uuidlib.uuid4())}
    check('campaign order saves its original review',call(url,attempt,'PUT',order_review,source_headers)==(200,order_review))
    status,source_order=call(url,'/orders','POST',order_review,source_headers)
    check('campaign order creation and replay preserve one order',status==200 and
      call(url,'/orders','POST',order_review,source_headers)==(200,source_order) and
      call(url,'/orders','POST',{**order_review,'campaignId':source_campaign+1},source_headers)[0]==409)
    source_order_id=source_order['id']
    check('campaign order holds synthetic wallet funds',
      pay_order(call,url,source_order_id,str(uuidlib.uuid4()),token(b[1]))[0]==200)
    for action,revision in [('accept',1),('mark_ready',2),('complete',3)]:
     check('campaign order '+action,call(url,f'/stores/{f_store_id}/orders/{source_order_id}/transition',
       'POST',{'action':action,'revision':str(revision)},token(a[1]))[0]==200)
    check('campaign order settles',call(url,f'/operator/orders/{source_order_id}/settle','POST',None,token(c[1]))[0]==200)
    source_report=get(f'/stores/{f_store_id}/marketing/results?days=30',a[1])
    operator_report=get('/operator/marketing/results?days=30',c[1])
    store_row=next((r for r in source_report[1]['rows'] if r['campaignId']==source_campaign),None)
    operator_row=next((r for r in operator_report[1]['rows'] if r['campaignId']==source_campaign),None)
    check('settled link-only order is separate from coupon use and private revenue',
      store_row is not None and store_row['linkedOrders']==1 and store_row['completedOrders']==0 and
      store_row['platformRevenueMinor'] is None and operator_row is not None and operator_row['linkedOrders']==1)
    check('completed campaign attempt closes without losing report evidence',
      call(url,attempt+'/'+order_review['requestId']+'/close','POST',None,source_headers)[0]==200 and
      any(r['campaignId']==source_campaign and r['linkedOrders']==1 for r in
        get(f'/stores/{f_store_id}/marketing/results?days=30',a[1])[1]['rows']))
    migration=(P/'database/migrations/00270_campaign_card_expiry.sql').read_text()
    up,down=migration.split('-- +goose Down',1)
    up=up.split('-- +goose Up',1)[1]
    rollback_probe="""DO $$ BEGIN
      ASSERT position('endsAt' in pg_get_functiondef('promotions.featured_campaigns()'::regprocedure))=0;
      ASSERT position('endsAt' in pg_get_functiondef('promotions.public_store_campaigns(bigint)'::regprocedure))=0;
     END $$;"""
    forward_probe="""DO $$ BEGIN
      ASSERT position('endsAt' in pg_get_functiondef('promotions.featured_campaigns()'::regprocedure))>0;
      ASSERT position('endsAt' in pg_get_functiondef('promotions.public_store_campaigns(bigint)'::regprocedure))>0;
     END $$;"""
    result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],
      input='BEGIN; SET LOCAL plpgsql.check_asserts=on;\n'+down+'\n'+rollback_probe+'\n'+up+'\n'+forward_probe+'\nROLLBACK;',
      capture_output=True,text=True,timeout=60)
    if result.returncode:print('Campaign migration rollback diagnostic:',result.stderr,flush=True)
    check('campaign card migration down and up preserve function definitions',result.returncode==0)
    with (P/'database/tests/campaign_card_expiry.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Campaign SQL fixture:',result.stderr,flush=True)
    check('campaign SQL preserves eligibility, effective expiry and permissions',result.returncode==0)
    stage='focused banner ordering SQL'
    with (P/'database/tests/banner_ordering.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Banner ordering fixture:',result.stderr,flush=True)
    check('banner ordering SQL preserves publication and rejects stale moves',result.returncode==0)
    with (P/'database/tests/banner_scheduling.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Banner scheduling fixture:',result.stderr,flush=True)
    check('banner scheduling SQL enforces publication boundaries and revisions',result.returncode==0)
    with (P/'database/tests/banner_images.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Banner image fixture:',result.stderr,flush=True)
    check('banner images preserve rights, publication and revision boundaries',result.returncode==0)
    with (P/'database/tests/banner_offers.sql').open() as fixture:
     result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
    if result.returncode:print('Banner offers fixture:',result.stderr,flush=True)
    check('illustrated banner pages preserve eligibility, cursor and withdrawal',result.returncode==0)
    from concurrent.futures import ThreadPoolExecutor
    banner_path='/operator/content/banners'
    payload={'title':'لافتة تزامن أ','subtitle':'','ctaLabel':'','targetRoute':'browse','tone':'accent','status':'draft','sortOrder':10000}
    first_status,first=call(url,banner_path,'POST',payload,token(c[1]))
    second_status,second=call(url,banner_path,'POST',{**payload,'title':'لافتة تزامن ب'},token(c[1]))
    check('banner ordering fixtures created',first_status==201 and second_status==201)
    move_path=banner_path+'/'+str(first['id'])+'/move'
    move={'revision':first['revision'],'neighborId':second['id'],'neighborRevision':second['revision'],'direction':'up'}
    check('banner ordering denies unauthenticated and Merchant callers',call(url,move_path,'POST',move)[0]==401 and call(url,move_path,'POST',move,token(a[1]))[0]==403)
    with ThreadPoolExecutor(max_workers=2) as pool:
     results=list(pool.map(lambda _:call(url,move_path,'POST',move,token(c[1]))[0],range(2)))
    check('concurrent banner moves commit once',sorted(results)==[200,409])
    stage='focused merchant campaigns and operator content publication'
    if os.environ.get('BTHWANI_BROWSER')!='1':
     raise RuntimeError('marketing-campaigns requires BTHWANI_BROWSER=1')
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'marketing/live-browser.cjs','--fixture'],
      input=json.dumps({'origin':url,'merchant':a[2:],'operator':c[2:]}),text=True,timeout=130,check=True)
    check('marketing and content publish, readback and withdrawal in actual browsers',True)
   elif mode in ('agreement-preview','merchant-agreement'):
    stage='focused synthetic agreement preview'
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a1240000-0000-4000-8000-000000000001',{f_store_id},'YER',400,'order_total','platform','wallet','truncate_minor',tstzrange(now(),now()+interval '1 day','[)'),'synthetic_preview'),
             ('a1240000-0000-4000-8000-000000000002',{f_store_id},'USD',0,'order_total','platform','wallet','truncate_minor',tstzrange(now(),now()+interval '2 days','[)'),'synthetic_preview')""")
    before=sql("SELECT count(*) FROM finance.journal_entries")
    if mode=='merchant-agreement':
     if os.environ.get('BTHWANI_BROWSER')!='1':
      raise RuntimeError('merchant-agreement requires BTHWANI_BROWSER=1')
     version_id='a1240000-0000-4000-8000-000000000001'
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'merchant-agreements/agreement-browser.cjs'],
      input=json.dumps([url,a[2],a[3],'متجر سريع',version_id,f_item['id'],f_item['title']]),text=True,timeout=90,check=True)
     check('Merchant inventory detail and additional offer preserve the exact stock identity',True)
     check('Merchant agreement consent is durable without financial activation',
      sql(f"SELECT count(*) FROM finance.agreement_consents WHERE version_id='{version_id}'")=='1' and
      sql('SELECT count(*) FROM finance.agreement_activations')=='0' and sql('SELECT count(*) FROM finance.journal_entries')==before)
     return
    path=f'/operator/stores/{f_store_id}/agreement-preview'
    check('agreement preview requires Operator authority',call(url,path+'?totalMinor=10000')[0]==401 and get(path+'?totalMinor=10000',a[1])[0]==403)
    check('agreement preview rejects invalid or repeated amounts',all(get(path+'?'+q,c[1])[0]==400 for q in ['totalMinor=-1','totalMinor=1&totalMinor=2','totalMinor=9007199254740992','totalMinor=1.5']))
    st,rows=get(path+'?totalMinor=10000',c[1])
    check('agreement preview computes exact scoped amounts',st==200 and len(rows)==2 and
      any(x['version']['currency']=='YER' and x['commissionMinor']==400 and x['merchantMinor']==9600 for x in rows) and
      any(x['version']['currency']=='USD' and x['commissionMinor']==0 and x['merchantMinor']==10000 for x in rows))
    check('agreement preview creates no financial or approval evidence',sql('SELECT count(*) FROM finance.journal_entries')==before and
      sql('SELECT count(*) FROM finance.agreement_consents')=='0' and sql('SELECT count(*) FROM finance.agreement_activations')=='0')
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--agreement-preview'],input=json.dumps([url,c[2:],f_store_id]),text=True,timeout=100,check=True)
     check('Operator preview browser handles failure, retry and changed inputs',True)
   elif mode=='ledger-reconciliation':
    stage='synthetic ledger reconciliation'
    person=int(sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{b[0]}'"))
    check('Synthetic credit creates a ledger account',
      credit_fixture({'requestId':'a1320000-0000-4000-8000-000000000001',
        'personId':person,'amountMinor':250,'currency':'YER'},token(c[1]))[0]==200)
    accounts=get('/operator/ledger/accounts',c[1])[1]
    account=next(x['id'] for x in accounts if x['ownerType']=='customer' and x['ownerId']==person)
    path=f'/operator/ledger/accounts/{account}/reconciliation'
    entry=int(sql("SELECT id FROM finance.journal_entries WHERE idempotency_key='synthetic_topup:synthetic-a:a1320000-0000-4000-8000-000000000001'"))
    entry_path=f'/operator/ledger/entries/{entry}/reconciliation'
    before=sql("SELECT count(*) FROM finance.postings")
    st,entry_result=get(entry_path,c[1])
    check('Operator reads exact balanced journal postings',st==200 and entry_result['status']=='balanced' and
      entry_result['debitMinor']==entry_result['creditMinor']=='250' and entry_result['postingCount']=='2')
    check('Entry reconciliation denies non-Operators and unknown entries',get(entry_path,b[1])[0]==403 and
      call(url,entry_path)[0]==401 and get('/operator/ledger/entries/9007199254740991/reconciliation',c[1])[0]==404)
    st,result=get(path,c[1])
    check('Operator reads exact matched balance without writing',st==200 and result['status']=='matched' and
      result['recordedMinor']==result['postedMinor']=='250' and result['differenceMinor']=='0' and
      sql("SELECT count(*) FROM finance.postings")==before)
    check('Reconciliation denies non-Operators and unknown accounts',
      get(path,b[1])[0]==403 and call(url,path)[0]==401 and get('/operator/ledger/accounts/9007199254740991/reconciliation',c[1])[0]==404)
    sql(f"UPDATE finance.accounts SET balance_minor=251 WHERE id={account}")
    check('Recorded differences are reported without repair',
      get(path,c[1])[1]['status']=='balance_mismatch' and sql(f"SELECT balance_minor FROM finance.accounts WHERE id={account}")=='251')
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--ledger-reconciliation'],
       input=json.dumps([url,c[2:],account,entry]),text=True,timeout=100,check=True)
     check('Operator browser retries and refreshes account reconciliation',True)
    check('Reconciliation leaves postings and stored balance unchanged',
      sql("SELECT count(*) FROM finance.postings")==before and sql(f"SELECT balance_minor FROM finance.accounts WHERE id={account}")=='251')
   elif mode=='platform-cash':
    stage='synthetic platform cash coverage through HTTP and Captain workspace'
    availability=f'/public/stores/{f_store_id}/checkout-cash-availability'
    check('Public cash availability starts false and validates scope',
      get(availability+'?currency=YER')==(200,{'storeId':f_store_id,'currency':'YER','cashAvailable':False}) and
      get(availability+'?currency=yer')[0]==400 and get(availability+'?currency=YER&currency=USD')[0]==400 and
      get('/public/stores/9007199254740991/checkout-cash-availability?currency=YER')[0]==404)
    check('Captain admitted and available',
      call(url,'/operator/captains/3','PUT',{'active':True},token(c[1]))[0]==200 and
      call(url,'/captain/availability','PUT',{'revision':'1','minutes':60},token(c[1]))[0]==200)
    sql(f"""INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (3) ON CONFLICT DO NOTHING;
      SELECT finance.approve_captain_pay_policy('{c[0]}',gen_random_uuid(),'YER',1000);""")
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a1300000-0000-4000-8000-000000000001',{f_store_id},'YER',400,'order_total','platform','cash','truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('a1300000-0000-4000-8000-000000000001',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES ('a1300000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='a1300000-0000-4000-8000-000000000001';
      DO $$ DECLARE a bigint; clearing bigint; e bigint; BEGIN
        a:=finance.ensure_account('captain',3,'available','YER');
        clearing:=finance.ensure_account('platform',0,'clearing','YER');
        e:=finance.next_entry('fixture_cash_coverage','topup',3,'YER',750);
        INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(e,clearing,-750),(e,a,750);
        UPDATE finance.accounts SET balance_minor=balance_minor-750 WHERE id=clearing;
        UPDATE finance.accounts SET balance_minor=balance_minor+750 WHERE id=a;
      END $$;""")
    sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a1300000-0000-4000-8000-000000000010',{f_store_id},'USD',400,'order_total','platform','cash','truncate_minor',
       tstzrange(now()+interval '1 day',now()+interval '2 days','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES ('a1300000-0000-4000-8000-000000000010',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
       VALUES ('a1300000-0000-4000-8000-000000000010',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
       SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='a1300000-0000-4000-8000-000000000010';""")
    check('Scheduled currency gaps are unavailable without exposing agreement details',
      get(availability+'?currency=USD')[0]==404 and
      get(availability+'?currency=EUR')==(200,{'storeId':f_store_id,'currency':'EUR','cashAvailable':False}))
    check('Only the activated currency exposes cash',
      get(availability+'?currency=YER')==(200,{'storeId':f_store_id,'currency':'YER','cashAvailable':True}) and
      get(availability+'?currency=EUR')[1]['cashAvailable'] is False)
    st,free_item=seed_legacy_item(f'/stores/{f_store_id}/items',{'requestId':'a1300000-0000-4000-8000-000000000011','title':'صنف مجاني','unit':'علبة',
       'priceMinor':0,'currency':'USD','stockQty':10,'available':True},token(a[1]))
    check('Free offer in a scheduled gap is available for browsing',st==200)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/customer-cash-browser.cjs'],
       input=json.dumps([url,b[2:],f_store_id,f_item['id'],free_item['id']]),text=True,timeout=100,check=True)
     check('Customer browser selects cash, submits and reads the receipt',True)
    payload={'requestId':'a1300000-0000-4000-8000-000000000002','storeId':f_store_id,'handoverMethod':'delivery',
      'deliverySource':'bthwani','paymentMode':'cash','riskConfirmed':True,'deliveryDestination':{'serviceAreaId':f_zone['id'],'address':'شارع الاختبار','recipientName':'اختبار'},
      'items':[{'itemId':f_item['id'],'quantity':1,'expected':{'title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER'}}]}
    check('conflicting wallet selection does not create an order',
      call(url,'/orders','POST',{**{k:v for k,v in payload.items() if k!='riskConfirmed'},'paymentMode':'wallet'},token(b[1]))[0]==409)
    check('unconfirmed cash checkout has no order effect',
      call(url,'/orders','POST',{k:v for k,v in payload.items() if k!='riskConfirmed'},token(b[1]))[0]==409 and
      sql("SELECT count(*) FROM commerce.orders WHERE request_id='a1300000-0000-4000-8000-000000000002'")=='0')
    changed={**payload,'items':[{**payload['items'][0],'expected':{**payload['items'][0]['expected'],'priceMinor':251}}]}
    check('changed confirmed cash price rolls back order and confirmation',
      call(url,'/orders','POST',changed,token(b[1]))[0]==409 and
      sql("SELECT count(*) FROM commerce.orders WHERE request_id='a1300000-0000-4000-8000-000000000002'")=='0')
    st,order=call(url,'/orders','POST',payload,token(b[1]))
    check('eligible cash order is created and replayable',st==200 and call(url,'/orders','POST',payload,token(b[1]))==(st,order))
    oid=order['id']
    check('Cash due is opt-in and legacy representations remain compatible',
      get(f'/orders/{oid}',b[1],{'X-BTHWANI-Order-Payment':'cash-coverage-v1'})[1]['paymentStatus']=='cash_due' and
      get(f'/orders/{oid}',b[1],{'X-BTHWANI-Order-Payment':'cash-custody-v1'})[1]['paymentStatus']=='unpaid')
    def cash_step(action,revision):
     return call(url,f'/stores/{f_store_id}/orders/{oid}/transition','POST',{'action':action,'revision':str(revision)},token(a[1]))[0]
    def cash_delivery(who,action,revision,**extra):
     return call(url,f'/orders/{oid}/delivery','POST',{'action':action,'revision':str(revision),**extra},token(who[1]))[0]
    check('cash order prepared and assigned with coverage',
      cash_step('accept',1)==cash_step('mark_ready',2)==cash_delivery(b,'request',3)==cash_delivery(c,'claim',4)==200 and
      get('/captain/cod-custody',c[1])[1]['coverage']==[{'currency':'YER','availableMinor':500,'reservedMinor':250}])
    if os.environ.get('BTHWANI_BROWSER')=='1':
     st,other_order=call(url,'/orders','POST',{**payload,'requestId':'a1300000-0000-4000-8000-000000000005'},token(b[1]))
     check('Competing Captain offer created',st==200)
     other=other_order['id']
     check('Competing offer requested',
       call(url,f'/stores/{f_store_id}/orders/{other}/transition','POST',{'action':'accept','revision':'1'},token(a[1]))[0]==200 and
       call(url,f'/stores/{f_store_id}/orders/{other}/transition','POST',{'action':'mark_ready','revision':'2'},token(a[1]))[0]==200 and
       call(url,f'/orders/{other}/delivery','POST',{'action':'request','revision':'3'},token(b[1]))[0]==200)
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/captain-assignment-browser.cjs'],
       input=json.dumps([url,c[2:],oid,other]),text=True,timeout=100,check=True)
     check('Captain browser explains the competing claim block',True)
     check('Competing offer withdrawn',
       call(url,f'/orders/{other}/delivery','POST',{'action':'withdraw','revision':'4'},token(b[1]))[0]==200)
    check('cash pickup authorized',cash_step('authorize',5)==cash_delivery(c,'pickup',6)==200)
    proof=get('/orders/deliveries',c[1])[1][0]['handoffCode']
    check('Customer confirms delivery',cash_delivery(b,'receive',7,handoffCode=proof)==200)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/captain-cash-browser.cjs'],
       input=json.dumps([url,c[2:],oid]),text=True,timeout=100,check=True)
     check('Captain browser confirms cash and reads retained balance',True)
    else:
     check('Captain confirms cash through HTTP',
       call(url,f'/captain/deliveries/{oid}/cod-collect','POST',{'requestId':'a1300000-0000-4000-8000-000000000003'},token(c[1]))[0]==200)
    summary=get('/captain/cod-custody',c[1])[1]
    check('retained collection and coverage are private and durable',
      summary['coverage']==[{'currency':'YER','availableMinor':1500,'reservedMinor':0}] and
      sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={oid}")=='1' and
      summary['records'][0]['collectionMode']=='retain' and get('/captain/cod-custody',b[1])[0]==404)
    if os.environ.get('BTHWANI_BROWSER')=='1':
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--platform-cash'],
       input=json.dumps([url,c[2:],oid]),text=True,timeout=100,check=True)
     check('Operator browser preserves cash retention without handover',True)
    check('physical handover is rejected',
      call(url,f'/operator/cod-custody/{oid}/handover','POST',{'requestId':'a1300000-0000-4000-8000-000000000004'},token(c[1]))[0] in (404,409))
    st,settled=call(url,f'/operator/orders/{oid}/settle','POST',None,token(c[1]))
    check('allocation posts once under captured terms',st==200 and settled['referenceId']==oid and
      call(url,f'/operator/orders/{oid}/settle','POST',None,token(c[1]))==(st,settled) and
      get(f'/orders/{oid}',b[1],{'X-BTHWANI-Order-Payment':'cash-custody-v1'})[1]['paymentStatus']=='settled')
   elif mode=='settlement':
    stage='focused Operator readback of synthetic settlement'
    check('explicit synthetic zero commission fixture',configure_synthetic_commission(call,url,sql,f_store_id,c[0],token(c[1]),0)[0]==200)
    check('synthetic wallet credit fixture',credit_fixture({'requestId':'e9900000-0000-4000-8000-000000000001','personId':2,'amountMinor':250,'currency':'YER'},token(c[1]))[0]==200)
    status,order=call(url,'/orders','POST',{'requestId':'e9900000-0000-4000-8000-000000000002','storeId':f_store_id,'handoverMethod':'pickup','items':[{'itemId':f_item['id'],'quantity':1}]},token(b[1]))
    check('synthetic Customer creates a paid pickup',status==200)
    oid=order['id']
    payment=reviewed_payment(call,url,oid,'e9900000-0000-4000-8000-000000000003',token(b[1]))
    check('synthetic Customer funds the order hold',call(url,f'/orders/{oid}/pay','POST',payment,token(b[1]))[0]==200)
    for action,revision in [('accept','1'),('mark_ready','2'),('complete','3')]:
     check('synthetic Merchant '+action,call(url,f'/stores/{f_store_id}/orders/{oid}/transition','POST',{'action':action,'revision':revision},token(a[1]))[0]==200)
    path=f'/operator/orders/{oid}/settle'
    check('readback does not create a settlement and is Operator-only',get(path,c[1])[0]==404 and get(path,b[1])[0]==403 and call(url,path)[0]==401)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--order-terms'],input=json.dumps([url,c[2:],None,oid]),text=True,timeout=90,check=True)
    status,receipt=get(path,c[1])
    check('exact authorized receipt reads committed order and original currency',status==200 and receipt['referenceId']==oid and receipt['referenceType']=='order_settle' and receipt['currency']=='YER')
    check('repeated read does not create a second posting',get(path,c[1])==(200,receipt) and sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={oid}")=='1')
    check('wallet state and synthetic ledger remain balanced after settlement',get(f'/orders/{oid}',b[1])[1]['paymentStatus']=='settled' and sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) bad")=='0')
    before_pay_replay=sql("SELECT count(*) FROM finance.journal_entries")
    check('settled payment cannot be reported as held again',
          call(url,f'/orders/{oid}/pay','POST',payment,token(b[1]))[0]==409 and
          get(f'/orders/{oid}',b[1])[1]['paymentStatus']=='settled' and
          sql("SELECT count(*) FROM finance.journal_entries")==before_pay_replay)
    # A disposable historical COD fixture exercises both HTTP representations.
    # It does not enable COD checkout or create commercial terms.
    cash_id=int(sql(f"WITH fixture AS (INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) VALUES (9000001,'e9900000-0000-4000-8000-000000000004',2,{f_store_id},'completed','YER',250) RETURNING id) SELECT id FROM fixture"))
    sql(f"INSERT INTO fulfillment.captains(person_id,active) VALUES (3,true) ON CONFLICT (person_id) DO NOTHING; INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES ({cash_id},3,'delivered')")
    sql(f"SELECT finance.record_cod_collection('{c[0]}'::uuid,{cash_id},'e9900000-0000-4000-8000-000000000005'::uuid)")
    path=f'/orders/{cash_id}'
    opt={'X-BTHWANI-Order-Payment':'cash-custody-v1'}
    check('legacy and current Customer reads distinguish cash collection safely',
          get(path,b[1])[1]['paymentStatus']=='unpaid' and get(path,b[1],opt)[1]['paymentStatus']=='cash_collected' and
          get(path,a[1],opt)[0]==404)
    sql(f"SELECT finance.settle_cod_handover('{c[0]}'::uuid,{cash_id},'e9900000-0000-4000-8000-000000000006'::uuid)")
    legacy_page=get('/orders/page?state=past',b[1])[1]['items']
    current_page=get('/orders/page?state=past',b[1],opt)[1]['items']
    check('cash handover remains compatible on detail and paginated reads',
          get(path,b[1])[1]['paymentStatus']=='unpaid' and get(path,b[1],opt)[1]['paymentStatus']=='cash_handed_over' and
          next(o for o in legacy_page if o['id']==cash_id)['paymentStatus']=='unpaid' and
          next(o for o in current_page if o['id']==cash_id)['paymentStatus']=='cash_handed_over')
    if os.environ.get('BTHWANI_BROWSER')=='1':
     before=sql("SELECT count(*) FROM finance.journal_entries")
     sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'navigation/operator-settlement-attention.cjs'],
      input=json.dumps([url,c[2:],cash_id]),text=True,timeout=100,check=True)
     check('Settlement attention remains read-only',sql("SELECT count(*) FROM finance.journal_entries")==before)
    # Captured synthetic terms permit allocation of the recorded handover.
    sql(f"INSERT INTO finance.order_commission_terms(order_id,commission_bps,source) VALUES ({cash_id},400,'preview_configured')")
    cash_settle=f'/operator/orders/{cash_id}/settle'
    check('recorded cash settlement remains operator-only',call(url,cash_settle,'POST',None,token(b[1]))[0]==403)
    check('recorded cash appears in the authorized unsettled queue',
          any(u['orderId']==cash_id for u in get('/operator/orders/unsettled',c[1])[1]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     cash_results=list(pool.map(lambda _:call(url,cash_settle,'POST',None,token(c[1])),range(2)))
    check('concurrent cash allocation returns one original receipt',
          cash_results[0][0]==200 and cash_results[0]==cash_results[1] and
          cash_results[0][1]['referenceId']==cash_id and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={cash_id}")=='1')
    check('cash allocation is visible to Customer and Operator',
          get(path,b[1],opt)[1]['paymentStatus']=='settled' and get(cash_settle,c[1])[1]==cash_results[0][1] and
          not any(u['orderId']==cash_id for u in get('/operator/orders/unsettled',c[1])[1]))
    browser_cash_id=int(sql(f"WITH fixture AS (INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) VALUES (9000002,'e9900000-0000-4000-8000-000000000007',2,{f_store_id},'completed','YER',250) RETURNING id) SELECT id FROM fixture"))
    sql(f"INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES ({browser_cash_id},3,'delivered'); SELECT finance.record_cod_collection('{c[0]}'::uuid,{browser_cash_id},'e9900000-0000-4000-8000-000000000008'::uuid); SELECT finance.settle_cod_handover('{c[0]}'::uuid,{browser_cash_id},'e9900000-0000-4000-8000-000000000009'::uuid); INSERT INTO finance.order_commission_terms(order_id,commission_bps,source) VALUES ({browser_cash_id},400,'preview_configured')")
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--recorded-cash-settlement'],input=json.dumps([url,c[2:],None,browser_cash_id]),text=True,timeout=90,check=True)
    check('Operator browser recovers recorded cash settlement without duplicate posting',
          get(f'/orders/{browser_cash_id}',b[1],opt)[1]['paymentStatus']=='settled' and
          sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={browser_cash_id}")=='1')
   elif mode=='pickup-branch':
    stage='focused branch pickup from public address to durable order'
    qualify_pickup(f_store_id,'متجر سريع',f_city,f_zone,f_item,a,b)
   elif mode=='branches':
    stage='focused Merchant branch lifecycle'
    qualify_branches(f_store_id,'متجر سريع',a,b,c)
   elif mode=='addresses-browser':
    stage='focused customer saved addresses journey'
    alternate=alternate_address_area(f_city,f_store_id,c,a)
    addr_create=call(url,'/me/addresses','POST',{'label':'تجربة','serviceAreaId':f_zone['id'],'address':'شارع 1','recipientName':'اختبار','isDefault':False},token(a[1]))
    check('customer creates, isolates and deletes saved address via API',
          addr_create[0]==201 and
          call(url,f"/me/addresses/{addr_create[1]['id']}",'PUT',{'label':'x','serviceAreaId':f_zone['id'],'address':'y','recipientName':'z','isDefault':True,'revision':'1'},token(b[1]))[0]==404 and
          call(url,f"/me/addresses/{addr_create[1]['id']}",'PUT',{'label':'x','serviceAreaId':f_zone['id'],'address':'y','recipientName':'z','isDefault':True,'revision':'99'},token(a[1]))[0]==409 and
          call(url,f"/me/addresses/{addr_create[1]['id']}?revision={addr_create[1]['revision']}",'DELETE',headers=token(a[1]))[0]==204)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','addresses'],input=json.dumps([url,a[2:],b[2:],a[2:],focused_req,'متجر سريع',f"{f_city['name']} — {f_zone['name']}",alternate]),text=True,timeout=110,check=True)
    check('focused customer saved addresses browser journey',True)
    home_id=int(sql("SELECT id FROM geography.customer_addresses WHERE person_id=1 AND label='المنزل الرئيسي'"))
    bell_path=f'/me/addresses/{home_id}/arrival-bell'
    check('address bell preferences survive address edits and remain private',
          get(bell_path,a[1])==(200,{'mode':'vibrate','quietStartMinute':1320,'quietEndMinute':420,'revision':'1'})
          and get(bell_path,b[1])[0]==404 and call(url,bell_path)[0]==401)
    bell_body={'mode':'silent','quietStartMinute':None,'quietEndMinute':None,'revision':'1'}
    check('stale and foreign bell updates are denied',
          call(url,bell_path,'PUT',bell_body,token(b[1]))[0]==404 and
          call(url,bell_path,'PUT',{**bell_body,'revision':'0'},token(a[1]))[0]==409)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     bell_results=list(pool.map(lambda mode:call(url,bell_path,'PUT',{**bell_body,'mode':mode},token(a[1])),['sound','silent']))
    check('concurrent bell edits serialize without overwriting',
          sorted(st for st,_ in bell_results)==[200,409] and get(bell_path,a[1])[1]['revision']=='2')
    disposable=call(url,'/me/addresses','POST',{'label':'مؤقت','serviceAreaId':f_zone['id'],'address':'شارع مؤقت','recipientName':'اختبار','isDefault':False},token(a[1]))[1]
    disposable_path=f"/me/addresses/{disposable['id']}/arrival-bell"
    assert call(url,disposable_path,'PUT',{**bell_body,'revision':'0'},token(a[1]))[0]==200
    check('deleting an address removes its bell preferences',
          call(url,f"/me/addresses/{disposable['id']}?revision={disposable['revision']}",'DELETE',headers=token(a[1]))[0]==204 and
          get(disposable_path,a[1])[0]==404 and
          sql(f"SELECT count(*) FROM notifications.address_arrival_bells WHERE address_id={disposable['id']}")=='0')
    pinned_id=int(sql(f"SELECT id FROM commerce.orders WHERE customer_person_id=1 AND store_id={f_store_id} AND delivery_latitude=15.3 AND delivery_longitude=44.2 ORDER BY id DESC LIMIT 1"))
    check('deleted saved address retains its historical order selection',
          sql(f"SELECT count(*) FROM commerce.order_saved_addresses s JOIN commerce.orders o ON o.id=s.order_id WHERE o.id={pinned_id} AND NOT EXISTS (SELECT FROM geography.customer_addresses a WHERE a.id=s.address_id)")=='1')
    # A disposable dispatch fixture isolates the board projection from payment
    # and dispatch setup. The browser above created the real order.
    sql(f"INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (2,true,now()+interval '1 hour'); UPDATE commerce.orders SET status='ready' WHERE id={pinned_id}; INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at) VALUES ({pinned_id},'offered',now()+interval '5 minutes')")
    board='/orders/deliveries'
    pin_header={'X-BTHWANI-Delivery-Pin':'v1'}
    offered=get(board,b[1],pin_header)[1]
    check('unclaimed Captain offer omits exact destination and pin',
          any(t['orderId']==pinned_id and 'deliveryDestination' not in t for t in offered))
    sql(f"UPDATE fulfillment.deliveries SET stage='assigned',captain_id=2,offer_expires_at=NULL WHERE order_id={pinned_id}")
    current=get(board,b[1],pin_header)[1]
    legacy=get(board,b[1])[1]
    check('assigned Captain receives the opted-in pin only',
          next(t for t in current if t['orderId']==pinned_id)['deliveryDestination']['latitude']==15.3 and
          'latitude' not in next(t for t in legacy if t['orderId']==pinned_id)['deliveryDestination'] and
          not any(t['orderId']==pinned_id for t in get(board,a[1],pin_header)[1]))
    store_rows=get(f'/stores/{f_store_id}/orders',a[1],pin_header)[1]
    check('Store order readers do not receive precise coordinates',
          'latitude' not in next(o for o in store_rows if o['id']==pinned_id)['deliveryDestination'])
    sql(f"UPDATE fulfillment.deliveries SET stage='picked_up',handoff_code='abcdef12' WHERE order_id={pinned_id}")
    picked=get(board,b[1],pin_header)[1]
    check('custody retains the authorized navigation pin',
          next(t for t in picked if t['orderId']==pinned_id)['deliveryDestination']['longitude']==44.2)
    arrival=f'/delivery-arrivals/{pinned_id}'
    check('arrival challenge requires the assigned Captain and custody',
          call(url,arrival+'/challenge','POST',headers=token(a[1]))[0]==404 and
          get(arrival+'?actor=customer',a[1])[0]==404)
    st,challenge=call(url,arrival+'/challenge','POST',headers=token(b[1]))
    check('assigned Captain receives a short-lived arrival challenge',st==200 and bool(challenge['challengeId']))
    sql(f"""BEGIN;
     UPDATE commerce.order_saved_addresses SET address_id={home_id} WHERE order_id={pinned_id};
     UPDATE commerce.orders o SET delivery_address=a.address,delivery_service_area_id=a.service_area_id
      FROM geography.customer_addresses a WHERE o.id={pinned_id} AND a.id={home_id};
     UPDATE notifications.address_arrival_bells SET mode='vibrate',quiet_start=1320,quiet_end=420 WHERE address_id={home_id};
     DO $$ BEGIN
      IF notifications.delivery_arrival_mode({pinned_id},'2026-12-23 20:00:00+00')<>'silent'
       OR notifications.delivery_arrival_mode({pinned_id},'2026-12-23 08:00:00+00')<>'vibrate'
      THEN RAISE EXCEPTION 'arrival quiet hours mismatch'; END IF;
     END $$;
     ROLLBACK;""")
    check('arrival preferences respect overnight quiet hours and restore fixture',True)
    position={'challengeId':challenge['challengeId'],'latitude':15.3,'longitude':44.2}
    check('arrival rejects incorrect challenge and distant positions',
          call(url,arrival,'POST',{**position,'challengeId':str(uuidlib.uuid4())},token(b[1]))[0]==409 and
          call(url,arrival,'POST',{**position,'latitude':16.3},token(b[1]))[0]==409)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     arrivals=list(pool.map(lambda _:call(url,arrival,'POST',position,token(b[1])),range(2)))
    check('concurrent arrival records once and recovers the same event',
          all(st==200 for st,_ in arrivals) and arrivals[0][1]['arrivedAt']==arrivals[1][1]['arrivedAt'] and
          sql(f"SELECT count(*) FROM fulfillment.delivery_arrivals WHERE order_id={pinned_id}")=='1')
    sql(f"UPDATE fulfillment.delivery_arrivals SET alert_mode='vibrate',reminder_mode='silent' WHERE order_id={pinned_id}")
    check('address alert preferences are private to the Customer',
          get(arrival+'?actor=customer',a[1])[1]['alertMode']=='vibrate' and
          get(arrival+'?actor=captain',b[1])[1]['alertMode']=='silent' and
          get(arrival+'?actor=operator',c[1])[1]['alertMode']=='silent')
    customer_arrival=get(arrival+'?actor=customer',a[1])
    check('arrival views are scoped and retain the Customer alert mode',
          customer_arrival[0]==200 and customer_arrival[1]['alertMode']=='vibrate' and
          customer_arrival[1]['reminderMode']=='silent' and
          get(arrival+'?actor=customer',b[1])[0]==404 and get(arrival+'?actor=operator',a[1])[0]==403 and
          get(arrival+'?actor=captain',b[1])[0]==200)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','arrival-views'],
     input=json.dumps([url,a[2:],b[2:],a[2:],{'id':pinned_id},'متجر سريع']),text=True,timeout=110,check=True)
    check('Customer and Captain arrival Web views',True)
    contact={'requestId':str(uuidlib.uuid4()),'message':'هل يمكنك تأكيد نقطة التسليم؟'}
    check('early escalation cannot contact or resolve',
          call(url,arrival+'/contact','POST',contact,token(c[1]))[0]==409 and
          call(url,arrival+'/resolve','POST',{'resolution':'تمت المتابعة'},token(c[1]))[0]==409)
    sql(f"UPDATE fulfillment.delivery_arrivals SET arrived_at=clock_timestamp()-interval '6 minutes' WHERE order_id={pinned_id}")
    queue=get('/operator/delivery-arrivals',c[1])
    check('overdue arrivals enter the authorized Operations queue only',
          queue[0]==200 and any(x['orderId']==pinned_id and x['escalationDue'] for x in queue[1]['items']) and
          get('/operator/delivery-arrivals',a[1])[0]==403)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--arrival-escalation'],
     input=json.dumps([url,c[2:],a[2:],pinned_id]),text=True,timeout=110,check=True)
    check('Operations arrival escalation Web view',True)
    check('contact requires Operations and resolution requires platform contact',
          call(url,arrival+'/contact','POST',contact,token(a[1]))[0]==403 and
          call(url,arrival+'/resolve','POST',{'resolution':'تمت المتابعة'},token(c[1]))[0]==409)
    st,contacted=call(url,arrival+'/contact','POST',contact,token(c[1]))
    check('platform support contact is durable and idempotent',
          st==200 and contacted['contactCaseId'] is not None and
          call(url,arrival+'/contact','POST',contact,token(c[1]))[1]['contactCaseId']==contacted['contactCaseId'] and
          get(f"/me/support/cases/{contacted['contactCaseId']}",a[1])[0]==200)
    resolved=call(url,arrival+'/resolve','POST',{'resolution':'تعذر الوصول للعميل'},token(c[1]))
    check('recording outcome removes escalation without changing custody or payment',
          resolved[0]==200 and resolved[1]['resolvedAt'] and
          not any(x['orderId']==pinned_id for x in get('/operator/delivery-arrivals',c[1])[1]['items']) and
          sql(f"SELECT stage FROM fulfillment.deliveries WHERE order_id={pinned_id}")=='picked_up')
    sql(f"DELETE FROM fulfillment.delivery_arrivals WHERE order_id={pinned_id}")
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','arrival-record'],
     input=json.dumps([url,a[2:],b[2:],a[2:],{'id':pinned_id},'متجر سريع']),text=True,timeout=110,check=True)
    check('Captain records arrival in the real Web application',True)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','arrival-ack'],
     input=json.dumps([url,a[2:],b[2:],a[2:],{'id':pinned_id},'متجر سريع']),text=True,timeout=110,check=True)
    check('Customer acknowledges arrival in the real Web application',True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
     acknowledgements=list(pool.map(lambda _:call(url,arrival+'/acknowledge','POST',headers=token(a[1])),range(2)))
    check('Customer acknowledgement is authorized and idempotent',
          all(st==200 for st,_ in acknowledgements) and
          acknowledgements[0][1]['acknowledgedAt']==acknowledgements[1][1]['acknowledgedAt'] and
          call(url,arrival+'/acknowledge','POST',headers=token(b[1]))[0]==404)
    check('acknowledged arrival cannot be escalated',
          call(url,arrival+'/contact','POST',{**contact,'requestId':str(uuidlib.uuid4())},token(c[1]))[0]==409)
    sql(f"UPDATE fulfillment.deliveries SET stage='delivered',handoff_code=NULL WHERE order_id={pinned_id}")
    check('delivered task no longer exposes the destination',
          all('deliveryDestination' not in t for t in get(board,b[1],pin_header)[1] if t['orderId']==pinned_id))
    sql(f"UPDATE fulfillment.deliveries SET stage='offered',captain_id=NULL,offer_expires_at=now()+interval '5 minutes' WHERE order_id={pinned_id}")
    check('reoffering removes the previous private destination',
          all('deliveryDestination' not in t for t in get(board,b[1],pin_header)[1] if t['orderId']==pinned_id))
   else:
    stage='focused store delivery sources journey'
    avail_legacy=get(f'/stores/{f_store_id}/availability',a[1])
    avail_sources=get(f'/stores/{f_store_id}/availability?includeDeliverySources=true',a[1])
    check('availability projects delivery sources only on opt-in',avail_legacy[0]==200 and 'storeDeliveryEnabled' not in avail_legacy[1] and avail_sources[0]==200 and avail_sources[1]['storeDeliveryEnabled'] and avail_sources[1]['platformDeliveryEnabled'])
    check('disabling both delivery sources returns 400',call(url,f'/stores/{f_store_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'storeDeliveryEnabled':False,'platformDeliveryEnabled':False,'revision':avail_sources[1]['revision']},token(a[1]))[0]==400)
    location_path=f'/stores/{f_store_id}/discovery-location'
    location=get(location_path,a[1])[1]
    published=call(url,location_path,'PUT',{'revision':location['revision'],'profileRevision':location['profileRevision'],'latitude':15.3,'longitude':44.2},token(a[1]))
    check('public map fixture is published by its Merchant',published[0]==200)
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','sources'],input=json.dumps([url,a[2:],b[2:],a[2:],focused_req,'متجر سريع']),text=True,timeout=110,check=True)
    withdrawn=call(url,location_path,'PUT',{'revision':published[1]['revision'],'profileRevision':published[1]['profileRevision'],'latitude':None,'longitude':None},token(a[1]))
    check('public map fixture can be withdrawn',withdrawn[0]==200 and 'discoveryLocation' not in get(f'/public/stores/{f_store_id}?includeDiscoveryLocation=true')[1])
    avail_after=get(f'/stores/{f_store_id}/availability?includeDeliverySources=true',a[1])[1]
    check('disabling store delivery blocks new store orders with 409',
          call(url,f'/stores/{f_store_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'storeDeliveryEnabled':False,'platformDeliveryEnabled':True,'revision':avail_after['revision']},token(a[1]))[0]==200 and
          call(url,'/orders','POST',{'requestId':'c3400000-0000-4000-8000-000000000022','storeId':f_store_id,'handoverMethod':'delivery','deliverySource':'store','deliveryDestination':{'serviceAreaId':f_zone['id'],'address':'شارع 1','recipientName':'اختبار'},'items':[{'itemId':f_item['id'],'quantity':1}]},token(b[1]))[0]==409)
  failed_journeys=[]
  for idx,journey in enumerate(focused_journeys):
   if idx>0: reset_stores_and_api()
   try:
    run_focused_journey(journey)
   except Exception:
    # Independent focused journeys already reset to the pristine DB template.
    # Report all failures in one shard instead of hiding later failures behind
    # the first assertion. A broken reset itself remains fatal.
    if primary_mode is not None: raise
    import traceback
    failed_journeys.append(journey)
    print('FOCUSED FAILURE',journey,'at',stage,flush=True)
    traceback.print_exc()
   else:
    print('FOCUSED RESULT',journey,checks,'cumulative checks passed',flush=True)
  if failed_journeys:
   raise RuntimeError('Focused journeys failed: '+', '.join(failed_journeys))
  active_mode=None
  if primary_mode in ('pickup-upgrade-only','return-review-upgrade-only'):
   run_focused_journey(primary_mode.removesuffix('-only'))
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode is None:
   raise SystemExit(0)
  if focused_journeys:
   reset_stores_and_api()
  stage='actual web export serving'
  class ExportHTML(html.parser.HTMLParser):
   def __init__(self): super().__init__(); self.assets=[]
   def handle_starttag(self,tag,attrs):
    a=dict(attrs)
    if tag=='script' and a.get('src'): self.assets.append(a['src'])
    if tag=='link' and a.get('rel')=='stylesheet' and a.get('href'): self.assets.append(a['href'])
  with urllib.request.urlopen(url+'/',timeout=5) as r:
   index_bytes=r.read()
   check('actual exported Web HTML served',r.status==200 and index_bytes==(APP/'dist/index.html').read_bytes())
   check('Web index no-store and nosniff',r.headers.get('Cache-Control')=='no-store' and r.headers.get('X-Content-Type-Options')=='nosniff')
  parser=ExportHTML();parser.feed(index_bytes.decode('utf-8'))
  check('Web index references built assets',len(parser.assets)>0)
  for asset in parser.assets:
   resolved=urllib.parse.urljoin(url+'/',asset)
   parsed=urllib.parse.urlparse(resolved)
   assert parsed.scheme+'://'+parsed.netloc==url
   source=APP/'dist'/parsed.path.lstrip('/')
   assert source.is_file()
   with urllib.request.urlopen(resolved,timeout=5) as r:
    assert r.status==200 and hashlib.sha256(r.read()).digest()==hashlib.sha256(source.read_bytes()).digest()
  check('all Web entry assets served byte-identically',True)
  check('source file not exposed',call(url,'/src/features/dashboard/MerchantWorkspace.tsx')[0]==404)
  check('backend file not exposed',call(url,'/backend/verify.py')[0]==404)
  check('asset directory listing denied',call(url,'/_expo/')[0]==404)
  stage='access tests'
  check('foreign Host rejected before Store access',get('/stores',a[1],{'Host':'untrusted.example.invalid'})[0]==403)
  check('missing token denied',get('/stores')[0]==401)
  check('forged actor header denied',get('/stores',h={'X-Probe-Actor':'1'})[0]==401)
  check('invalid token denied',get('/stores','invalid')[0]==401)
  check('unmapped identity denied',get('/stores',c[1])[0]==403)
  check('A list only own store',get('/stores',a[1])==(200,[{'id':10,'name':'Store A'}]))
  check('B list only own store',get('/stores',b[1])==(200,[{'id':20,'name':'Store B'}]))
  check('spoof actor ignored',get('/stores',a[1],{'X-Probe-Actor':'2'})==(200,[{'id':10,'name':'Store A'}]))
  check('A own detail',get('/stores/10',a[1])==(200,{'id':10,'name':'Store A'}))
  check('A cross-store denied',get('/stores/20',a[1])[0]==404)
  check('B cross-store denied',get('/stores/10',b[1])[0]==404)
  check('unknown store same status',get('/stores/999',a[1])[0]==404)
  check('malformed store id denied',get('/stores/abc',a[1])[0]==400)
  # Same saved collections are executed locally and in CI against disposable services.
  postman=os.environ.get('BTHWANI_POSTMAN')
  postman_reports=[]
  if postman:
   stage='Postman Store contract'
   postman=pathlib.Path(postman).resolve()
   postman_reports.append(run_collection(postman,ROOT/'postman/collections/merchant-store-contract',P/'contracts/http/openapi.json',
     {'baseUrl':url,'tokenA':a[1],'tokenB':b[1],'tokenUnmapped':c[1]},check))
  else:
   print('NOT RUN optional Postman contract checks (BTHWANI_POSTMAN unset)',flush=True)
  stage='privileges'
  check('runtime cannot write mapping or grants',sql("SELECT NOT has_table_privilege('scope_runtime','identity.identity_links','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','identity.store_access_grants','INSERT,UPDATE,DELETE')")=='t')
  stage='browser session qualification'
  class NoRedirect(urllib.request.HTTPRedirectHandler):
   def redirect_request(self,*args,**kwargs): return None
  def browser():
   jar=http.cookiejar.CookieJar()
   return urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar),NoRedirect()),jar
  def browser_call(opener,path,method='GET',body=None,headers=None):
   h={'Accept':'application/json',**(headers or {})}
   if method=='POST': h.setdefault('Origin',url)
   if body is not None: h['Content-Type']='application/json'
   req=urllib.request.Request(url+path,data=None if body is None else json.dumps(body).encode(),headers=h,method=method)
   try:
    with opener.open(req,timeout=5) as r:
     raw=r.read()
     try: payload=json.loads(raw)
     except ValueError: payload=None
     return r.status,payload
   except urllib.error.HTTPError as e: return e.code,None
  def login_flow(opener):
   status,flow=browser_call(opener,'/self-service/login/browser')
   if status!=200 or not flow: raise RuntimeError('browser login flow status '+str(status))
   csrf=next(n['attributes']['value'] for n in flow['ui']['nodes'] if n['attributes'].get('name')=='csrf_token')
   return '/self-service/login?flow='+flow['id'],csrf
  b1,j1=browser(); b2,j2=browser(); outsider,j3=browser()
  check('browser unauthenticated Store access denied',browser_call(b1,'/stores')[0]==401)
  path,csrf=login_flow(b1)
  body={'method':'password','identifier':a[2],'password':a[3],'csrf_token':csrf}
  check('cross-origin browser login blocked',browser_call(b1,path,'POST',body,{'Origin':'http://example.invalid'})[0]==403)
  check('missing CSRF token denied',browser_call(b1,path,'POST',{k:v for k,v in body.items() if k!='csrf_token'})[0] in (400,403))
  check('no session after missing CSRF',browser_call(b1,'/stores')[0]==401)
  path,csrf=login_flow(b1); body['csrf_token']=csrf
  check('incorrect CSRF token denied',browser_call(b1,path,'POST',{**body,'csrf_token':'invalid'})[0] in (400,403))
  check('no session after incorrect CSRF',browser_call(b1,'/stores')[0]==401)
  path,csrf=login_flow(b1);body['csrf_token']=csrf
  status,data=browser_call(b1,path,'POST',body)
  check('browser A login accepted',status in (200,204,302,303))
  check('browser login does not return native token',not isinstance(data,dict) or 'session_token' not in data)
  session_cookie=next((c for c in j1 if c.name=='ory_kratos_session'),None)
  check('browser session cookie is HttpOnly',session_cookie is not None and any(k.lower()=='httponly' for k in session_cookie._rest))
  check('browser A scoped list',browser_call(b1,'/stores')==(200,[{'id':10,'name':'Store A'}]))
  check('browser A other store denied',browser_call(b1,'/stores/20')[0]==404)
  check('native token plus cookie denied',browser_call(b1,'/stores',headers=token(b[1]))[0]==401)
  check('forged cookie denied',browser_call(outsider,'/stores',headers={'Cookie':'ory_kratos_session=invalid'})[0]==401)
  check('duplicate session cookie denied',browser_call(outsider,'/stores',headers={'Cookie':'ory_kratos_session='+session_cookie.value+'; ory_kratos_session='+session_cookie.value})[0]==401)
  path,csrf=login_flow(b2)
  status,_=browser_call(b2,path,'POST',{'method':'password','identifier':b[2],'password':b[3],'csrf_token':csrf})
  check('browser B login accepted',status in (200,204,302,303))
  check('browser B scoped list',browser_call(b2,'/stores')==(200,[{'id':20,'name':'Store B'}]))
  check('gateway does not expose provider admin',browser_call(outsider,'/admin/identities')[0]==404)
  draft={'name':'متجر تجريبي','requestId':'7e12f82c-ec9a-4b72-a013-02bdfeecb711'}
  def create(t,body=draft):return call(url,'/stores','POST',body,token(t))
  check('wrong identity context cannot create',call(url,'/stores','POST',draft,{**token(a[1]),'X-Merchant-Context':'0'*64})[0]==403)
  check('unmapped cannot create',create(c[1])[0]==403)
  check('invalid draft rejected',create(a[1],{**draft,'owner':2})[0]==400)
  check('foreign browser origin cannot create',browser_call(b1,'/stores','POST',draft,{'Origin':'https://example.invalid'})[0]==403)
  with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
   results=list(pool.map(create,[a[1]]*4))
  check('concurrent creation returns one Store',all(r==results[0] and r[0]==200 for r in results))
  created=results[0][1]
  check('single durable draft',sql("SELECT count(*) FROM merchants.store_drafts")=='1' and created['name']==draft['name'])
  check('unpublished owner Store keeps disabled schedule open without exposing schedule data publicly',store_projection(f"/stores/{created['id']}/availability",a[1])==(200,{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'scheduleEnabled':False,'openNow':True,'timeZone':'Asia/Aden','weeklyHours':[[],[],[],[],[],[],[]],'closedDates':[],'serviceAreas':[],'revision':'1'}))
  check('browser replay after unknown outcome',browser_call(b1,'/stores','POST',draft)==(200,created))
  check('changed request conflicts',create(a[1],{**draft,'name':'another'})[0]==409)
  check('other Merchant cannot replay',create(b[1])[0]==409)
  check('new Store isolated',get('/stores/'+str(created['id']),b[1])[0]==404)
  check('new Store readable by owner',get('/stores/'+str(created['id']),a[1])==(200,created))
  profile_path='/stores/'+str(created['id'])+'/draft'
  def save(body,t=a[1]):return call(url,profile_path,'PUT',draft_payload(body),token(t))
  status,profile=get(profile_path,a[1])
  check('draft begins incomplete and unpublished',status==200 and profile==dict(name=draft['name'],city='',address='',activity='',categoryId=None,revision='1',stage='draft'))
  check('incomplete submission denied',save({**profile,'stage':'submitted'})[0]==400)
  check('owner cannot self-publish',save({**profile,'stage':'published'})[0]==400)
  check('unmapped profile requests forbidden',get(profile_path,c[1])[0]==403 and save(profile,c[1])[0]==403)
  maximum=dict(profile,name='🍞'*100,city='🍞'*80,address='🍞'*240,activity='🍞'*80,revision='999')
  check('full escaped profile reaches revision validation',save(maximum)[0]==409)
  check('private draft hidden across Merchants',get(profile_path,b[1])[0]==404 and save(profile,b[1])[0]==404)
  check('browser origin required on edits',browser_call(b1,profile_path,'PUT',profile)[0]==403)
  sql(f"INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (2,{created['id']})")
  check('read grant cannot edit or inspect profile',get('/stores/'+str(created['id']),b[1])[0]==200 and get(profile_path,b[1])[0]==404 and save(profile,b[1])[0]==404)
  sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=2 AND store_id={created['id']}")
  profiles=[dict(profile,city='عدن',address='شارع تجريبي',activity='المخابز والحلويات',categoryId=store_category_id('المخابز والحلويات'),name=n) for n in ['متجر أول','متجر ثان']]
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   saved=list(pool.map(save,profiles))
  check('only one concurrent edit wins',sorted(r[0] for r in saved)==[200,409])
  winner=next(i for i,v in enumerate(saved) if v[0]==200)
  current=dict(profiles[winner],revision='2')
  check('retry after lost edit response is idempotent',save(profiles[winner])==(200,current) and get(profile_path,a[1])==(200,current))
  check('Store detail reflects edit',get('/stores/'+str(created['id']),a[1])[1]['name']==current['name'])
  submitted=dict(current,stage='submitted',revision='3')
  check('owner submits complete profile',save(dict(current,stage='submitted'))==(200,submitted))
  check('submitted profile locked',save(dict(submitted,name='تغيير'))[0]==409 and save(dict(submitted,stage='draft',city='صنعاء'))[0]==409)
  check('withdraw preserves profile',save(dict(submitted,stage='draft'))==(200,dict(current,revision='4')))
  stage='operator review and public discovery'
  op=register(5); d=register(6)
  sql(f"INSERT INTO identity.people VALUES(5),(6); INSERT INTO identity.identity_links VALUES ('{op[0]}',5),('{d[0]}',6); INSERT INTO operators.operators VALUES(201,5,'active'); INSERT INTO merchants.merchants VALUES(106,6,'active')")
  check('runtime cannot assign operators directly',sql("SELECT NOT has_table_privilege('scope_runtime','operators.operators','INSERT,UPDATE,DELETE')")=='t')
  pub_req=dict(name='متجر للنشر',requestId='8a21f44b-1122-4a9b-8e23-92f1e1a0d111')
  st,pub_store=create(d[1],pub_req)
  check('merchant D creates draft for publication',st==200 and pub_store['name']==pub_req['name'])
  pub_id=pub_store['id']
  pub_profile_path=f'/stores/{pub_id}/draft'
  pub_draft=dict(name=pub_req['name'],city='صنعاء',address='شارع الزبيري',categoryId=store_category_id('البقالات والسوبر ماركت'),revision='1',stage='submitted')
  st,pub_submitted=call(url,pub_profile_path,'PUT',pub_draft,token(d[1]))
  check('merchant D submits complete store',st==200 and pub_submitted['stage']=='submitted' and pub_submitted['revision']=='2')
  check('non-operators denied submission queue',get('/operator/store-submissions',a[1])[0]==403 and get('/operator/store-submissions',c[1])[0]==403)
  check('non-operators denied review decision',call(url,f'/operator/store-submissions/{pub_id}/decision','POST',{'decision':'publish','revision':'2','note':''},token(a[1]))[0]==403 and call(url,f'/operator/store-submissions/{pub_id}/decision','POST',{'decision':'publish','revision':'2','note':''},token(c[1]))[0]==403)
  check('submitted store absent from public discovery',store_projection('/public/stores')==(200,[]) and store_projection(f'/public/stores/{pub_id}')[0]==404)
  st,subs=get('/operator/store-submissions',op[1])
  check('operator sees submitted store in queue',st==200 and any(s['id']==pub_id and s['stage']=='submitted' and s['revision']=='2' for s in subs))
  def decide(decision,revision,note='',t=op[1]):
   return call(url,f'/operator/store-submissions/{pub_id}/decision','POST',{'decision':decision,'revision':revision,'note':note},token(t))
  check('return_to_draft requires non-empty note',decide('return_to_draft','2','')[0]==400 and decide('return_to_draft','2','   ')[0]==400)
  st,returned=decide('return_to_draft','2','يرجى توضيح رقم المبنى')
  check('operator returns submission to draft with note',st==200 and returned['stage']=='draft' and returned['revision']=='3' and returned['reviewNote']=='يرجى توضيح رقم المبنى')
  check('returned store absent from submission queue and public discovery',get('/operator/store-submissions',op[1])==(200,[]) and store_projection('/public/stores')==(200,[]))
  st,resub=call(url,pub_profile_path,'PUT',dict(pub_draft,address='شارع الزبيري مبنى 5',revision='3',stage='submitted'),token(d[1]))
  check('merchant D edits and resubmits returned draft',st==200 and resub['stage']=='submitted' and resub['revision']=='4')
  sql("UPDATE operators.operators SET state='suspended' WHERE id=201")
  check('suspended operator denied queue and decision',get('/operator/store-submissions',op[1])[0]==403 and decide('publish','4','')[0]==403)
  sql("UPDATE operators.operators SET state='active' WHERE id=201")
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   pub_results=list(pool.map(lambda note:decide('publish','4',note),['اعتماد أول','اعتماد ثان']))
  check('only one concurrent publish wins',sorted(r[0] for r in pub_results)==[200,409])
  pub_win=next(r[1] for r in pub_results if r[0]==200)
  check('published submission has revision 5',pub_win['stage']=='published' and pub_win['revision']=='5')
  check('publish retry is idempotent',decide('publish','4',pub_win['reviewNote'])==(200,pub_win))
  consent=call(url,f'/stores/{pub_id}/marketplace-consent','PUT',{'allowed':True,'revision':'1'},token(d[1]))
  check('merchant consents to marketplace discovery',consent[0]==200 and consent[1]['allowed'])
  empty_hours=[[],[],[],[],[],[],[]]
  all_day_hours=[[{'opensAt':'00:00','closesAt':'24:00'}] for _ in range(7)]
  expected_pub={'id':pub_id,'name':pub_req['name'],'city':'صنعاء','address':'شارع الزبيري مبنى 5','activity':'البقالات والسوبر ماركت','categoryId':store_category_id('البقالات والسوبر ماركت'),'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'scheduleEnabled':False,'openNow':True,'timeZone':'Asia/Aden','weeklyHours':empty_hours,'serviceAreas':[],'rating':{'count':0,'total':0}}
  published_at=get(f'/public/stores/{pub_id}?includePublicationTime=true')[1]['publishedAt']
  stored_at=sql(f"SELECT to_char(published_at AT TIME ZONE 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"') FROM merchants.store_drafts WHERE store_id={pub_id}")
  check('public Store publication time matches its owner',datetimelib.datetime.fromisoformat(published_at.replace('Z','+00:00'))==datetimelib.datetime.fromisoformat(stored_at.replace('Z','+00:00')))
  check('published store visible via public discovery without auth',store_projection('/public/stores')==(200,[expected_pub]) and store_projection(f'/public/stores/{pub_id}')==(200,expected_pub))
  check('marketplace consent does not grant search indexing',get(f'/public/stores/{pub_id}?includeServiceAreas=true')[1]['indexable'] is False)
  boundary_schedule=json.dumps([[{'opensAt':'22:00','closesAt':'02:00'}],[],[],[],[],[],[]])
  boundary_results=sql(f"""BEGIN;
    UPDATE merchants.store_availability SET schedule_enabled=true,weekly_hours='{boundary_schedule}'::jsonb WHERE store_id={pub_id};
    WITH sunday AS (SELECT date_trunc('week',DATE '2026-12-21'::timestamp)-interval '1 day' AS local_date),
    instants AS (SELECT n,local_date+time_offset AS local_time FROM sunday CROSS JOIN (VALUES
      (1,interval '21 hours 59 minutes'),(2,interval '22 hours'),
      (3,interval '1 day 1 hour 59 minutes'),(4,interval '1 day 2 hours')
    ) AS t(n,time_offset))
    SELECT string_agg(merchants.store_schedule_open({pub_id},local_time AT TIME ZONE 'Asia/Aden')::text,',' ORDER BY n) FROM instants;
    ROLLBACK;""")
  check('weekly schedule uses Sunday rollover and inclusive-open exclusive-close Aden boundaries','false,true,true,false' in boundary_results.splitlines())
  st,d_profile=get(pub_profile_path,d[1])
  check('merchant sees published stage and cannot edit or withdraw',st==200 and d_profile['stage']=='published' and call(url,pub_profile_path,'PUT',draft_payload(dict(d_profile,stage='draft')),token(d[1]))[0]==409)
  stage='store catalog and offers'
  check('runtime cannot write catalog items directly',sql("SELECT NOT has_table_privilege('scope_runtime','catalog.store_items','INSERT,UPDATE,DELETE')")=='t')
  check('unpublished store public catalog returns 404',get(f"/public/stores/{created['id']}/items")[0]==404)
  item_req={'requestId':'f1b30f1e-2233-4a55-9b66-112233445566','title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER','stockQty':10,'available':True}
  def seed_legacy_offer(t,body=item_req,sid=pub_id):return seed_legacy_item(f'/stores/{sid}/items',body,token(t))
  with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
   item_results=list(pool.map(seed_legacy_offer,[d[1]]*4))
  check('concurrent catalog item creation returns one item',all(r==item_results[0] and r[0]==200 for r in item_results))
  item1=item_results[0][1]
  check('single durable catalog item and authoritative stock created',sql("SELECT count(*) FROM catalog.store_items")=='1' and sql("SELECT available_qty FROM inventory.stock")=='10' and item1['revision']=='1' and item1['stockQty']==10)
  stage='catalog budget preview'
  budget_path=f'/public/stores/{pub_id}/basket-budget-preview'
  budget_input={'currency':'YER','budgetMinor':400,'items':[{'itemId':item1['id'],'quantity':2}]}
  stock_before_budget=get(f'/public/stores/{pub_id}/items')[1]
  st,budget_result=call(url,budget_path,'POST',budget_input)
  check('budget preview uses current prices and reports overage without reserving stock',
   st==200 and budget_result['subtotalMinor']==500 and budget_result['remainingMinor']==-100 and
   budget_result['items'][0]['priceMinor']==250 and get(f'/public/stores/{pub_id}/items')[1]==stock_before_budget)
  check('budget preview refuses wrong currency, insufficient stock and duplicate lines',
   call(url,budget_path,'POST',{**budget_input,'currency':'USD'})[0]==409 and
   call(url,budget_path,'POST',{**budget_input,'items':[{'itemId':item1['id'],'quantity':11}]})[0]==409 and
   call(url,budget_path,'POST',{**budget_input,'items':budget_input['items']*2})[0]==400)
  def unit_history_fixture(additional=False):
   body={'requestId':'b3600000-0000-4000-8000-000000000006' if additional else 'b3600000-0000-4000-8000-000000000001','title':'Additional offer fixture' if additional else 'Explicit unit recount fixture','unit':'piece','priceMinor':100,'currency':'YER','stockQty':7,'available':False}
   status,item=seed_legacy_offer(d[1],body)
   check('unit history fixture created with original count',status==200 and item['stockQty']==7)
   item_url=f"/stores/{pub_id}/items/{item['id']}"
   update={k:body[k] for k in ('title','unit','priceMinor','currency','stockQty','available')}
   status,changed=call(url,item_url,'PUT',{**update,'unit':'box','stockQty':2,'revision':item['revision']},token(d[1]))
   check('explicit unit recount stores new count without inventing conversion',status==200 and changed['unit']=='box' and changed['stockQty']==2)
   status,history=get(item_url+'/stock',d[1])
   check('stock movement preserves both historical unit bases',status==200 and history['recentMovements'][0]['kind']=='unit_recount' and history['recentMovements'][0]['previousUnit']=='piece' and history['recentMovements'][0]['availableBefore']==7 and history['recentMovements'][0]['unit']=='box' and history['recentMovements'][0]['availableAfter']==2)
   return item['id']
  def movement_history_fixture():
   body={'requestId':'b3600000-0000-4000-8000-000000000002','title':'Synthetic paged movement history','unit':'piece','priceMinor':100,'currency':'YER','stockQty':7,'available':False}
   status,item=seed_legacy_offer(d[1],body)
   assert status==200
   item_path=f"/stores/{pub_id}/items/{item['id']}"
   stock_path=item_path+'/stock'
   for n in range(22):
    next_item={k:body[k] for k in ('title','unit','priceMinor','currency','available')}
    st,updated=call(url,item_path,'PUT',{**next_item,'stockQty':8 if n%2==0 else 7,'revision':item['revision']},token(d[1]))
    if st!=200:raise RuntimeError('movement history fixture recount failed')
    item=updated
   status,recent=get(stock_path,d[1])
   check('existing stock snapshot remains bounded to its original 20 rows',status==200 and recent['moreMovements'] and len(recent['recentMovements'])==20)
   anchor=recent['recentMovements'][-1]['id']
   endpoint=stock_path+'/movements'
   path=endpoint+'?before='+anchor
   status,older=get(path,d[1])
   ids=[int(m['id']) for m in recent['recentMovements']+older['movements']]
   check('scoped cursor walks all 23 original movements without overlap',status==200 and older['storeId']==pub_id and older['itemId']==item['id'] and older['stockId']==recent['stockId'] and not older['more'] and len(set(ids))==len(ids)==23 and ids==sorted(ids,reverse=True) and older['movements'][-1]['kind']=='opening')
   check('movement cursor validates range, owner and stock identity',get(path,a[1])[0]==404 and call(url,path)[0]==401 and all(get(endpoint+'?before='+bad,d[1])[0]==400 for bad in ('01','0','9223372036854775808',anchor+'&before='+anchor)) and get(f"/stores/{pub_id}/items/{item1['id']}/stock/movements?before="+anchor,d[1])[0]==404)
   next_item={k:body[k] for k in ('title','unit','priceMinor','currency','available')}
   status,_=call(url,item_path,'PUT',{**next_item,'stockQty':8,'revision':item['revision']},token(d[1]))
   check('a newer recount does not move the previous cursor boundary',status==200 and get(path,d[1])==(200,older))
   check('runtime cannot read the unscoped movement helper',sql("SELECT NOT has_function_privilege('scope_runtime','inventory.stock_movements_page(uuid,bigint)','EXECUTE')")=='t')
   return item['id']
  def reservation_history_fixture():
   body={'requestId':'b3600000-0000-4000-8000-000000000003','title':'Synthetic paged reservation history','unit':'piece','priceMinor':100,'currency':'YER','stockQty':7,'available':False}
   status,item=seed_legacy_offer(d[1],body)
   assert status==200
   stock_path=f"/stores/{pub_id}/items/{item['id']}/stock"
   # Historical released rows in this disposable DB; deliberately tie timestamps
   # and place a low order ID later in time to exercise both keyset components.
   def insert_history(low,high,when):
    sql(f"""WITH inserted AS (
       INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at)
       SELECT n,gen_random_uuid(),8999,{pub_id},'cancelled','YER',100,'{when}'::timestamptz
       FROM generate_series({low},{high}) AS n RETURNING id,created_at
      )
      INSERT INTO inventory.reservations(order_id,stock_id,unit,quantity,state,origin,recorded_at)
      SELECT id,(SELECT stock_id FROM catalog.store_items WHERE id={item['id']}),'piece',1,'released','legacy_snapshot',created_at FROM inserted;""")
   sql('INSERT INTO identity.people(id) VALUES (8999)')
   insert_history(9010,9051,'2026-01-01')
   insert_history(9001,9001,'2026-01-02')
   status,recent=get(stock_path,d[1])
   anchor=recent['recentReservations'][-1]['orderId']
   endpoint=stock_path+'/reservations'
   path=f'{endpoint}?before={anchor}'
   st,second=get(path,d[1])
   last_anchor=second['reservations'][-1]['orderId']
   last_status,third=get(f'{endpoint}?before={last_anchor}',d[1])
   ids=[row['orderId'] for row in recent['recentReservations']+second['reservations']+third['reservations']]
   check('bounded reservation cursor preserves timestamps and breaks ties by order ID',status==st==last_status==200 and recent['moreReservations'] and second['more'] and not third['more'] and ids==[9001,*range(9051,9009,-1)] and second['stockId']==recent['stockId'])
   check('reservation failures never expose unrelated stock or an invalid cursor',get(path,a[1])[0]==404 and call(url,path)[0]==401 and get(f"/stores/{pub_id}/items/{item1['id']}/stock/reservations?before={anchor}",d[1])[0]==404 and all(get(f'{endpoint}?before={bad}',d[1])[0]==400 for bad in ('01','0','9007199254740992',f'{anchor}&before={anchor}')))
   insert_history(9002,9002,'2026-01-03')
   check('new reservations do not shift an existing cursor and history does not modify available or held quantity',get(path,d[1])==(200,second) and get(stock_path,d[1])[1]['heldQty']=='0' and get(stock_path,d[1])[1]['availableQty']==7)
   return item['id']
  def catalogue_browser(captain_id):
   reservation_id=reservation_history_fixture()
   try:
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/catalogue-browser.cjs'],input=json.dumps([url,d[2],d[3],pub_store['name'],pub_id,unit_history_fixture(),captain_id,movement_history_fixture(),reservation_id,unit_history_fixture(True)]),text=True,timeout=105,check=True)
   finally:
    # Only the temporary read-only history created by this fixture, in the
    # isolated qualification DB. General reconciliation must see real effects.
    sql(f"""BEGIN;
      DELETE FROM inventory.reservations WHERE stock_id=(SELECT stock_id FROM catalog.store_items WHERE id={reservation_id})
        AND order_id IN (SELECT id FROM commerce.orders WHERE customer_person_id=8999 AND store_id={pub_id});
      DELETE FROM commerce.orders WHERE customer_person_id=8999 AND store_id={pub_id};
      DELETE FROM identity.people WHERE id=8999;
      COMMIT;""")
  def qualify_catalogue_and_affiliation():
   # Use a fresh person. Other journeys preserve inactive Store memberships,
   # and the Add control correctly refuses a second link for those people.
   person_id=int(sql("WITH fresh AS (INSERT INTO identity.people (id) SELECT max(id)+1 FROM identity.people RETURNING id) SELECT id FROM fresh"))
   operator_path=f'/operator/captains/{person_id}'
   store_path=f'/stores/{pub_id}/captains/{person_id}'
   eligible={'personId':person_id,'active':True}
   check('fresh synthetic Captain is eligible and not affiliated',
         call(url,operator_path,'PUT',{'active':True},token(op[1]))==(200,eligible) and
         all(row['personId']!=person_id for row in get(f'/stores/{pub_id}/captains',d[1])[1]))
   catalogue_browser(person_id)
   check('actual Merchant exact captain input links only intended person',
         {**eligible,'captainActive':True} in get(f'/stores/{pub_id}/captains',d[1])[1])
   check('isolated affiliation fixture deactivated',
         call(url,store_path,'PUT',{'active':False},token(d[1]))==(200,{'personId':person_id,'active':False,'captainActive':True}) and
         call(url,operator_path,'PUT',{'active':False},token(op[1]))==(200,{'personId':person_id,'active':False}))
  if primary_mode=='purchase-receipt-history-only':
   qualify_purchase_receipt_history(d,b,op,pub_req,pub_id,item1)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='stock-count-only':
   qualify_stock_count(d,b,op,pub_req,pub_id,item1)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='replenishment-only':
   qualify_replenishment(d,b,a,pub_id,pub_req['name'],item1['id'])
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='catalogue-pages-only':
   qualify_catalogue_pages(d,b,pub_id,item1,op)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='marketplace-basket-only':
   qualify_marketplace_basket(d,op,pub_id,item1)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='public-gtin-only':
   stage='focused public barcode discovery'
   with (P/'database/tests/marketplace_barcode_discovery.sql').open() as fixture:
    result=sp.run(['docker','exec','-i',db,'psql','-Xq','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],stdin=fixture,capture_output=True,text=True,timeout=60)
   if result.returncode:print('Barcode SQL fixture:',result.stderr,flush=True)
   check('barcode marketplace consent SQL fixture',result.returncode==0)
   qualify_public_gtin(d,pub_id,item1)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  if primary_mode=='catalogue-browser-only':
   stage='focused catalogue creation remount journey'
   qualify_catalogue_and_affiliation()
   check('focused catalogue creation remount journey',True)
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  check('runtime has no direct inventory mutation or private stock operation',sql("SELECT NOT has_table_privilege('scope_runtime','inventory.stock','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','inventory.reserve(bigint,uuid,text,integer)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.finish_reservation(bigint,uuid,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','inventory.recount_available(uuid,text,integer)','EXECUTE') AND NOT has_table_privilege('scope_runtime','inventory.reservations','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','inventory.movements','INSERT,UPDATE,DELETE')")=='t')
  private_identity_sql="SELECT concat_ws(':',i.sku_id,k.variant_id,v.product_id) FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id WHERE i.id="+str(item1['id'])
  private_identity=sql(private_identity_sql)
  check('one distinct private product variant and SKU created on concurrent retry',len(set(private_identity.split(':')))==3 and sql("SELECT (SELECT count(*) FROM catalog.products)=1 AND (SELECT count(*) FROM catalog.variants)=1 AND (SELECT count(*) FROM catalog.store_skus)=1")=='t')
  check('runtime cannot mutate private identity or call internal creation',sql("SELECT NOT has_table_privilege('scope_runtime','catalog.products','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','catalog.variants','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','catalog.store_skus','INSERT,UPDATE,DELETE') AND NOT has_function_privilege('scope_runtime','catalog.initialize_private_sku(bigint,text)','EXECUTE') AND NOT has_function_privilege('scope_runtime','catalog.rename_private_product(uuid,bigint,text)','EXECUTE')")=='t')
  check('changed catalog requestId conflicts',seed_legacy_offer(d[1],{**item_req,'title':'مختلف'})[0]==409)
  receipt_path=f"/stores/{pub_id}/item-creations/{item_req['requestId']}"
  expected_creation_receipt={'storeId':pub_id,'itemId':item1['id'],**item_req}
  check('private creation receipt binds exact original input and item identity',get(receipt_path,d[1])==(200,expected_creation_receipt) and sql("SELECT count(*) FROM catalog.private_offer_intents")=='1')
  check('private creation receipt is scoped and private',get(receipt_path,a[1])[0]==404 and get(receipt_path,c[1])[0]==403 and call(url,receipt_path)[0]==401 and get(receipt_path.replace(f'/stores/{pub_id}/',f"/stores/{created['id']}/"),d[1])[0]==404 and sql("SELECT NOT has_table_privilege('scope_runtime','catalog.private_offer_intents','SELECT,INSERT,UPDATE,DELETE')")=='t')
  check('other merchant and unmapped denied store items',get(f'/stores/{pub_id}/items',a[1])[0]==404 and seed_legacy_offer(a[1])[0]==404 and get(f'/stores/{pub_id}/items',c[1])[0]==403 and seed_legacy_offer(c[1])[0]==403)
  hidden_req={'requestId':'e2c41f2a-3344-4b66-8c77-223344556677','title':'منتج مخفي','unit':'قطعة','priceMinor':500,'currency':'YER','stockQty':5,'available':False}
  st,item2=seed_legacy_offer(d[1],hidden_req)
  check('merchant D creates unavailable item',st==200 and item2['available'] is False)
  check('owner sees both items',len(get(f'/stores/{pub_id}/items',d[1])[1])==2)
  expected_public_item={'id':item1['id'],'storeId':pub_id,'title':'خبز بر','unit':'رغيف','priceMinor':250,'currency':'YER','stockQty':10}
  check('public catalog shows only available in-stock items',get(f'/public/stores/{pub_id}/items')==(200,[expected_public_item]))
  up1={'title':'خبز بر','unit':'رغيف','priceMinor':300,'currency':'YER','stockQty':0,'available':True,'revision':'1'}
  up2={'title':'خبز بر','unit':'رغيف','priceMinor':350,'currency':'YER','stockQty':4,'available':True,'revision':'1'}
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   up_results=list(pool.map(lambda b:call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',b,token(d[1])),[up1,up2]))
  check('only one concurrent item update wins',sorted(r[0] for r in up_results)==[200,409])
  up_win_idx=next(i for i,r in enumerate(up_results) if r[0]==200)
  up_win_body=[up1,up2][up_win_idx]
  up_win_resp=up_results[up_win_idx][1]
  check('item update retry is idempotent',call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',up_win_body,token(d[1]))==(200,up_win_resp))
  check('other merchant cannot update item',call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',{**up_win_body,'revision':'2'},token(a[1]))[0]==404)
  restored_item={'title':'خبز بر','unit':'رغيف','priceMinor':300,'currency':'YER','stockQty':5,'available':True,'revision':'2'}
  st,item1_final=call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',restored_item,token(d[1]))
  check('merchant restores item stock for public catalog',st==200 and item1_final['revision']=='3' and item1_final['stockQty']==5)
  check('historical fixture replay returns the current offer without changing its original receipt',seed_legacy_offer(d[1])==(200,item1_final) and get(receipt_path,d[1])==(200,expected_creation_receipt) and sql("SELECT count(*) FROM catalog.store_items")=='2' and sql("SELECT count(*) FROM inventory.stock")=='2')
  check('mutable current values cannot replace original creation intent',seed_legacy_offer(d[1],{**item_req,**{k:item1_final[k] for k in ('title','unit','priceMinor','currency','stockQty','available')}})[0]==409)
  check('historical product identity remains unchanged after offer edits',sql(private_identity_sql)==private_identity and sql("SELECT p.title FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id WHERE i.id="+str(item1['id']))==restored_item['title'])
  expected_public_updated={'id':item1['id'],'storeId':pub_id,'title':'خبز بر','unit':'رغيف','priceMinor':300,'currency':'YER','stockQty':5}
  check('public catalog reflects updated item',get(f'/public/stores/{pub_id}/items')==(200,[expected_public_updated]))
  sql("UPDATE merchants.merchants SET state='suspended' WHERE id=106")
  check('suspended merchant hides published store and catalog immediately',store_projection('/public/stores')==(200,[]) and store_projection(f'/public/stores/{pub_id}')[0]==404 and get(f'/public/stores/{pub_id}/items')[0]==404)
  sql("UPDATE merchants.merchants SET state='active' WHERE id=106")
  check('reactivated merchant restores published store and catalog',store_projection('/public/stores')==(200,[expected_pub]) and store_projection(f'/public/stores/{pub_id}')==(200,expected_pub) and get(f'/public/stores/{pub_id}/items')==(200,[expected_public_updated]))
  stage='orders and atomic stock reservation'
  check('runtime cannot write orders directly',sql("SELECT NOT has_table_privilege('scope_runtime','commerce.orders','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','commerce.order_items','INSERT,UPDATE,DELETE')")=='t')
  ord_req={'requestId':'c1111111-1111-4111-8111-111111111111','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':2}]}
  quote={k:expected_public_updated[k] for k in ('title','unit','priceMinor','currency')}
  def reviewed(expected):
   return {**ord_req,'items':[{**ord_req['items'][0],'expected':expected}]}
  for field,value in [('priceMinor',299),('currency','USD'),('title','مختلف'),('unit','عبوة')]:
   check('stale offer rolls back '+field,call(url,'/orders','POST',reviewed({**quote,field:value}),token(a[1]))[0]==409 and get('/orders',a[1])==(200,[]) and get(f'/public/stores/{pub_id}/items')==(200,[expected_public_updated]))
  check('unmapped cannot create order',call(url,'/orders','POST',ord_req,token(c[1]))[0]==403)
  check('unpublished store order rejected',call(url,'/orders','POST',{**ord_req,'storeId':created['id']},token(a[1]))[0]==404)
  check('unavailable item order rejected',call(url,'/orders','POST',{'requestId':'c2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item2['id'],'quantity':1}]},token(a[1]))[0]==409)
  with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
   ord_results=list(pool.map(lambda t:call(url,'/orders','POST',reviewed(quote),token(t)),[a[1]]*4))
  check('concurrent order creation returns one order',all(r==ord_results[0] and r[0]==200 for r in ord_results))
  o1=ord_results[0][1]
  check('order reserves stock and computes total',o1['status']=='pending' and o1['totalMinor']==600 and o1['revision']=='1' and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==3)
  check('single offer with a held obligation cannot relabel stock',call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',{**restored_item,'unit':'box','stockQty':3,'revision':'4'},token(d[1]))[0]==409 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==3)
  check('changed order requestId conflicts',call(url,'/orders','POST',{**ord_req,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))[0]==409)
  check('other customer cannot access or cancel order',get('/orders',b[1])==(200,[]) and get(f"/orders/{o1['id']}",b[1])[0]==404 and call(url,f"/orders/{o1['id']}/cancel",'POST',{'revision':'1'},token(b[1]))[0]==404)
  race_a={'requestId':'c3333333-3333-4333-8333-333333333333','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':2}]}
  race_b={'requestId':'c4444444-4444-4444-8444-444444444444','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':2}]}
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   race_results=list(pool.map(lambda p:call(url,'/orders','POST',p[1],token(p[0])),[(a[1],race_a),(b[1],race_b)]))
  check('competing checkouts allow exact single winner without oversell',sorted(r[0] for r in race_results)==[200,409] and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==1)
  race_win_idx=next(i for i,r in enumerate(race_results) if r[0]==200)
  o_win=race_results[race_win_idx][1]
  win_tok=[a[1],b[1]][race_win_idx]
  st,o1_cancelled=call(url,f"/orders/{o1['id']}/cancel",'POST',{'revision':'1'},token(a[1]))
  check('customer cancel restores stock',st==200 and o1_cancelled['status']=='cancelled' and o1_cancelled['revision']=='2' and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==3)
  check('double cancel is idempotent without double restore',call(url,f"/orders/{o1['id']}/cancel",'POST',{'revision':'1'},token(a[1]))==(200,o1_cancelled) and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==3)
  check('pre-reservation edit cannot overwrite current stock',call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',{**restored_item,'revision':'3'},token(d[1]))[0]==409)
  # Two reservations and one cancellation have advanced revision 3 to 6.
  st,item1_repriced=call(url,f"/stores/{pub_id}/items/{item1['id']}",'PUT',{'title':'خبز بر','unit':'رغيف','priceMinor':450,'currency':'YER','stockQty':3,'available':True,'revision':'6'},token(d[1]))
  check('price change preserves existing order snapshot',st==200 and item1_repriced['revision']=='7' and get(f"/orders/{o_win['id']}",win_tok)[1]['totalMinor']==600 and get(f"/orders/{o_win['id']}",win_tok)[1]['items'][0]['unitPriceMinor']==300)
  check('replay checks original snapshot after repricing',call(url,'/orders','POST',reviewed(quote),token(a[1]))==(200,o1_cancelled) and call(url,'/orders','POST',reviewed({**quote,'priceMinor':450}),token(a[1]))[0]==409)
  check('non-owner denied store orders',get(f'/stores/{pub_id}/orders',a[1])[0]==404 and call(url,f"/stores/{pub_id}/orders/{o_win['id']}/transition",'POST',{'action':'reject','revision':'1'},token(a[1]))[0]==404)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','merchant-rejection'],input=json.dumps([url,a[2:],b[2:],d[2:],{'reject':o_win,'stockBefore':3},expected_pub['name']]),text=True,timeout=75,check=True)
   st,o_rejected=get(f"/orders/{o_win['id']}",win_tok)
  else:
   st,o_rejected=call(url,f"/stores/{pub_id}/orders/{o_win['id']}/transition",'POST',{'action':'reject','revision':'1'},token(d[1]))
  check('merchant reject restores reserved stock once',st==200 and o_rejected['status']=='rejected' and o_rejected['revision']=='2' and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==5 and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={o_win['id']} AND kind='release'")=='1')
  st,o3=call(url,'/orders','POST',{'requestId':'c5555555-5555-4555-8555-555555555555','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('customer creates order for full fulfillment transition',st==200 and o3['totalMinor']==450 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==4)
  st,o3_acc=call(url,f"/stores/{pub_id}/orders/{o3['id']}/transition",'POST',{'action':'accept','revision':'1'},token(d[1]))
  check('merchant accepts order and customer cannot cancel accepted order',st==200 and o3_acc['status']=='accepted' and o3_acc['revision']=='2' and call(url,f"/orders/{o3['id']}/cancel",'POST',{'revision':'2'},token(a[1]))[0]==409)
  check('invalid order transition rejected',call(url,f"/stores/{pub_id}/orders/{o3['id']}/transition",'POST',{'action':'complete','revision':'2'},token(d[1]))[0]==409)
  st,o3_ready=call(url,f"/stores/{pub_id}/orders/{o3['id']}/transition",'POST',{'action':'mark_ready','revision':'2'},token(d[1]))
  check('merchant marks order ready',st==200 and o3_ready['status']=='ready' and o3_ready['revision']=='3')
  st,o3_done=call(url,f"/stores/{pub_id}/orders/{o3['id']}/transition",'POST',{'action':'complete','revision':'3'},token(d[1]))
  check('merchant completes order',st==200 and o3_done['status']=='completed' and o3_done['revision']=='4')
  check('walk-in completion consumes reservation without a second stock debit',sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={o3['id']}")=='consumed:1' and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={o3['id']} AND kind='consume' AND available_before=available_after")=='1' and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==4)
  stage='finance double-entry ledger'
  check('runtime cannot write finance tables directly',sql("SELECT NOT has_table_privilege('scope_runtime','finance.accounts','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','finance.journal_entries','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','finance.postings','INSERT,UPDATE,DELETE')")=='t')
  credit_req={'requestId':'d1111111-1111-4111-8111-111111111111','personId':1,'amountMinor':1000,'currency':'YER'}
  check('non-operator denied wallet credit',credit_fixture(credit_req,token(a[1]))[0]==403)
  with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
   cred_results=list(pool.map(lambda _:credit_fixture(credit_req,token(op[1])),range(3)))
  check('concurrent wallet credit idempotent',all(r==cred_results[0] and r[0]==200 for r in cred_results))
  check('customer wallet reflects credit',get('/wallet',a[1])[1][0]['balanceMinor']==1000 and get('/wallet',a[1])[1][0]['currency']=='YER')
  check('changed wallet credit requestId conflicts',credit_fixture({**credit_req,'amountMinor':500},token(op[1]))[0]==409)
  st,o4=call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('customer creates order o4 for payment and settlement',st==200 and o4['totalMinor']==450)
  check('settle without escrow hold rejected',call(url,f"/stores/{pub_id}/orders/{o3['id']}/settle",'POST',{'commissionBps':500},token(d[1]))[0]==409)
  pay_req=reviewed_payment(call,url,o4['id'],'d3333333-3333-4333-8333-333333333333',token(a[1]))
  with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
   pay_results=list(pool.map(lambda _:call(url,f"/orders/{o4['id']}/pay",'POST',pay_req,token(a[1])),range(3)))
  check('concurrent order pay holds escrow once',all(r==pay_results[0] and r[0]==200 for r in pay_results))
  check('customer wallet debited once on hold',get('/wallet',a[1])[1][0]['balanceMinor']==550)
  check('customer sees held payment',get(f"/orders/{o4['id']}",a[1])[1]['paymentStatus']=='held')
  check('other customer cannot pay or refund order',call(url,f"/orders/{o4['id']}/pay",'POST',pay_req,token(b[1]))[0]==404 and call(url,f"/orders/{o4['id']}/refund",'POST',{},token(b[1]))[0]==404)
  legacy_avail_path=f'/stores/{pub_id}/availability'
  avail_path=legacy_avail_path+'?includeServiceAreas=true'
  default_availability={'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'scheduleEnabled':False,'openNow':True,'timeZone':'Asia/Aden','weeklyHours':empty_hours,'closedDates':[],'serviceAreas':[],'revision':'1'}
  check('default store availability is open and scoped with no invented hours',get(avail_path,d[1])==(200,default_availability) and get(avail_path,a[1])[0]==404 and get(avail_path,c[1])[0]==403 and call(url,avail_path)[0]==401)
  check('invalid store availability and weekly hours payloads rejected',call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'سبب','pickupEnabled':True,'deliveryEnabled':True,'revision':'1'},token(d[1]))[0]==400 and call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':False,'deliveryEnabled':False,'revision':'1'},token(d[1]))[0]==400 and call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'جرد','pickupEnabled':True,'deliveryEnabled':True,'revision':'1','weeklyHours':empty_hours},token(d[1]))[0]==400 and call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'جرد','pickupEnabled':True,'deliveryEnabled':True,'revision':'1','scheduleEnabled':True,'weeklyHours':[[{'opensAt':'22:00','closesAt':'02:00'}],[{'opensAt':'01:59','closesAt':'03:00'}],[],[],[],[],[]]},token(d[1]))[0]==400 and call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'جرد','pickupEnabled':True,'deliveryEnabled':True,'revision':'1'},token(a[1]))[0]==404 and call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'جرد','pickupEnabled':True,'deliveryEnabled':True,'revision':'1'},token(c[1]))[0]==403)
  stock_before_schedule=get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']
  st,closed_availability=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'1','scheduleEnabled':True,'weeklyHours':empty_hours},token(d[1]))
  closed_public={**expected_pub,'scheduleEnabled':True,'openNow':False}
  check('merchant can explicitly close every day and Customer discovery reflects Aden hours',st==200 and closed_availability=={'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'scheduleEnabled':True,'openNow':False,'timeZone':'Asia/Aden','weeklyHours':empty_hours,'closedDates':[],'serviceAreas':[],'revision':'2'} and store_projection(f'/public/stores/{pub_id}')==(200,closed_public))
  blocked_schedule=call(url,'/orders','POST',{'requestId':'d3030303-0303-4303-8303-030303030301','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  replay_during_schedule=call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('closed weekly hours block only new checkout without reserving stock while prior request replays',blocked_schedule[0]==409 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_schedule and replay_during_schedule[0]==200 and replay_during_schedule[1]['id']==o4['id'])
  st,opened_availability=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'2','scheduleEnabled':True,'weeklyHours':all_day_hours},token(d[1]))
  check('all-day weekly intervals reopen checkout at the exact Aden timezone',st==200 and opened_availability['openNow'] is True and opened_availability['weeklyHours']==all_day_hours and opened_availability['revision']=='3' and store_projection(f'/public/stores/{pub_id}')==(200,{**expected_pub,'scheduleEnabled':True,'openNow':True,'weeklyHours':all_day_hours}))
  st,scheduled_order=call(url,'/orders','POST',{'requestId':'d3030303-0303-4303-8303-030303030302','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  st,cancelled_scheduled_order=call(url,f"/orders/{scheduled_order['id']}/cancel",'POST',{'revision':'1'},token(a[1])) if st==200 else (0,None)
  check('open weekly hours allow checkout and cancellation restores stock',scheduled_order['status']=='pending' and st==200 and cancelled_scheduled_order['status']=='cancelled' and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_schedule)
  aden_today=sql("SELECT (now() AT TIME ZONE 'Asia/Aden')::date::text")
  next_midnight=(datetimelib.datetime.fromisoformat(aden_today+'T00:00:00+03:00')+
   datetimelib.timedelta(days=1)).astimezone(datetimelib.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
  st,closed_exception=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'3','closedDates':[aden_today]},token(d[1]))
  check('Merchant date closure overrides all-day weekly hours in Customer discovery',st==200 and closed_exception['closedDates']==[aden_today] and closed_exception['openNow'] is False and store_projection(f'/public/stores/{pub_id}')==(200,{**expected_pub,'scheduleEnabled':True,'openNow':False,'weeklyHours':all_day_hours,'nextOpeningAt':next_midnight}))
  exception_stock=get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']
  blocked_exception=call(url,'/orders','POST',{'requestId':'d3030303-0303-4303-8303-030303030301','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  replay_during_exception=call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('date closure blocks only new checkout without reserving stock while committed request replay remains valid',blocked_exception[0]==409 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==exception_stock and replay_during_exception[0]==200 and replay_during_exception[1]['id']==o4['id'])
  st,removed_exception=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'4','closedDates':[]},token(d[1]))
  check('removing date closure restores weekly eligibility',st==200 and removed_exception['closedDates']==[] and removed_exception['openNow'] is True and store_projection(f'/public/stores/{pub_id}')==(200,{**expected_pub,'scheduleEnabled':True,'openNow':True,'weeklyHours':all_day_hours}))
  st,disabled_schedule=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'5','scheduleEnabled':False,'weeklyHours':all_day_hours},token(d[1]))
  expected_pub={**expected_pub,'weeklyHours':all_day_hours}
  check('disabling the weekly schedule preserves the merchant hours without changing manual order state',st==200 and disabled_schedule=={'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'scheduleEnabled':False,'openNow':True,'timeZone':'Asia/Aden','weeklyHours':all_day_hours,'closedDates':[],'serviceAreas':[],'revision':'6'} and store_projection(f'/public/stores/{pub_id}')==(200,expected_pub))
  st,paused_avail=call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'جرد مؤقت','pickupEnabled':True,'deliveryEnabled':True,'revision':'6'},token(d[1]))
  check('merchant pauses store with revision increment and stale revision conflicts',st==200 and paused_avail=={**default_availability,'acceptingOrders':False,'pauseReason':'جرد مؤقت','weeklyHours':all_day_hours,'revision':'7'} and call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'6'},token(d[1]))[0]==409)
  paused_pub={**expected_pub,'acceptingOrders':False,'pauseReason':'جرد مؤقت'}
  check('paused store remains visible on public discovery with pause reason',store_projection('/public/stores')==(200,[paused_pub]) and store_projection(f'/public/stores/{pub_id}')==(200,paused_pub))
  stock_before_paused=get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']
  check('new order against paused store refused without reserving stock while replay still succeeds',call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222299','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))[0]==409 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_paused and call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))[0]==200)
  st,o4_acc=call(url,f"/stores/{pub_id}/orders/{o4['id']}/transition",'POST',{'action':'accept','revision':'1'},token(d[1]))
  st,o4_ready=call(url,f"/stores/{pub_id}/orders/{o4['id']}/transition",'POST',{'action':'mark_ready','revision':'2'},token(d[1]))
  st,o4_done=call(url,f"/stores/{pub_id}/orders/{o4['id']}/transition",'POST',{'action':'complete','revision':'3'},token(d[1]))
  check('o4 completes for settlement',st==200 and o4_done['status']=='completed')
  check('order captures existing preview source atomically',sql(f"SELECT commission_bps::text || ':' || source FROM finance.order_commission_terms WHERE order_id={o4['id']}")=='500:preview_default')
  check('changed preview policy does not change captured order terms',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),600)[0]==200 and any(u['orderId']==o4['id'] and u['commissionBps']==500 for u in get('/operator/orders/unsettled',op[1])[1]))
  check('conflicting first settlement rejected with original hold intact',call(url,f"/stores/{pub_id}/orders/{o4['id']}/settle",'POST',{'commissionBps':600},token(d[1]))[0]==409 and get(f"/orders/{o4['id']}",a[1])[1]['paymentStatus']=='held')
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   settle_results=list(pool.map(lambda _:call(url,f"/stores/{pub_id}/orders/{o4['id']}/settle",'POST',{'commissionBps':500},token(d[1])),range(2)))
  check('concurrent settlement settles once with commission',all(r==settle_results[0] and r[0]==200 for r in settle_results) and get('/merchant/wallets',d[1])[1][0]['balanceMinor']==428)
  check('settlement records exact rate, not just rounded proceeds',sql(f"SELECT settled_commission_bps FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={o4['id']}")=='500')
  check('conflicting same-rounded settlement retry rejected',call(url,f"/stores/{pub_id}/orders/{o4['id']}/settle",'POST',{'commissionBps':501},token(d[1]))[0]==409 and get('/merchant/wallets',d[1])[1][0]['balanceMinor']==428)
  check('customer sees settlement',get(f"/orders/{o4['id']}",a[1])[1]['paymentStatus']=='settled')
  check('settled order cannot be refunded',call(url,f"/orders/{o4['id']}/refund",'POST',{},token(a[1]))[0]==409)
  st,reopened_avail=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'7'},token(d[1]))
  check('merchant reopens store and public discovery restores eligibility',st==200 and reopened_avail=={**default_availability,'weeklyHours':all_day_hours,'revision':'8'} and store_projection(f'/public/stores/{pub_id}')==(200,expected_pub))
  st,o5=call(url,'/orders','POST',{'requestId':'d4444444-4444-4444-8444-444444444444','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('customer creates order o5 for cancel and refund',st==200 and o5['totalMinor']==450)
  check('next order captures different configured rate without reinterpreting previous order',sql(f"SELECT commission_bps::text || ':' || source FROM finance.order_commission_terms WHERE order_id={o5['id']}")=='600:preview_configured' and sql(f"SELECT commission_bps FROM finance.order_commission_terms WHERE order_id={o4['id']}")=='500')
  st,replay=call(url,'/orders','POST',{'requestId':'d2222222-2222-4222-8222-222222222222','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('retry after policy update preserves prior order and captured terms',st==200 and replay['id']==o4['id'] and sql(f"SELECT commission_bps FROM finance.order_commission_terms WHERE order_id={o4['id']}")=='500')
  check('preview policy restored for delivery orders',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),500)[0]==200)
  st,o5_pay=pay_order(call,url,o5['id'],'d5555555-5555-4555-8555-555555555555',token(a[1]))
  check('o5 payment held',st==200 and get('/wallet',a[1])[1][0]['balanceMinor']==100)
  st,o6_big=call(url,'/orders','POST',{'requestId':'d6666666-6666-4666-8666-666666666666','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}]},token(a[1]))
  check('insufficient balance payment rejected',st==200 and pay_order(call,url,o6_big['id'],'d7777777-7777-4777-8777-777777777777',token(a[1]))[0]==409)
  call(url,f"/orders/{o6_big['id']}/cancel",'POST',{'revision':'1'},token(a[1]))
  st,o5_can=call(url,f"/orders/{o5['id']}/cancel",'POST',{'revision':'1'},token(a[1]))
  check('o5 cancellation immediately restores wallet',st==200 and o5_can['status']=='cancelled' and o5_can['paymentStatus']=='released' and get('/wallet',a[1])[1][0]['balanceMinor']==550)
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   ref_results=list(pool.map(lambda _:call(url,f"/orders/{o5['id']}/refund",'POST',{},token(a[1])),range(2)))
  check('concurrent refund retries return the same release',all(r==ref_results[0] and r[0]==200 for r in ref_results) and get('/wallet',a[1])[1][0]['balanceMinor']==550)
  stage='Store Captain custody and customer confirmation'
  cap1,cap2=register(7),register(8)
  sql(f"""INSERT INTO identity.people VALUES (7),(8);
    INSERT INTO identity.identity_links VALUES ('{cap1[0]}',7),('{cap2[0]}',8);
    INSERT INTO fulfillment.captains (person_id,active,available_until) VALUES (7,true,NULL),(8,true,now()-interval '1 minute');
    INSERT INTO fulfillment.memberships VALUES (7,{pub_id},true),(8,{pub_id},true)""")
  # Seed an isolated service area without changing the availability revision
  # studied by the preceding and following Store fixtures.
  route_city=sql(f"SELECT geography.create_city('{op[0]}','YE','Synthetic carrier journey')")
  route_area=sql(f"SELECT geography.create_service_area('{op[0]}',{route_city},'Synthetic dispatch zone')")
  sql(f"INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES ({pub_id},{route_area})")
  st,shipment=call(url,'/orders','POST',{**ord_req,'requestId':'d8888888-8888-4888-8888-888888888888',
    'items':[{'itemId':item1['id'],'quantity':1}],'handoverMethod':'delivery',
    'deliveryDestination':{'serviceAreaId':int(route_area),'address':'Synthetic carrier street','recipientName':'Synthetic Customer'}},token(a[1]))
  check('delivery order created with immutable destination',st==200 and shipment['totalMinor']==450 and shipment['handoverMethod']=='delivery')
  sql(f"DELETE FROM merchants.store_service_areas WHERE store_id={pub_id} AND service_area_id={route_area}; UPDATE geography.service_areas SET active=false WHERE id={route_area}; UPDATE geography.cities SET active=false WHERE id={route_city}")
  delivery_id=shipment['id']
  def delivery(who,action,rev,code=None):
   body={'action':action,'revision':str(rev)}
   if code is not None: body['handoffCode']=code
   return call(url,f'/orders/{delivery_id}/delivery','POST',body,token(who[1]))
  def merchant_step(action,rev):
   return call(url,f'/stores/{pub_id}/orders/{delivery_id}/transition','POST',{'action':action,'revision':str(rev)},token(d[1]))
  def settle_delivery():
   return call(url,f'/stores/{pub_id}/orders/{delivery_id}/settle','POST',{'commissionBps':500},token(d[1]))
  check('delivery preparation',merchant_step('accept',1)[0]==200 and merchant_step('mark_ready',2)[0]==200)
  check('no unpaid dispatch',delivery(a,'request',3)[0]==409)
  check('delivery payment held',pay_order(call,url,delivery_id,'d9999999-9999-4999-8999-999999999999',token(a[1]))[0]==200)
  availability='/captain/availability'
  def set_window(who,revision,minutes):
   return call(url,availability,'PUT',{'revision':str(revision),'minutes':minutes},token(who[1]))
  check('no dispatch without an available Captain',delivery(a,'request',3)[0]==409)
  check('availability is scoped to an active Captain',get(availability,a[1])[0]==404 and set_window(a,1,15)[0]==404 and get(availability,cap1[1])==(200,{'revision':'1','remainingSeconds':0}))
  sql('UPDATE fulfillment.captains SET active=false WHERE person_id=7')
  check('inactive Captain cannot receive new offers',set_window(cap1,1,15)[0]==404 and get(availability,cap1[1])[0]==404)
  sql('UPDATE fulfillment.captains SET active=true WHERE person_id=7')
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   windows=list(pool.map(lambda m:set_window(cap1,1,m),[15,60]))
  check('competing availability commands have one winner',sorted(r[0] for r in windows)==[200,409])
  duration=[15,60][windows.index((200,{'revision':'2'}))]
  def expiry():
   return sql('SELECT available_until FROM fulfillment.captains WHERE person_id=7')
  original=expiry()
  check('retry does not extend availability',set_window(cap1,1,duration)==(200,{'revision':'2'}) and expiry()==original and 0<get(availability,cap1[1])[1]['remainingSeconds']<=60*duration)
  check('only customer can request dispatch',delivery(b,'request',3)[0]==404 and delivery(a,'request',3)==(200,{'revision':'4'}))
  check('customer can withdraw only an unclaimed offer',delivery(a,'withdraw',4)==(200,{'revision':'5'}) and get('/orders/deliveries',cap1[1])==(200,[]) and 'deliveryStatus' not in get(f'/orders/{delivery_id}',a[1])[1])
  st,pickup_only=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':False,'revision':'8'},token(d[1]))
  check('pickup-only store blocks new delivery checkout while preserving withdrawal replay',st==200 and pickup_only=={**default_availability,'deliveryEnabled':False,'weeklyHours':all_day_hours,'revision':'9'} and store_projection(f'/public/stores/{pub_id}')==(200,{**expected_pub,'deliveryEnabled':False}) and call(url,'/orders','POST',{**ord_req,'requestId':'d8888888-8888-4888-8888-888888888889','items':[{'itemId':item1['id'],'quantity':1}],'handoverMethod':'delivery','deliveryDestination':{'serviceAreaId':int(route_area),'address':'Synthetic carrier street','recipientName':'Synthetic Customer'}},token(a[1]))[0]==409 and delivery(a,'withdraw',4)==(200,{'revision':'5'}))
  st,restored_delivery=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':'9'},token(d[1]))
  check('re-enabling delivery restores delivery request eligibility',st==200 and restored_delivery=={**default_availability,'weeklyHours':all_day_hours,'revision':'10'})
  check('new offer invalidates previous claim revision',delivery(a,'request',5)==(200,{'revision':'6'}) and delivery(cap1,'claim',4)[0]==409)
  check('offer board excludes others and expired availability',get('/orders/deliveries',b[1])==(200,[]) and get('/orders/deliveries',cap2[1])==(200,[]) and delivery(cap2,'claim',6)[0]==404)
  expected_area={'serviceAreaId':int(route_area),'cityName':shipment['deliveryDestination']['cityName'],'serviceAreaName':shipment['deliveryDestination']['serviceAreaName']}
  status,offers=get('/orders/deliveries',cap1[1])
  check('minimal timed Captain offer with coarse deliveryArea and no private fields',status==200 and len(offers)==1 and 0<offers[0].pop('offerSeconds')<=300 and 'deliveryDestination' not in offers[0] and 'Synthetic carrier street' not in json.dumps(offers[0]) and 'Synthetic Customer' not in json.dumps(offers[0]) and offers==[{'orderId':delivery_id,'storeId':pub_id,'stage':'offered','revision':'6','deliveryArea':expected_area}])
  check('Captain source opt-in rejects invalid input and preserves the legacy default',get('/orders/deliveries?includeDeliverySource=invalid',cap1[1])[0]==400 and 'deliverySource' not in get('/orders/deliveries?includeDeliverySource=false',cap1[1])[1][0])
  sourced=get('/orders/deliveries?includeDeliverySource=true',cap1[1])
  check('Captain explicitly requests Store source without widening the offer',sourced[0]==200 and len(sourced[1])==1 and sourced[1][0].pop('offerSeconds')>0 and sourced[1]==[{**offers[0],'deliverySource':'store'}])
  check('stop hides offers and blocks claim',set_window(cap1,2,0)==(200,{'revision':'3'}) and get('/orders/deliveries',cap1[1])==(200,[]) and delivery(cap1,'claim',6)[0]==404)
  check('late retry cannot undo stop',set_window(cap1,1,duration)[0]==409 and get(availability,cap1[1])==(200,{'revision':'3','remainingSeconds':0}))
  check('both Captains opt in',set_window(cap1,3,60)[0]==200 and set_window(cap2,1,60)[0]==200)
  def offer_deadline():
   return sql(f'SELECT offer_expires_at FROM fulfillment.deliveries WHERE order_id={delivery_id}')
  deadline=offer_deadline()
  check('active offer cannot be extended',delivery(a,'request',6)[0]==409 and offer_deadline()==deadline)
  sql(f"UPDATE fulfillment.deliveries SET offer_expires_at=clock_timestamp() WHERE order_id={delivery_id}")
  expired=get(f'/orders/{delivery_id}',a[1])[1]
  check('expired offer still requires Customer choice',expired['deliveryStatus']=='expired' and expired['paymentStatus']=='held' and merchant_step('complete',6)[0]==409 and settle_delivery()[0]==409)
  check('Merchant sees expiry',any(o['id']==delivery_id and o['deliveryStatus']=='expired' for o in get(f'/stores/{pub_id}/orders',d[1])[1]))
  check('expiry hides both offers and rejects late claim',all(get('/orders/deliveries',who[1])==(200,[]) and delivery(who,'claim',6)[0]==409 for who in [cap1,cap2]))
  check('old request retry does not restart expiry',delivery(a,'request',5)==(200,{'revision':'6'}) and get(f'/orders/{delivery_id}',a[1])[1]['deliveryStatus']=='expired')
  check('other customer cannot renew',delivery(b,'request',6)[0]==404)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1' or primary_mode=='captain-offer-clock-only':
   focused=primary_mode=='captain-offer-clock-only'
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','renew-pickup' if focused else 'renew'],input=json.dumps([url,a[2:],cap1[2:]]),text=True,timeout=90,check=True)
   check('browser renewed expired offer',get(f'/orders/{delivery_id}',a[1])[1]['revision']==('8' if focused else '7'))
   if focused:
    pickup=get('/orders/deliveries?includePickupLocation=true',cap1[1])[1][0]['pickupLocation']
    check('assigned pickup location matches the published Store',pickup=={k:expected_pub[k] for k in ('name','city','address')})
    check('pickup location remains opt-in and scoped to the assigned Captain',
          'pickupLocation' not in get('/orders/deliveries',cap1[1])[1][0]
          and get('/orders/deliveries?includePickupLocation=true',cap2[1])==(200,[]))
  if primary_mode=='captain-offer-clock-only':
   check('clock adjustment does not duplicate payment hold',sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_hold' AND reference_id={delivery_id}")=='1')
   print('FOCUSED RESULT',checks,'checks passed',flush=True)
   raise SystemExit(0)
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   renewals=list(pool.map(lambda _:delivery(a,'request',6),range(2)))
  check('renewal produces one fresh offer',renewals==[(200,{'revision':'7'})]*2 and get('/orders/deliveries',cap1[1])[1][0]['offerSeconds']>0 and delivery(cap1,'claim',6)[0]==409)
  check('one hold after renewal',sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_hold' AND reference_id={delivery_id}")=='1' and get('/wallet',a[1])[1][0]['balanceMinor']==100)
  # Hold an uncommitted revocation. A stale snapshot must not let the
  # Captain acquire custody rights while the membership change commits.
  with sp.Popen(['docker','exec','-i',db,'psql','-XqAt','-v','ON_ERROR_STOP=1','-U','postgres','-d','stores'],
                stdin=sp.PIPE,stdout=sp.PIPE,text=True) as revoke:
   revoke.stdin.write(f"BEGIN; SET LOCAL ROLE scope_runtime; SELECT fulfillment.set_store_captain('{d[0]}',{pub_id},7,false),pg_backend_pid();\n")
   revoke.stdin.flush()
   check('Store revocation acquired the membership',select.select([revoke.stdout],[],[],5)[0])
   person,holder=map(int,revoke.stdout.readline().split('|'))
   check('Store revocation targets the claiming Captain',person==7)
   with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
    claim=pool.submit(delivery,cap1,'claim',7)
    try:
     deadline=time.monotonic()+3
     while not claim.done() and time.monotonic()<deadline:
      if sql(f"SELECT EXISTS(SELECT FROM pg_stat_activity WHERE {holder}=ANY(pg_blocking_pids(pid)))")=='t':
       break
     else:
      raise AssertionError('claim did not wait for the Store membership decision')
    finally:
     revoke.communicate('COMMIT;\n',timeout=5)
    check('committed revocation wins over in-flight claim',revoke.returncode==0 and claim.result()[0]==404 and get('/orders/deliveries',cap1[1])==(200,[]))
  check('Store restores eligibility without changing the offer',call(url,f'/stores/{pub_id}/captains/7','PUT',{'active':True},token(d[1]))[0]==200 and get('/orders/deliveries',cap1[1])[1][0]['revision']=='7')
  check('only an assigned Captain may decline before authorization',delivery(cap2,'decline',7)[0]==404 and delivery(cap1,'claim',7)==(200,{'revision':'8'}) and delivery(cap2,'decline',8)[0]==404)
  decline_wallet=get('/wallet',a[1])
  decline_stock=get(f'/public/stores/{pub_id}/items')[1]
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','decline'],input=json.dumps([url,a[2:],cap1[2:]]),text=True,timeout=75,check=True)
  check('Captain decline is idempotent, clears the assignment, and leaves the exact hold and stock intact',
        delivery(cap1,'decline',8)==(200,{'revision':'9'}) and delivery(cap1,'decline',8)==(200,{'revision':'9'}) and
        all(get('/orders/deliveries',who[1])==(200,[]) for who in (cap1,cap2)) and merchant_step('authorize',8)[0]==409 and
        get('/wallet',a[1])==decline_wallet and get(f'/public/stores/{pub_id}/items')[1]==decline_stock and
        sql(f"SELECT count(*) FROM fulfillment.events WHERE order_id={delivery_id} AND action='decline'")=='1')
  check('Customer can request another Captain at a fresh revision',delivery(a,'request',9)==(200,{'revision':'10'}) and delivery(cap1,'claim',7)[0]==409)
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   claims=list(pool.map(lambda who:delivery(who,'claim',10),[cap1,cap2]))
  check('exactly one Captain wins',sorted(r[0] for r in claims)==[200,404])
  claim_winner=claims.index((200,{'revision':'11'}))
  captain,other=[cap1,cap2][claim_winner],[cap2,cap1][claim_winner]
  assigned_task=get('/orders/deliveries',captain[1])[1][0]
  check('accepted task has no deadline and exposes full destination',offer_deadline()=='' and 'offerSeconds' not in assigned_task and 'deliveryArea' not in assigned_task and assigned_task.get('deliveryDestination')==shipment['deliveryDestination'])
  check('claim retry and pre-handoff restrictions',delivery(captain,'claim',10)==(200,{'revision':'11'}) and delivery(captain,'pickup',11)[0]==409 and merchant_step('complete',11)[0]==409)
  sql(f"UPDATE fulfillment.memberships SET active=false WHERE person_id={7+claim_winner}")
  check('revocation blocks handoff',merchant_step('authorize',11)[0]==409 and get('/orders/deliveries',captain[1])==(200,[]))
  reoffered=merchant_step('reoffer',11)
  reoffer_tasks=get('/orders/deliveries',other[1])[1]
  check('reoffer hides private destination again before new claim',reoffered[1]['deliveryStatus']=='offered' and len(reoffer_tasks)==1 and reoffer_tasks[0].get('deliveryArea')==expected_area and 'deliveryDestination' not in reoffer_tasks[0])
  check('new claim restores full destination',delivery(other,'claim',12)==(200,{'revision':'13'}))
  other_assigned=get('/orders/deliveries',other[1])[1][0]
  check('stop retains accepted assignment and destination',set_window(other,2 if claim_winner==0 else 4,0)[0]==200 and other_assigned['stage']=='assigned' and other_assigned.get('deliveryDestination')==shipment['deliveryDestination'] and 'deliveryArea' not in other_assigned)
  check('merchant authorizes pickup',merchant_step('authorize',13)[1]['deliveryStatus']=='authorized')
  check('no premature receipt, Customer withdrawal or settlement',delivery(a,'withdraw',14)[0]==409 and delivery(a,'receive',14,'00000000')[0]==409 and settle_delivery()[0]==409)
  check('only assigned Captain can pick up',delivery(captain,'pickup',14)[0]==404 and delivery(other,'pickup',14)==(200,{'revision':'15'}))
  check('customer sees custody and controls receipt',get(f'/orders/{delivery_id}',a[1])[1]['deliveryStatus']=='picked_up' and delivery(b,'receive',15,'00000000')[0]==404 and merchant_step('complete',15)[0]==409 and merchant_step('reoffer',15)[0]==409)
  check('assigned Captain cannot decline after custody',delivery(other,'decline',15)[0]==409)
  picked_task=get('/orders/deliveries',other[1])[1][0]
  proof=picked_task['handoffCode']
  check('handoff proof and destination scoped to current Captain',re.fullmatch('[0-9a-f]{8}',proof) and picked_task.get('deliveryDestination')==shipment['deliveryDestination'] and 'deliveryArea' not in picked_task and proof not in json.dumps(get(f'/orders/{delivery_id}',a[1])[1]) and get('/orders/deliveries',captain[1])==(200,[]))
  wrong='00000000' if proof!='00000000' else '11111111'
  check('missing or invalid handoff cannot release custody',delivery(a,'receive',15)[0]==400 and delivery(a,'receive',15,wrong)[0]==409 and delivery(a,'receive',15,proof)[0]==409 and settle_delivery()[0]==409)
  time.sleep(3.1)
  stage='operator merchant and captain admission'
  check('runtime cannot write admissions directly',sql("SELECT NOT has_table_privilege('scope_runtime','merchants.merchants','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','fulfillment.captains','INSERT,UPDATE,DELETE')")=='t')
  cand=register(20)
  sql(f"INSERT INTO identity.people VALUES(20),(21); INSERT INTO identity.identity_links VALUES ('{cand[0]}',20)")
  check('non-operator denied admission endpoints',get('/operator/merchants',a[1])[0]==403 and call(url,'/operator/merchants/20','PUT',{'state':'active'},token(a[1]))[0]==403 and get('/operator/captains',a[1])[0]==403 and call(url,'/operator/captains/20','PUT',{'active':True},token(a[1]))[0]==403)
  check('admission rejects unknown person and invalid input',call(url,'/operator/merchants/999999','PUT',{'state':'active'},token(op[1]))[0]==404 and call(url,'/operator/captains/999999','PUT',{'active':True},token(op[1]))[0]==404 and call(url,'/operator/merchants/20','PUT',{'state':'unknown'},token(op[1]))[0]==400)
  st,pending_m=call(url,'/operator/merchants/20','PUT',{'state':'pending'},token(op[1]))
  check('operator admits merchant as pending and blocks creation',st==200 and pending_m['personId']==20 and pending_m['state']=='pending' and create(cand[1],{'name':'متجر معلق','requestId':'f1234567-1111-4111-8111-111111111111'})[0]==403)
  st,active_m=call(url,'/operator/merchants/20','PUT',{'state':'active'},token(op[1]))
  check('operator activates merchant and allows store creation',st==200 and active_m['id']==pending_m['id'] and active_m['state']=='active' and create(cand[1],{'name':'متجر مقبول','requestId':'f2234567-1111-4111-8111-111111111111'})[0]==200)
  st,susp_m=call(url,'/operator/merchants/20','PUT',{'state':'suspended'},token(op[1]))
  check('operator suspends merchant and hides stores',st==200 and susp_m['state']=='suspended' and get('/stores',cand[1])==(200,[]))
  check('operator activates and deactivates captain',call(url,'/operator/captains/20','PUT',{'active':True},token(op[1]))==(200,{'personId':20,'active':True}) and get('/captain/availability',cand[1])[0]==200 and call(url,'/operator/captains/20','PUT',{'active':False},token(op[1]))==(200,{'personId':20,'active':False}) and get('/captain/availability',cand[1])[0]==404)
  stage='store captain memberships'
  check('runtime cannot write store memberships directly',sql("SELECT NOT has_table_privilege('scope_runtime','fulfillment.memberships','INSERT,UPDATE,DELETE')")=='t')
  check('non-owner denied store captains',get(f'/stores/{pub_id}/captains',a[1])[0]==404 and call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':True},token(a[1]))[0]==404)
  check('store owner cannot link self, unknown person, or suspended captain',call(url,f'/stores/{pub_id}/captains/6','PUT',{'active':True},token(d[1]))[0]==409 and call(url,f'/stores/{pub_id}/captains/999999','PUT',{'active':True},token(d[1]))[0]==404 and call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':True},token(d[1]))[0]==409)
  check('operator reactivates captain 20 for store membership',call(url,'/operator/captains/20','PUT',{'active':True},token(op[1]))==(200,{'personId':20,'active':True}))
  check('store owner links, lists, deactivates, and reactivates captain',call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':True},token(d[1]))==(200,{'personId':20,'active':True,'captainActive':True}) and any(c=={'personId':20,'active':True,'captainActive':True} for c in get(f'/stores/{pub_id}/captains',d[1])[1]) and call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':False},token(d[1]))==(200,{'personId':20,'active':False,'captainActive':True}) and call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':True},token(d[1]))==(200,{'personId':20,'active':True,'captainActive':True}))
  check('store owner membership restored clean',call(url,f'/stores/{pub_id}/captains/20','PUT',{'active':False},token(d[1]))==(200,{'personId':20,'active':False,'captainActive':True}) and call(url,'/operator/captains/20','PUT',{'active':False},token(op[1]))==(200,{'personId':20,'active':False}))
  stage='self-service onboarding'
  check('runtime cannot write people or identity_links directly',sql("SELECT NOT has_table_privilege('scope_runtime','identity.people','INSERT,UPDATE,DELETE') AND NOT has_table_privilege('scope_runtime','identity.identity_links','INSERT,UPDATE,DELETE')")=='t')
  fresh=register(30)
  check('unregistered identity denied stores and missing me profile',get('/me',fresh[1])[0]==404 and get('/stores',fresh[1])[0]==403 and call(url,'/me/merchant-application','POST',None,token(fresh[1]))[0]==403)
  with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
   registrations=list(pool.map(lambda _:call(url,'/me/register','POST',None,token(fresh[1])),range(4)))
  (st1,p1),(st2,p2)=registrations[:2]
  check('concurrent registration creates one stable person',all(r==registrations[0] and r[0]==200 for r in registrations) and sql(f"SELECT count(*) FROM identity.identity_links WHERE provider_subject='{fresh[0]}'")=='1')
  check('self-service person registration idempotent and scoped',st1==200 and st2==200 and p1==p2 and p1['personId']>=10000 and p1['merchantState']=='none' and p1['captainState']=='none' and p1['isOperator'] is False and get('/me',fresh[1])==(200,p1) and get('/stores',fresh[1])==(200,[]))
  st_m,pm=call(url,'/me/merchant-application','POST',None,token(fresh[1]))
  st_m2,pm2=call(url,'/me/merchant-application','POST',None,token(fresh[1]))
  check('merchant application starts pending and blocks store creation',st_m==200 and st_m2==200 and pm==pm2 and pm['merchantState']=='pending' and create(fresh[1],{'name':'متجر جديد','requestId':'f3234567-1111-4111-8111-111111111111'})[0]==403)
  st_c,pc=call(url,'/me/captain-application','POST',None,token(fresh[1]))
  check('captain application starts pending without availability access',st_c==200 and pc['captainState']=='pending' and get('/captain/availability',fresh[1])[0]==404)
  check('operator approval reflected in me profile',call(url,f"/operator/merchants/{p1['personId']}",'PUT',{'state':'active'},token(op[1]))[0]==200 and call(url,f"/operator/captains/{p1['personId']}",'PUT',{'active':True},token(op[1]))[0]==200 and get('/me',fresh[1])[1]=={'personId':p1['personId'],'merchantState':'active','captainState':'active','isOperator':False})
  check('captain deactivation is not a new application',call(url,f"/operator/captains/{p1['personId']}",'PUT',{'active':False},token(op[1]))[0]==200 and call(url,'/me/captain-application','POST',None,token(fresh[1]))[1]['captainState']=='inactive' and get('/captain/availability',fresh[1])[0]==404)
  check('runtime cannot edit retired subjects',sql("SELECT NOT has_table_privilege('scope_runtime','identity.retired_subjects','INSERT,UPDATE,DELETE')")=='t')
  sql(f"DELETE FROM identity.identity_links WHERE provider_subject='{fresh[0]}'")
  check('removed identity cannot silently self-register again',call(url,'/me/register','POST',None,token(fresh[1]))[0]==403 and get('/stores',fresh[1])[0]==403)
  # Real browser registration through the product's same-origin proxy.
  reg_browser,_=browser()
  st,flow=browser_call(reg_browser,'/self-service/registration/browser')
  check('browser registration flow available',st==200 and isinstance(flow,dict))
  csrf=next(n['attributes']['value'] for n in flow['ui']['nodes'] if n['attributes'].get('name')=='csrf_token')
  reg_path='/self-service/registration?flow='+flow['id']
  reg_body={'method':'password','traits':{'email':'onboard-'+secrets.token_hex(6)+'@example.invalid'},'password':secrets.token_urlsafe(30),'csrf_token':csrf}
  check('foreign origin registration denied',browser_call(reg_browser,reg_path,'POST',reg_body,{'Origin':'http://example.invalid'})[0]==403)
  check('browser registration validates csrf',browser_call(reg_browser,reg_path,'POST',{**reg_body,'csrf_token':'invalid'})[0] in (400,403))
  st,flow=browser_call(reg_browser,'/self-service/registration/browser')
  assert st==200
  reg_body['csrf_token']=next(n['attributes']['value'] for n in flow['ui']['nodes'] if n['attributes'].get('name')=='csrf_token')
  st,_=browser_call(reg_browser,'/self-service/registration?flow='+flow['id'],'POST',reg_body)
  check('same-origin browser registration creates provider session',st in (200,201,302,303) and browser_call(reg_browser,'/me')[0]==404)
  check('foreign origin cannot enroll browser person',browser_call(reg_browser,'/me/register','POST',headers={'Origin':'http://example.invalid'})[0]==403)
  st,br_profile=browser_call(reg_browser,'/me/register','POST')
  check('browser self-enrollment grants no role',st==200 and br_profile['merchantState']=='none' and br_profile['captainState']=='none' and br_profile['isOperator'] is False and browser_call(reg_browser,'/me')==(200,br_profile))

  if os.environ.get('BTHWANI_ONBOARDING_BROWSER')=='1':
   stage='sandboxed onboarding browser journey'
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'onboarding/onboarding-browser.cjs'],input=json.dumps([url,'ui-onboard-'+secrets.token_hex(6)+'@example.invalid',secrets.token_urlsafe(30)]),text=True,timeout=120,check=True)
   check('onboarding browser journey isolated from persistent preview',True)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   check('browser checkout funds',credit_fixture({**credit_req,'requestId':'d1234567-1111-4111-8111-111111111111','amountMinor':350},token(op[1]))[0]==200)
   stock_before=get(f'/public/stores/{pub_id}/items')[1]
   order_ids_before={o['id'] for o in get('/orders',a[1])[1]}
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs'],input=json.dumps([url,a[2:],other[2:],None,{'storeId':pub_id,'item':next(row for row in stock_before if row['id']==item1['id'])}]),text=True,timeout=125,check=True)
   browser_orders=[o for o in get('/orders',a[1])[1] if o['id'] not in order_ids_before]
   check('two intended browser orders after lost replies, both cancelled with stock and wallet restored',
      len(browser_orders)==2 and all(o['status']=='cancelled' for o in browser_orders)
      and sum(o['paymentStatus']=='released' for o in browser_orders)==1
      and get('/wallet',a[1])[1][0]['balanceMinor']==450 and get(f'/public/stores/{pub_id}/items')[1]==stock_before)
   check('Customer and Captain browser handoff',get(f'/orders/{delivery_id}',a[1])[1]['deliveryStatus']=='delivered')
   op_ret_req={'name':'متجر مراجعة الإعادة','requestId':'e1234567-1111-4111-8111-111111111111'}
   op_pub_req={'name':'متجر مراجعة النشر','requestId':'e2234567-1111-4111-8111-111111111111'}
   st,op_ret_store=create(d[1],op_ret_req)
   check('merchant D creates draft for operator return browser test',st==200)
   st,_=call(url,f"/stores/{op_ret_store['id']}/draft",'PUT',{'name':op_ret_req['name'],'city':'صنعاء','address':'شارع حدة','categoryId':store_category_id('البقالات والسوبر ماركت'),'revision':'1','stage':'submitted'},token(d[1]))
   check('merchant D submits return candidate store',st==200)
   st,op_pub_store=create(d[1],op_pub_req)
   check('merchant D creates draft for operator publish browser test',st==200)
   st,_=call(url,f"/stores/{op_pub_store['id']}/draft",'PUT',{'name':op_pub_req['name'],'city':'عدن','address':'شارع المعلا','categoryId':store_category_id('المخابز والحلويات'),'revision':'1','stage':'submitted'},token(d[1]))
   check('merchant D submits publish candidate store',st==200)
   direct_req={'name':'متجر بالرابط المباشر','requestId':'e4234567-1111-4111-8111-111111111111'}
   st,direct_store=create(d[1],direct_req)
   check('merchant D creates the direct-only publication candidate',st==200)
   sid=direct_store['id']
   st,_=call(url,f'/stores/{sid}/draft','PUT',{'name':direct_req['name'],'city':'عدن','address':'شارع المعلا','categoryId':store_category_id('المخابز والحلويات'),'revision':'1','stage':'submitted'},token(d[1]))
   check('merchant submits one Store for direct-only admission',st==200)
   decision={'decision':'publish','revision':'2','note':''}
   review_endpoint=f'/operator/store-submissions/{sid}/decision'
   check('publication remains an Operator decision',call(url,review_endpoint,'POST',decision,token(d[1]))[0]==403)
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs'],input=json.dumps([url,op[2:],a[2:],1,op_ret_req['name'],op_pub_req['name'],21,pub_id,direct_req['name']]),text=True,timeout=125,check=True)
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/navigation-browser.cjs'],input=json.dumps([url,op[2:]]),text=True,timeout=90,check=True)
   if 'support' not in sharded_journeys:
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/order-monitor-browser.cjs'],input=json.dumps([url,op[2:]]),text=True,timeout=90,check=True)
   check('Operator browser publishes direct link without listing the Store',get(f'/public/stores/{sid}')[0]==200 and all(x['id']!=sid for x in get('/public/stores')[1]))
   check('retry retains the original relation and conflicting review is denied',call(url,review_endpoint,'POST',decision,token(op[1]))[0]==200 and call(url,review_endpoint,'POST',{**decision,'decision':'return_to_draft','note':'إرجاع'},token(op[1]))[0]==409 and all(x['id']!=sid for x in get('/public/stores')[1]))
   st,direct_offer=seed_legacy_item(f'/stores/{sid}/items',{'requestId':'e4234567-1111-4111-8111-111111111112','title':'صنف رابط مباشر','unit':'حبة','priceMinor':0,'currency':'YER','stockQty':4,'available':True},token(d[1]))
   check('direct link reads the original Store catalogue',st==200 and any(x['id']==direct_offer['id'] for x in get(f'/public/stores/{sid}/items')[1]))
   direct_funds=get('/wallet',a[1])
   direct_order={'requestId':'e4234567-1111-4111-8111-111111111113','storeId':sid,'handoverMethod':'pickup','items':[{'itemId':direct_offer['id'],'quantity':1,'expected':{key:direct_offer[key] for key in ('title','unit','priceMinor','currency')}}]}
   st,pickup=call(url,'/orders','POST',direct_order,token(a[1]))
   check('direct Store uses original order and reservation authorities with no wallet effect',st==200 and pickup['storeId']==sid and get(f'/public/stores/{sid}/items')[1][0]['stockQty']==3 and get('/wallet',a[1])==direct_funds)
   check('direct order cancellation restores its original stock',call(url,f"/orders/{pickup['id']}/cancel",'POST',{'revision':pickup['revision']},token(a[1]))[0]==200 and get(f'/public/stores/{sid}/items')[1][0]['stockQty']==4)

   # Geography is read/write only for serviceability; the synthetic provider
   # credit and lost-response proof now belongs to the wallet-recovery journey.
   before_geography_wallet=get('/wallet',a[1])
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--geography'],input=json.dumps([url,op[2:],a[2:],1,op_ret_req['name'],op_pub_req['name'],21,pub_id]),text=True,timeout=90,check=True)
   check('operator browser returned store with note',get(f"/stores/{op_ret_store['id']}/draft",d[1])[1]['stage']=='draft' and store_projection(f'/public/stores/{op_ret_store["id"]}')[0]==404 and sql(f"SELECT review_note FROM merchants.store_drafts WHERE store_id={op_ret_store['id']}")=='يرجى توضيح العنوان')
   check('operator browser published store',store_projection(f"/public/stores/{op_pub_store['id']}")[0]==200)
   check('operator geography does not mutate customer wallet',get('/wallet',a[1])==before_geography_wallet)
   check('operator browser admitted merchant and captain',any(m['personId']==21 and m['state']=='active' for m in get('/operator/merchants',op[1])[1]) and any(c['personId']==21 and c['active'] is True for c in get('/operator/captains',op[1])[1]))
  stage='atomic geography mutation readback'
  readback_failure_city={'name':'Synthetic rollback geography city','countryCode':'YE'}
  sql("REVOKE SELECT ON geography.operator_service_areas FROM scope_runtime")
  try:
   rejected_city=call(url,'/operator/cities','POST',readback_failure_city,token(op[1]))
  finally:
   sql("GRANT SELECT ON geography.operator_service_areas TO scope_runtime")
  check('geography write rolls back if transaction readback is unavailable',
        rejected_city[0]==503 and sql("SELECT count(*) FROM geography.cities WHERE name='Synthetic rollback geography city'")=='0')

  stage='store service area assignment and discovery'
  st,geo_city=call(url,'/operator/cities','POST',{'countryCode':'YE','name':'عدن جغرافيا'},token(op[1]))
  check('operator creates city for store service area checks',st==200)
  check('geography reports an unknown parent city as absent',
        call(url,'/operator/cities/9007199254740991/service-areas','POST',{'name':'Synthetic missing parent'},token(op[1]))[0]==404)
  check('geography rejects a maximal stale revision without integer overflow',
        call(url,f"/operator/cities/{geo_city['id']}",'PUT',{'name':geo_city['name'],'countryCode':geo_city['countryCode'],'active':True,'revision':'9223372036854775807'},token(op[1]))[0]==409)
  st,geo_area_b=call(url,f"/operator/cities/{geo_city['id']}/service-areas",'POST',{'name':'المنصورة جغرافيا'},token(op[1]))
  st2,geo_area_a=call(url,f"/operator/cities/{geo_city['id']}/service-areas",'POST',{'name':'المعلا جغرافيا'},token(op[1]))
  st3,geo_area_c=call(url,f"/operator/cities/{geo_city['id']}/service-areas",'POST',{'name':'كريتر غير مخدوم'},token(op[1]))
  check('operator creates service areas for store checks',st==200 and st2==200 and st3==200)
  avail_cur=get(avail_path,d[1])[1]
  base_avail={'acceptingOrders':avail_cur['acceptingOrders'],'pauseReason':avail_cur['pauseReason'],'pickupEnabled':avail_cur['pickupEnabled'],'deliveryEnabled':avail_cur['deliveryEnabled'],'revision':avail_cur['revision']}
  check('invalid or duplicate serviceAreaIds rejected with 400',call(url,avail_path,'PUT',{**base_avail,'serviceAreaIds':[0]},token(d[1]))[0]==400 and call(url,avail_path,'PUT',{**base_avail,'serviceAreaIds':[geo_area_a['id'],geo_area_a['id']]},token(d[1]))[0]==400)
  check('missing serviceAreaIds rejected with 409',call(url,avail_path,'PUT',{**base_avail,'serviceAreaIds':[999999]},token(d[1]))[0]==409)
  st,_=call(url,f"/operator/service-areas/{geo_area_b['id']}",'PUT',{'name':geo_area_b['name'],'active':False,'revision':geo_area_b['revision']},token(op[1]))
  check('inactive serviceAreaIds rejected with 409',st==200 and call(url,avail_path,'PUT',{**base_avail,'serviceAreaIds':[geo_area_a['id'],geo_area_b['id']]},token(d[1]))[0]==409)
  st,geo_area_b=call(url,f"/operator/service-areas/{geo_area_b['id']}",'PUT',{'name':geo_area_b['name'],'active':True,'revision':'2'},token(op[1]))
  check('operator reactivates service area',st==200)
  st,assigned_avail=call(url,avail_path,'PUT',{**base_avail,'serviceAreaIds':[geo_area_b['id'],geo_area_a['id']]},token(d[1]))
  expected_areas=[
   {'cityId':geo_city['id'],'countryCode':'YE','cityName':geo_city['name'],'serviceAreaId':geo_area_a['id'],'serviceAreaName':geo_area_a['name']},
   {'cityId':geo_city['id'],'countryCode':'YE','cityName':geo_city['name'],'serviceAreaId':geo_area_b['id'],'serviceAreaName':geo_area_b['name']},
  ]
  check('merchant assigns active service areas reflected on owner and public store views',st==200 and assigned_avail['serviceAreas']==expected_areas and store_projection(f'/public/stores/{pub_id}')[1]['serviceAreas']==expected_areas)
  legacy_market=get('/public/stores')
  legacy_detail=get(f'/public/stores/{pub_id}')
  legacy_owner=get(legacy_avail_path,d[1])
  modern_market=store_projection('/public/stores')
  modern_detail=store_projection(f'/public/stores/{pub_id}')
  def without_service_areas(record):
   return {k:v for k,v in record.items() if k!='serviceAreas'}
  # Direct detail also carries the independently validated indexing flag.
  legacy_detail_fields={k:v for k,v in legacy_detail[1].items() if k not in ('indexable','searchMetadata')}
  check('legacy public list and direct Store keep the exact old shape with assigned areas',
        modern_market[0]==200 and modern_detail[0]==200 and
        any(v['id']==pub_id and v['serviceAreas']==expected_areas for v in modern_market[1]) and
        legacy_market==(200,[without_service_areas(v) for v in modern_market[1]]) and
        legacy_detail[0]==200 and isinstance(legacy_detail[1].get('indexable'),bool) and
        legacy_detail_fields==without_service_areas(modern_detail[1]) and len(legacy_detail_fields)==13)
  check('legacy owner availability keeps the exact old shape',
        legacy_owner==(200,{k:v for k,v in assigned_avail.items() if k!='serviceAreas'}) and len(legacy_owner[1])==10)
  legacy_write={k:assigned_avail[k] for k in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
  st,legacy_saved=call(url,legacy_avail_path,'PUT',legacy_write,token(d[1]))
  check('legacy availability write omits the new field and preserves nonempty assignments',
        st==200 and legacy_saved=={**legacy_owner[1],'revision':str(int(assigned_avail['revision'])+1)} and
        get(avail_path,d[1])[1]['serviceAreas']==expected_areas)
  assigned_avail=get(avail_path,d[1])[1]
  st,kept_avail=call(url,avail_path,'PUT',{'acceptingOrders':False,'pauseReason':'تحديث جغرافي','pickupEnabled':True,'deliveryEnabled':True,'revision':assigned_avail['revision']},token(d[1]))
  check('omitting serviceAreaIds preserves assigned areas',st==200 and kept_avail['serviceAreas']==expected_areas)
  st,kept_open=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':kept_avail['revision']},token(d[1]))
  check('reopening store preserves assigned areas',st==200 and kept_open['serviceAreas']==expected_areas)
  stock_before_geo=get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']
  del_dest={'serviceAreaId':geo_area_a['id'],'address':'شارع المعلا مبنى 12','recipientName':'سالم محمد'}
  del_payload={'requestId':'d4500000-0000-4000-8000-000000000001','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}],'handoverMethod':'delivery','deliveryDestination':del_dest}
  check('delivery order to unassigned service area refused without reserving stock',call(url,'/orders','POST',{**del_payload,'requestId':'d4500000-0000-4000-8000-000000000002','deliveryDestination':{**del_dest,'serviceAreaId':geo_area_c['id']}},token(a[1]))[0]==409 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_geo)
  st,del_order=call(url,'/orders','POST',del_payload,token(a[1]))
  expected_del_snap={'serviceAreaId':geo_area_a['id'],'cityName':geo_city['name'],'serviceAreaName':geo_area_a['name'],'address':'شارع المعلا مبنى 12','recipientName':'سالم محمد'}
  check('delivery order captures Store Captain source and service-area snapshot on customer and store views',st==200 and del_order.get('handoverMethod')=='delivery' and del_order.get('deliverySource')=='store' and del_order.get('deliveryDestination')==expected_del_snap and any(o['id']==del_order['id'] and o.get('deliverySource')=='store' and o.get('deliveryDestination')==expected_del_snap for o in get(f'/stores/{pub_id}/orders',d[1])[1]))
  check('delivery order replay requires identical source, handover and destination',call(url,'/orders','POST',del_payload,token(a[1]))==(200,del_order) and call(url,'/orders','POST',{**del_payload,'deliverySource':'bthwani'},token(a[1]))[0]==409 and call(url,'/orders','POST',{**del_payload,'deliveryDestination':{**del_dest,'address':'عنوان مختلف'}},token(a[1]))[0]==409 and call(url,'/orders','POST',{**del_payload,'handoverMethod':'pickup','deliveryDestination':None},token(a[1]))[0]==400)
  st,_=call(url,f"/orders/{del_order['id']}/cancel",'POST',{'revision':del_order['revision']},token(a[1]))
  check('cancelling delivery order restores stock cleanly',st==200 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_geo)
  st,no_pick_avail=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':False,'deliveryEnabled':True,'revision':kept_open['revision']},token(d[1]))
  check('pickup order refused when store disables pickup',st==200 and call(url,'/orders','POST',{'requestId':'d4500000-0000-4000-8000-000000000003','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}],'handoverMethod':'pickup'},token(a[1]))[0]==409)
  st,pick_restored=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'revision':no_pick_avail['revision']},token(d[1]))
  st2,pick_order=call(url,'/orders','POST',{'requestId':'d4500000-0000-4000-8000-000000000004','storeId':pub_id,'items':[{'itemId':item1['id'],'quantity':1}],'handoverMethod':'pickup'},token(a[1]))
  st3,_=call(url,f"/orders/{pick_order['id']}/cancel",'POST',{'revision':pick_order['revision']},token(a[1])) if st2==200 else (0,None)
  check('pickup order succeeds when pickup enabled and cancels cleanly',st==200 and st2==200 and pick_order.get('handoverMethod')=='pickup' and st3==200 and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_geo)
  st,geo_area_a=call(url,f"/operator/service-areas/{geo_area_a['id']}",'PUT',{'name':geo_area_a['name'],'active':False,'revision':geo_area_a['revision']},token(op[1]))
  check('operator deactivation hides area from public store immediately and blocks new delivery orders while preserving snapshot',st==200 and store_projection(f'/public/stores/{pub_id}')[1]['serviceAreas']==[expected_areas[1]] and call(url,'/orders','POST',{**del_payload,'requestId':'d4500000-0000-4000-8000-000000000005'},token(a[1]))[0]==409 and get(f"/orders/{del_order['id']}",a[1])[1].get('deliveryDestination')==expected_del_snap)
  st,geo_area_a=call(url,f"/operator/service-areas/{geo_area_a['id']}",'PUT',{'name':geo_area_a['name'],'active':True,'revision':geo_area_a['revision']},token(op[1]))
  check('operator reactivation restores area on public store',st==200 and store_projection(f'/public/stores/{pub_id}')[1]['serviceAreas']==expected_areas)
  st,cleared_avail=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'serviceAreaIds':[],'revision':pick_restored['revision']},token(d[1]))
  check('explicit empty serviceAreaIds clears assigned store areas',st==200 and cleared_avail['serviceAreas']==[] and store_projection(f'/public/stores/{pub_id}')[1]['serviceAreas']==[])
  if os.environ.get('BTHWANI_BROWSER')=='1':
   orders_before_geo_browser=len(get('/orders',a[1])[1])
   wallet_before_geo_browser=get('/wallet',a[1])[1]
   browser_credit_status,_=credit_fixture(
    {'requestId':'f1234567-1111-4111-8111-111111111111','personId':1,'amountMinor':1000,'currency':'YER'},token(op[1]))
   funded_wallet=get('/wallet',a[1])[1]
   check('service-area browser checkout has explicit synthetic funding',browser_credit_status==200 and
    funded_wallet[0]['balanceMinor']==wallet_before_geo_browser[0]['balanceMinor']+1000)
   wallet_before_geo_browser=funded_wallet
   sp.run([os.environ['BTHWANI_NODE'],TEST/'browser.cjs','--service-areas'],input=json.dumps([url,d[2],d[3],pub_store['name'],pub_id,geo_area_a['serviceAreaId'] if 'serviceAreaId' in geo_area_a else geo_area_a['id'],f"{geo_city['name']} — {geo_area_a['name']}",a[2],a[3],d[1]]),text=True,timeout=120,check=True)
   after_browser_avail=get(avail_path,d[1])[1]
   cust_orders_after=get('/orders',a[1])[1]
   check('browser delivery checkout created platform-Captain order with snapshot and service areas assigned',after_browser_avail['serviceAreas']==expected_areas[:1] and len(cust_orders_after)==orders_before_geo_browser+1 and cust_orders_after[-1].get('handoverMethod')=='delivery' and cust_orders_after[-1].get('deliverySource')=='bthwani' and cust_orders_after[-1].get('deliveryDestination',{}).get('recipientName')=='سالم المتصفح')
   check('browser cancellation releases the original wallet hold and preserves the delivery snapshot',cust_orders_after[-1]['status']=='cancelled' and cust_orders_after[-1]['paymentStatus']=='released' and get('/wallet',a[1])[1]==wallet_before_geo_browser)
   st,cleared_browser=call(url,avail_path,'PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'serviceAreaIds':[],'revision':after_browser_avail['revision']},token(d[1]))
   check('store service areas and browser test order reset cleanly',st==200 and cleared_browser['serviceAreas']==[] and get(f'/public/stores/{pub_id}/items')[1][0]['stockQty']==stock_before_geo)
  check('cleanup test service areas and city',
   call(url,f"/operator/service-areas/{geo_area_a['id']}",'PUT',{'name':geo_area_a['name'],'active':False,'revision':geo_area_a['revision']},token(op[1]))[0]==200 and
   call(url,f"/operator/service-areas/{geo_area_b['id']}",'PUT',{'name':geo_area_b['name'],'active':False,'revision':geo_area_b['revision']},token(op[1]))[0]==200 and
   call(url,f"/operator/service-areas/{geo_area_c['id']}",'PUT',{'name':geo_area_c['name'],'active':False,'revision':geo_area_c['revision']},token(op[1]))[0]==200 and
   call(url,f"/operator/cities/{geo_city['id']}",'PUT',{'name':geo_city['name'],'countryCode':'YE','active':False,'revision':geo_city['revision']},token(op[1]))[0]==200)
  check('customer confirmation idempotent',delivery(a,'receive',15,proof)==delivery(a,'receive',15,proof)==(200,{'revision':'16'}))
  check('delivery completion consumes its reservation exactly once',sql(f"SELECT state FROM inventory.reservations WHERE order_id={delivery_id}")=='consumed' and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={delivery_id} AND kind='consume' AND available_before=available_after")=='1')
  check('delivery clears proof',sql(f"SELECT handoff_code IS NULL FROM fulfillment.deliveries WHERE order_id={delivery_id}")=='t')
  check('completed delivery leaves task board',get('/orders/deliveries',other[1])==(200,[]) and get(f'/orders/{delivery_id}',a[1])[1]['deliveryStatus']=='delivered')
  stage='commission agreements and policy settlement'
  check('runtime cannot write store commissions directly',sql("SELECT NOT has_table_privilege('scope_runtime','finance.store_commissions','INSERT,UPDATE,DELETE')")=='t')
  policy_body={'commissionBps':500,'revision':0,'requestId':str(uuidlib.uuid4())}
  check('ordinary Operator cannot publish financial policy',
    call(url,f'/operator/stores/{pub_id}/commission-policy','PUT',policy_body,token(c[1]))[0]==403 and
    call(url,f'/operator/stores/{pub_id}/commission','PUT',{'commissionBps':500},token(c[1]))[0] in (404,405))
  check('non-operator denied commission and policy settlement',get('/operator/commissions',a[1])[0]==403 and call(url,f'/operator/stores/{pub_id}/commission-policy','PUT',policy_body,token(a[1]))[0]==403 and get('/operator/orders/unsettled',a[1])[0]==403 and call(url,f'/operator/orders/{delivery_id}/settle','POST',None,token(a[1]))[0]==403)
  check('commission rejects unknown store and out-of-range bps',call(url,'/operator/stores/999999/commission-policy','PUT',policy_body,token(op[1]))[0]==404 and call(url,f'/operator/stores/{pub_id}/commission-policy','PUT',{**policy_body,'commissionBps':5001},token(op[1]))[0]==400)
  check('operator configures store commission',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),500)[1]['commissionBps']==500 and any(c['storeId']==pub_id and c['commissionBps']==500 for c in get('/operator/commissions',op[1])[1]))
  check('preview rate changed before policy settlement',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),600)[0]==200)
  check('completed order visible in operator unsettled queue',any(u['orderId']==delivery_id and u['commissionBps']==500 for u in get('/operator/orders/unsettled',op[1])[1]))
  st_pol,pol_entry=call(url,f'/operator/orders/{delivery_id}/settle','POST',None,token(op[1]))
  check('operator settles order by configured policy idempotently',st_pol==200 and pol_entry['referenceType']=='order_settle' and pol_entry['referenceId']==delivery_id and call(url,f'/operator/orders/{delivery_id}/settle','POST',None,token(op[1]))==(200,pol_entry) and not any(u['orderId']==delivery_id for u in get('/operator/orders/unsettled',op[1])[1]))
  check('policy changes after settlement do not reinterpret committed input',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),700)[0]==200 and call(url,f'/operator/orders/{delivery_id}/settle','POST',None,token(op[1]))==(200,pol_entry) and call(url,f'/stores/{pub_id}/orders/{delivery_id}/settle','POST',{'commissionBps':600},token(d[1]))[0]==409)
  check('runtime cannot update settlement input evidence',sql("SELECT NOT has_column_privilege('scope_runtime','finance.journal_entries','settled_commission_bps','UPDATE')")=='t')
  check('synthetic preview commission restored',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),500)[0]==200)
  check('delivery settles once after receipt',settle_delivery()[0]==200 and settle_delivery()[0]==200 and get('/merchant/wallets',d[1])[1][0]['balanceMinor']==856)
  check('double-entry journal entries sum to zero',sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING SUM(amount_minor) <> 0) t")=='0')
  check('all account balances equal sum of postings',sql("SELECT count(*) FROM finance.accounts a LEFT JOIN (SELECT account_id, COALESCE(SUM(amount_minor),0) AS total FROM finance.postings GROUP BY account_id) p ON p.account_id=a.id WHERE a.balance_minor <> COALESCE(p.total,0)")=='0')
  check('non-operator denied ledger overview',get('/operator/ledger/accounts',a[1])[0]==403 and get('/operator/ledger/entries',a[1])[0]==403)
  st_acc,accs=get('/operator/ledger/accounts',op[1])
  st_ent,ents=get('/operator/ledger/entries',op[1])
  check('operator ledger accounts balance to zero and entries record topup and settlement',st_acc==200 and st_ent==200 and sum(x['balanceMinor'] for x in accs)==0 and any(e['referenceType']=='topup' for e in ents) and any(e['referenceType']=='order_settle' for e in ents))
  stage='shared stock identity'
  # Use an independent SKU and the real authorized shared-offer command.
  shared_req={'requestId':'b2900000-0000-4000-8000-000000000001','title':'Shared stock fixture','unit':'piece','priceMinor':100,'currency':'YER','stockQty':5,'available':True}
  st,shared=seed_legacy_offer(d[1],shared_req)
  check('shared stock fixture created through authorized existing contract',st==200)
  first=shared['id']
  share_path=f'/stores/{pub_id}/items/{first}/shared-offers'
  share_input={'requestId':'b3200000-0000-4000-8000-000000000001','sourceRevision':shared['revision'],'priceMinor':200,'currency':'YER','available':True}
  share=lambda actor,body=share_input,path=share_path:call(url,path,'POST',body,token(actor))
  def stock_effects():
   return sql("SELECT concat_ws(':',(SELECT count(*) FROM catalog.products),(SELECT count(*) FROM catalog.variants),(SELECT count(*) FROM catalog.store_skus),(SELECT count(*) FROM inventory.stock),(SELECT count(*) FROM inventory.movements),(SELECT count(*) FROM inventory.reservations))")
  before_share=stock_effects()
  check('shared offer rejects unauthorized actors and unknown source',share(a[1])[0]==404 and share(c[1])[0]==403 and share(op[1])[0]==404 and call(url,share_path,'POST',share_input)[0]==401 and share(d[1],path=f'/stores/{created["id"]}/items/{first}/shared-offers')[0]==404)
  check('shared offer rejects invalid and stale command without stock effects',share(d[1],{**share_input,'stockQty':5})[0]==400 and share(d[1],{**share_input,'priceMinor':-1})[0]==400 and share(d[1],{**share_input,'sourceRevision':'2'})[0]==409 and stock_effects()==before_share)
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   creations=list(pool.map(lambda _:share(d[1]),range(2)))
  st,receipt=creations[0]
  check('concurrent identical shared offer creation returns one immutable receipt',st==200 and creations[1]==creations[0] and receipt['sourceItemId']==first and receipt['storeId']==pub_id and receipt['requestId']==share_input['requestId'] and receipt['priceMinor']==200)
  alias=receipt['itemId']
  check('shared offer creates no product SKU stock or movement duplicates',alias!=first and stock_effects()==before_share and sql(f"SELECT count(*) FROM catalog.shared_offer_intents WHERE offer_id={alias} AND source_item_id={first}")=='1' and sql(f"SELECT count(DISTINCT stock_id) FROM catalog.store_items WHERE id IN ({first},{alias})")=='1')
  check('changed shared intent and cross-command replay rejected',share(d[1],{**share_input,'priceMinor':201})[0]==409 and share(d[1],{**share_input,'requestId':shared_req['requestId']})[0]==409 and seed_legacy_offer(d[1],{**shared_req,'requestId':share_input['requestId'],'priceMinor':200})[0]==409)
  shared_qty=lambda:sql(f"SELECT s.available_qty FROM inventory.stock s JOIN catalog.store_items i ON i.stock_id=s.id WHERE i.id={first}")
  shared_revs=lambda:sql(f"SELECT string_agg(revision::text,',' ORDER BY id) FROM catalog.store_items WHERE id IN ({first},{alias})")
  shared_body=lambda suffix,lines:{'requestId':f'b2900000-0000-4000-8000-{suffix:012d}','storeId':pub_id,'items':[{'itemId':i,'quantity':q} for i,q in lines]}
  check('two public offers project the same authoritative five units',shared_qty()=='5' and all(x['stockQty']==5 for x in get(f'/public/stores/{pub_id}/items')[1] if x['id'] in (first,alias)))
  check('aggregated demand cannot oversell one stock identity',call(url,'/orders','POST',shared_body(2,[(first,3),(alias,3)]),token(a[1]))[0]==409 and shared_qty()=='5' and shared_revs()=='1,1')
  st,both=call(url,'/orders','POST',shared_body(3,[(first,2),(alias,2)]),token(a[1]))
  check('aggregate successful reservation decrements once and invalidates both offer revisions',st==200 and both['totalMinor']==600 and shared_qty()=='1' and shared_revs()=='2,2' and sql(f"SELECT count(DISTINCT stock_id) FROM commerce.order_items WHERE order_id={both['id']}")=='1')
  check('shared order records one aggregate durable obligation and reserve movement',sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={both['id']}")=='held:4' and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={both['id']} AND kind='reserve' AND available_before=5 AND available_after=1 AND quantity=4")=='1')
  check('shared creation replay returns original receipt after stock and source revision change',share(d[1])==(200,receipt) and shared_qty()=='1' and share(d[1],{**share_input,'requestId':'b3200000-0000-4000-8000-000000000002'})[0]==409)
  stock_path=f'/stores/{pub_id}/items/{first}/stock'
  alias_path=f'/stores/{pub_id}/items/{alias}/stock'
  sd_status,sd=get(stock_path,d[1]); alias_status,alias_sd=get(alias_path,d[1])
  check('scoped stock detail exposes one shared identity and exact held aggregate',sd_status==alias_status==200 and sd['stockId']==alias_sd['stockId'] and sd['skuId']==alias_sd['skuId'] and sd['itemId']==first and alias_sd['itemId']==alias and sd['availableQty']==1 and sd['heldQty']=='4' and sd['recentReservations'][0]['state']=='held' and sd['recentMovements'][0]['kind']=='reserve')
  check('stock detail excludes customer identity and is denied outside owned scope',set(sd['recentReservations'][0])=={'orderId','quantity','unit','state','origin','recordedAt','resolvedAt'} and get(stock_path,a[1])[0]==404 and get(stock_path,c[1])[0]==403 and get(stock_path,op[1])[0]==404 and call(url,stock_path)[0]==401 and get(f'/stores/{created["id"]}/items/{first}/stock',d[1])[0]==404 and get(f'/stores/{pub_id}/items/999999/stock',d[1])[0]==404)
  check('stock detail keeps raw inventory private',sql("SELECT NOT has_table_privilege('scope_runtime','inventory.stock','SELECT') AND NOT has_table_privilege('scope_runtime','inventory.movements','SELECT') AND NOT has_table_privilege('scope_runtime','inventory.reservations','SELECT')")=='t')
  check('stale alias editor cannot overwrite reserved quantity',call(url,f'/stores/{pub_id}/items/{alias}','PUT',{'title':'Shared stock fixture','unit':'piece','priceMinor':200,'currency':'YER','stockQty':5,'available':True,'revision':'1'},token(d[1]))[0]==409 and shared_qty()=='1')
  cancel_shared=lambda:call(url,f"/orders/{both['id']}/cancel",'POST',{'revision':'1'},token(a[1]))
  check('aggregate release and retry restore stock exactly once',cancel_shared()[0]==200 and cancel_shared()[0]==200 and shared_qty()=='5' and shared_revs()=='3,3')
  check('shared order records exactly one release movement and resolved obligation',sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={both['id']}")=='released:4' and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={both['id']} AND kind='release' AND available_before=1 AND available_after=5 AND quantity=4")=='1')
  st,after_release=get(stock_path,d[1])
  check('scoped stock detail reads released obligation and movement',st==200 and after_release['availableQty']==5 and after_release['heldQty']=='0' and after_release['recentReservations'][0]['state']=='released' and after_release['recentMovements'][0]['kind']=='release')
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   aliases=list(pool.map(lambda p:call(url,'/orders','POST',p[1],token(p[0])),[(a[1],shared_body(4,[(first,4)])),(b[1],shared_body(5,[(alias,4)]))]))
  check('different customers competing through different offers cannot oversell shared stock',sorted(x[0] for x in aliases)==[200,409] and shared_qty()=='1' and shared_revs()=='4,4')
  shared_winner=next(x[1] for x in aliases if x[0]==200)
  reject_shared=lambda:call(url,f"/stores/{pub_id}/orders/{shared_winner['id']}/transition",'POST',{'action':'reject','revision':'1'},token(d[1]))
  check('merchant rejection restores captured shared stock once',reject_shared()[0]==200 and reject_shared()[0]==200 and shared_qty()=='5' and shared_revs()=='5,5')
  check('rejection records one terminal release',sql(f"SELECT state FROM inventory.reservations WHERE order_id={shared_winner['id']}")=='released' and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={shared_winner['id']} AND kind='release'")=='1')
  check('shared unit cannot be relabeled through an individual offer',call(url,f'/stores/{pub_id}/items/{alias}','PUT',{'title':'Shared stock fixture','unit':'box','priceMinor':200,'currency':'YER','stockQty':5,'available':True,'revision':'5'},token(d[1]))[0]==409 and shared_qty()=='5')
  st,_=call(url,f'/stores/{pub_id}/items/{alias}','PUT',{'title':'Shared name edited','unit':'piece','priceMinor':200,'currency':'YER','stockQty':5,'available':True,'revision':'5'},token(d[1]))
  check('Merchant cannot rename a historical product through an offer',st==409 and shared_revs()=='5,5' and all(x['title']=='Shared stock fixture' for x in get(f'/public/stores/{pub_id}/items')[1] if x['id'] in (first,alias)))
  # Recounts are real owner commands; only recent history is returned.
  for i in range(22):
   st,recount=call(url,f'/stores/{pub_id}/items/{alias}','PUT',{'title':'Shared stock fixture','unit':'piece','priceMinor':200,'currency':'YER','stockQty':6 if i%2==0 else 5,'available':True,'revision':str(5+i)},token(d[1]))
   if st!=200:raise RuntimeError('shared history fixture recount failed')
  st,bounded_history=get(stock_path,d[1])
  check('stock history read is bounded with explicit truncation',st==200 and bounded_history['moreMovements'] and len(bounded_history['recentMovements'])==20 and bounded_history['recentMovements'][0]['availableAfter']==5 and int(bounded_history['recentMovements'][0]['id'])>int(bounded_history['recentMovements'][-1]['id']))
  # The receipt survives mutable offer price edits and retains original input.
  st,changed=call(url,f'/stores/{pub_id}/items/{alias}','PUT',{'title':'Shared stock fixture','unit':'piece','priceMinor':201,'currency':'YER','stockQty':5,'available':True,'revision':'27'},token(d[1]))
  check('shared receipt survives subsequent offer price changes',st==200 and changed['priceMinor']==201 and share(d[1])==(200,receipt))
  check('runtime cannot directly alter shared offer intent evidence',sql("SELECT NOT has_table_privilege('scope_runtime','catalog.shared_offer_intents','SELECT,INSERT,UPDATE,DELETE')")=='t')
  # Hide fixture offers from later UI journeys without changing stock or history.
  sql(f"UPDATE catalog.store_items SET available=false WHERE id IN ({first},{alias})")
  stage='historical order terms readback'
  # Synthetic missing-evidence fixture only in the disposable runtime database.
  # Genuine upgrade preservation is verified separately in locked-migrate.
  check('historical readback fixture funding',credit_fixture({'requestId':'81010000-0000-4000-8000-000000000097','personId':1,'amountMinor':300,'currency':'YER'},token(op[1]))[0]==200)
  sql(f"WITH k AS (SELECT catalog.initialize_private_sku({pub_id},'Synthetic legacy fixture') AS id), s AS (SELECT id AS sku_id,inventory.initialize_available(id,'piece',3) AS stock_id FROM k) INSERT INTO catalog.store_items (id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency) SELECT 8101,{pub_id},gen_random_uuid(),sku_id,stock_id,'piece',100,'YER' FROM s")
  st,unbound=call(url,'/orders','POST',{'requestId':'81010000-0000-4000-8000-000000000099','storeId':pub_id,'items':[{'itemId':8101,'quantity':1}]},token(a[1]))
  check('historical readback fixture order created',st==200)
  legacy_id=unbound['id']
  check('historical readback fixture held',pay_order(call,url,legacy_id,'81010000-0000-4000-8000-000000000098',token(a[1]))[0]==200)
  check('historical readback fixture accepted',call(url,f'/stores/{pub_id}/orders/{legacy_id}/transition','POST',{'action':'accept','revision':'1'},token(d[1]))[0]==200)
  check('historical readback fixture ready',call(url,f'/stores/{pub_id}/orders/{legacy_id}/transition','POST',{'action':'mark_ready','revision':'2'},token(d[1]))[0]==200)
  st,committed_pickup=call(url,'/orders','POST',{'requestId':'81010000-0000-4000-8000-000000000094','storeId':pub_id,'items':[{'itemId':8101,'quantity':1}],'handoverMethod':'pickup'},token(a[1]))
  check('explicit pickup fixture reserved',st==200 and committed_pickup['handoverMethod']=='pickup')
  committed_id=committed_pickup['id']
  check('explicit pickup payment held',pay_order(call,url,committed_id,'81010000-0000-4000-8000-000000000093',token(a[1]))[0]==200)
  for action,revision in [('accept',1),('mark_ready',2)]:
   check('explicit pickup order '+action,call(url,f'/stores/{pub_id}/orders/{committed_id}/transition','POST',{'action':action,'revision':str(revision)},token(d[1]))[0]==200)
  def set_pickup(enabled):
   st,current=get(avail_path,d[1])
   writable={k:current[k] for k in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
   expected={**current,'pickupEnabled':enabled,'revision':str(int(current['revision'])+1)}
   check('merchant changes pickup eligibility and preserves omitted schedule',st==200 and call(url,avail_path,'PUT',{**writable,'pickupEnabled':enabled},token(d[1]))==(200,expected))
  def complete_legacy():
   return call(url,f'/stores/{pub_id}/orders/{legacy_id}/transition','POST',{'action':'complete','revision':'3'},token(d[1]))
  set_pickup(False)
  before_pickup=get(f'/orders/{legacy_id}',a[1])
  check('delivery-only store refuses paid walk-in completion without changing ready order',before_pickup[0]==200 and complete_legacy()[0]==409 and get(f'/orders/{legacy_id}',a[1])==before_pickup)
  if os.environ.get('BTHWANI_BROWSER')=='1':
   pickup={'name':pub_store['name'],'orderId':legacy_id,'committedOrderId':committed_id,'customer':a[2:],'storeId':pub_id,'token':d[1],'methods':get(avail_path,d[1])[1]}
   sp.run([os.environ['BTHWANI_NODE'],TEST/'browser.cjs'],input=json.dumps([url,d[2],d[3],pickup]),text=True,timeout=90,check=True)
  else:
   check('committed pickup completes while new pickup is disabled',call(url,f'/stores/{pub_id}/orders/{committed_id}/transition','POST',{'action':'complete','revision':'3'},token(d[1]))[0]==200)
   set_pickup(True)
  st,picked=get(f'/orders/{committed_id}',a[1])
  check('committed pickup completion survives Store availability change with original hold',st==200 and picked['status']=='completed' and picked['handoverMethod']=='pickup' and picked['paymentStatus']=='held')
  check('committed pickup settles through original policy',call(url,f'/operator/orders/{committed_id}/settle','POST',None,token(op[1]))[0]==200)
  check('historical readback fixture completed',complete_legacy()[0]==200)
  set_pickup(False)
  check('pickup completion retry survives method change',complete_legacy()[0]==200)
  set_pickup(True)
  sql(f"DELETE FROM finance.order_commission_terms WHERE order_id={legacy_id}")
  check('legacy held obligation returned to Operator with explicit null',any(u['orderId']==legacy_id and u['commissionBps'] is None for u in get('/operator/orders/unsettled',op[1])[1]))
  check('legacy hold cannot be reinterpreted or silently settled',call(url,f'/operator/orders/{legacy_id}/settle','POST',None,token(op[1]))[0]==409 and get(f'/orders/{legacy_id}',a[1])[1]['paymentStatus']=='held')
  check('synthetic zero rate explicitly configured',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),0)[0]==200)
  st,zero=call(url,'/orders','POST',{'requestId':'81010000-0000-4000-8000-000000000096','storeId':pub_id,'items':[{'itemId':8101,'quantity':1}]},token(a[1]))
  check('zero rate order created and captured',st==200 and sql(f"SELECT commission_bps FROM finance.order_commission_terms WHERE order_id={zero['id']}")=='0')
  zero_id=zero['id']
  check('zero rate order held',pay_order(call,url,zero_id,'81010000-0000-4000-8000-000000000095',token(a[1]))[0]==200)
  for action,revision in [('accept',1),('mark_ready',2),('complete',3)]:
   check('zero rate order '+action,call(url,f'/stores/{pub_id}/orders/{zero_id}/transition','POST',{'action':action,'revision':str(revision)},token(d[1]))[0]==200)
  check('zero and unknown remain distinct in the actual queue',any(u['orderId']==zero_id and u['commissionBps']==0 for u in get('/operator/orders/unsettled',op[1])[1]) and any(u['orderId']==legacy_id and u['commissionBps'] is None for u in get('/operator/orders/unsettled',op[1])[1]))
  check('restore synthetic preview rate before zero settlement',configure_synthetic_commission(call,url,sql,pub_id,op[0],token(op[1]),500)[0]==200)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'operator/operator-browser.cjs','--order-terms'],input=json.dumps([url,op[2:],legacy_id,zero_id]),text=True,timeout=90,check=True)
   check('actual Operator unknown and zero rate UI journey',True)
  else:
   check('zero rate settles through policy endpoint',call(url,f'/operator/orders/{zero_id}/settle','POST',None,token(op[1]))[0]==200)
  check('zero settlement commits exact rate and unknown hold stays intact',sql(f"SELECT settled_commission_bps FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={zero_id}")=='0' and get(f'/orders/{legacy_id}',a[1])[1]['paymentStatus']=='held' and get(f'/orders/{zero_id}',a[1])[1]['paymentStatus']=='settled')
  check('operator reads the exact committed settlement and not the unresolved historical hold',
        get(f'/operator/orders/{zero_id}/settle',op[1])[0]==200 and get(f'/operator/orders/{legacy_id}/settle',op[1])[0]==404 and get(f'/operator/orders/{zero_id}/settle',a[1])[0]==403)
  check('ledger remains balanced after zero and unresolved terms',sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING SUM(amount_minor) <> 0) t")=='0' and sql("SELECT count(*) FROM finance.accounts a LEFT JOIN (SELECT account_id, COALESCE(SUM(amount_minor),0) AS total FROM finance.postings GROUP BY account_id) p ON p.account_id=a.id WHERE a.balance_minor <> COALESCE(p.total,0)")=='0')
  stage='versioned synthetic agreement order consumer'
  # Owner-only fixture in the disposable database; no runtime approval endpoint.
  sql(f"""WITH k AS (SELECT id,currency,catalog.initialize_private_sku({pub_id},title) AS sku_id
          FROM (VALUES (8201,'YER','Synthetic agreement item'),(8202,'USD','Synthetic expired agreement item')) f(id,currency,title)),
       s AS (SELECT *,inventory.initialize_available(sku_id,'piece',1) AS stock_id FROM k)
       INSERT INTO catalog.store_items (id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency)
       SELECT id,{pub_id},gen_random_uuid(),sku_id,stock_id,'piece',100,currency FROM s;
       INSERT INTO finance.store_agreement_versions
       (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
       VALUES ('82010000-0000-4000-8000-000000000001',{pub_id},'YER',400,'order_total','platform','wallet','truncate_minor',
               tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview'),
              ('82010000-0000-4000-8000-000000000002',{pub_id},'USD',200,'order_total','platform','wallet','truncate_minor',
               tstzrange(now()-interval '2 hours',now()-interval '1 hour','[)'),'synthetic_preview');
       """)
  agreement_id='82010000-0000-4000-8000-000000000001'
  expired_id='82010000-0000-4000-8000-000000000002'
  agreement_path=f'/stores/{pub_id}/agreement-versions'
  consent_path=f'{agreement_path}/{agreement_id}/consent'
  check('merchant sees own synthetic versions with exact terms and no approval',get(agreement_path,d[1])[0]==200 and any(v['versionId']==agreement_id and v['commissionBps']==400 and v['scope']=='synthetic_preview' and not v['consented'] and not v['reviewed'] and not v['scheduled'] for v in get(agreement_path,d[1])[1]))
  check('other scoped merchant cannot read or consent agreement',get(agreement_path,a[1])==(200,[]) and call(url,consent_path,'POST',None,token(a[1]))[0]==404)
  check('operator cannot consent on behalf of merchant',call(url,consent_path,'POST',None,token(op[1]))[0]==404)
  check('unauthenticated agreement read denied',call(url,agreement_path)[0]==401)
  check('expired version cannot receive new consent',call(url,f'{agreement_path}/{expired_id}/consent','POST',None,token(d[1]))[0]==409)
  check('consent rejects alternate body or wrong Store',call(url,consent_path,'POST',{'commissionBps':0},token(d[1]))[0]==400 and call(url,f'/stores/10/agreement-versions/{agreement_id}/consent','POST',None,token(d[1]))[0]==404)
  if os.environ.get('BTHWANI_BROWSER')=='1':
   qualify_catalogue_and_affiliation()
   check('actual Merchant private and shared creation replay after lost reply and remount',True)
   if 'merchant-agreement' not in sharded_journeys:
    sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'merchant-agreements/agreement-browser.cjs'],input=json.dumps([url,d[2],d[3],pub_store['name'],agreement_id,item1['id'],get(f'/stores/{pub_id}/items',d[1])[1][0]['title']]),text=True,timeout=90,check=True)
    check('actual Merchant browser confirms immutable synthetic agreement',True)
    check('actual Merchant inventory detail panel reads and closes scoped evidence',True)
    check('actual Merchant shared offer form creates inactive offer on the same stock',True)
  st,consent=call(url,consent_path,'POST',None,token(d[1]))
  check('consent creates or reads back one durable receipt',st==200 and consent['versionId']==agreement_id and call(url,consent_path,'POST',None,token(d[1]))==(200,consent) and sql("SELECT count(*) FROM finance.agreement_consents WHERE version_id='"+agreement_id+"'")=='1')
  check('consent never creates review or activation',any(v['versionId']==agreement_id and v['consented'] and not v['reviewed'] and not v['scheduled'] for v in get(agreement_path,d[1])[1]) and sql("SELECT count(*) FROM finance.agreement_reviews")=='0' and sql("SELECT count(*) FROM finance.agreement_activations")=='0')
  sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=6 AND store_id={pub_id}")
  check('revoked Store grant immediately denies inventory detail',get(stock_path,d[1])[0]==404)
  check('revoked Store grant denies prior shared offer receipt replay',share(d[1])[0]==404)
  check('revoked Store grant denies private creation receipt and replay',get(receipt_path,d[1])[0]==404 and seed_legacy_offer(d[1])[0]==404)
  check('revoked grant blocks agreement read and prior receipt replay',get(agreement_path,d[1])==(200,[]) and call(url,consent_path,'POST',None,token(d[1]))[0]==404)
  sql(f"UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=6 AND store_id={pub_id}")
  check('restored synthetic grant returns original receipt',call(url,consent_path,'POST',None,token(d[1]))==(200,consent))
  # Review and activation remain owner-only fixtures, not actual operator authority.
  sql("""INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
       SELECT id,6,gen_random_uuid() FROM finance.store_agreement_versions WHERE id='82010000-0000-4000-8000-000000000002';
       INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
       SELECT version_id,person_id,5,gen_random_uuid() FROM finance.agreement_consents;
       INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
       SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions;""")
  check('fixture credit for versioned order',credit_fixture({'requestId':'82010000-0000-4000-8000-000000000003','personId':1,'amountMinor':100,'currency':'YER'},token(op[1]))[0]==200)
  version_req={'requestId':'82010000-0000-4000-8000-000000000004','storeId':pub_id,'items':[{'itemId':8201,'quantity':1}]}
  # Durable reviewed preparation is separate from actual reservation and money.
  offer=next(i for i in call(url,f'/public/stores/{pub_id}/items')[1] if i['id']==8201)
  version_req['items'][0]['expected']={k:offer[k] for k in ('title','unit','priceMinor','currency')}
  attempt_path='/orders/checkout-attempt'
  def attempt_effects():
   return (sql("SELECT count(*) FROM commerce.orders"),sql("SELECT count(*) FROM inventory.movements"),sql("SELECT count(*) FROM finance.journal_entries"))
  before_attempt=attempt_effects()
  abandoned={**version_req,'requestId':'82010000-0000-4000-8000-000000000010'}
  abandon_path=attempt_path+'/'+abandoned['requestId']+'/close'
  check('no active attempt before reviewed preparation',get(attempt_path,a[1])[0]==404)
  stage='independent Store checkout recovery'
  journey_key='82010000-0000-4000-8000-000000000098'
  journey_path='/orders/checkout-journey?journeyId='+journey_key
  check('unknown checkout journey is owner-private, including latest',get('/orders/checkout-journey',a[1])[0]==404 and get(journey_path,b[1])[0]==404)
  second_pending={**abandoned,'storeId':pub_id+100000,'requestId':'82010000-0000-4000-8000-000000000091'}
  first_pending={**abandoned,'requestId':'82010000-0000-4000-8000-000000000090'}
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   distinct=list(pool.map(lambda body:call(url,journey_path,'PUT',body,token(a[1])),[first_pending,second_pending]))
  check('concurrent reviews for separate Stores both persist',distinct==[(200,first_pending),(200,second_pending)])
  summaries=[{'storeId':item['storeId'],'requestId':item['requestId'],'state':'pending','orderId':None} for item in [first_pending,second_pending]]
  expected_journey={'journeyId':journey_key,'stores':summaries}
  check('one durable owner-owned journey retains the two original requests and does not reserve',get(journey_path,a[1])==(200,expected_journey) and get('/orders/checkout-journey',a[1])==(200,expected_journey) and attempt_effects()==before_attempt)
  check('cannot attach a foreign command to a known journey or move an existing child',call(url,journey_path,'PUT',{**second_pending,'requestId':'82010000-0000-4000-8000-000000000095'},token(b[1]))[0]==409 and call(url,'/orders/checkout-journey?journeyId=82010000-0000-4000-8000-000000000097','PUT',first_pending,token(a[1]))[0]==409 and get(journey_path,b[1])[0]==404 and get('/orders/checkout-attempts',b[1])==(200,[]))

  check('owner can recover every active Store; other accounts see none',get('/orders/checkout-attempts',a[1])==(200,[first_pending,second_pending]) and get('/orders/checkout-attempts',b[1])==(200,[]) and call(url,'/orders/checkout-attempts')[0]==401)
  for pending,remaining in ((first_pending,[second_pending]),(second_pending,[])):
   check('explicit close retires only the selected Store command',call(url,attempt_path+'/'+pending['requestId']+'/close','POST',None,token(a[1]))==(200,{'requestId':pending['requestId']}) and get('/orders/checkout-attempts',a[1])==(200,remaining))
  check('independent preparation and closure leave order, inventory and money untouched',attempt_effects()==before_attempt)
  check('both closures remain traceable without creating either order',get(journey_path,a[1])==(200,{'journeyId':journey_key,'stores':[{**item,'state':'closed'} for item in summaries]}))

  check('reviewed preparation requires a linked actor and reviewed lines',call(url,attempt_path,'PUT',abandoned)[0]==401 and call(url,attempt_path,'PUT',{**abandoned,'items':[{'itemId':8201,'quantity':1}]},token(a[1]))[0]==400)
  # Competing reviewed saves from the same actor must converge to exactly
  # one active identity; retries of the winner must remain exact.
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   outcomes=list(pool.map(lambda body:call(url,attempt_path,'PUT',body,token(a[1])),[abandoned,version_req]))
  check('concurrent distinct preparations admit exactly one identity',sorted(x[0] for x in outcomes)==[200,409])
  winner=next(x[1] for x in outcomes if x[0]==200)
  winner_close=attempt_path+'/'+winner['requestId']+'/close'
  with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
   same=list(pool.map(lambda _:call(url,attempt_path,'PUT',winner,token(a[1])),range(3)))
  check('concurrent exact preparation retries preserve one active command',all(x==(200,winner) for x in same) and get(attempt_path,a[1])==(200,winner) and attempt_effects()==before_attempt)
  # A winning command cannot be reused once abandoned. Keep the subsequent
  # fixture identities fresh independently of which concurrent command won.
  check('close concurrent preparation winner without effects',call(url,winner_close,'POST',None,token(a[1]))==(200,{'requestId':winner['requestId']}) and attempt_effects()==before_attempt)
  abandoned={**abandoned,'requestId':'82010000-0000-4000-8000-000000000011'}
  abandon_path=attempt_path+'/'+abandoned['requestId']+'/close'
  version_req={**version_req,'requestId':'82010000-0000-4000-8000-000000000012'}
  check('durable preparation stores and replays exact reviewed intent',call(url,attempt_path,'PUT',abandoned,token(a[1]))==(200,abandoned) and call(url,attempt_path,'PUT',abandoned,token(a[1]))==(200,abandoned) and get(attempt_path,a[1])==(200,abandoned))
  check('active preparation isolated from other actors',get(attempt_path,b[1])[0]==404 and call(url,abandon_path,'POST',None,token(b[1]))[0]==404 and call(url,attempt_path,'PUT',abandoned,token(b[1]))[0]==409)
  check('active preparation rejects changed review or replacement identity',call(url,attempt_path,'PUT',{**abandoned,'items':[{**abandoned['items'][0],'quantity':2}]},token(a[1]))[0]==409 and call(url,attempt_path,'PUT',version_req,token(a[1]))[0]==409 and call(url,'/orders','POST',version_req,token(a[1]))[0]==409)
  check('preparation and denied replacement have no stock order or financial effect',attempt_effects()==before_attempt)
  check('explicit abandonment is idempotent and fences delayed reservation',call(url,abandon_path,'POST',None,token(a[1]))==(200,{'requestId':abandoned['requestId']}) and call(url,abandon_path,'POST',None,token(a[1]))==(200,{'requestId':abandoned['requestId']}) and get(attempt_path,a[1])[0]==404 and call(url,'/orders','POST',abandoned,token(a[1]))[0]==409 and attempt_effects()==before_attempt)
  check('closed identity cannot be prepared again',call(url,attempt_path,'PUT',abandoned,token(a[1]))[0]==409)
  stage='checkout attempt HTTP compatibility'
  legacy_review={**version_req,'requestId':'82010000-0000-4000-8000-000000000013'}
  exact_review={**legacy_review,'handoverMethod':'delivery','deliverySource':'bthwani','deliveryDestination':{
      'serviceAreaId':geo_area_a['id'],'address':'Synthetic rollback street','recipientName':'Synthetic Customer'}}
  rollback_close=attempt_path+'/'+exact_review['requestId']+'/close'
  effects_before_rollback=attempt_effects()
  check('durable save persists exact delivery review',call(url,attempt_path,'PUT',exact_review,token(a[1]))==(200,exact_review))
  check('current API defaults to the exact legacy attempt representation',
        get(attempt_path,a[1])==(200,legacy_review) and get(attempt_path+'?includeHandover=false',a[1])==(200,legacy_review))
  check('explicit opt-in returns original handover only to the linked owner',
        get(attempt_path+'?includeHandover=true',a[1])==(200,exact_review)
        and get(attempt_path+'?includeHandover=true',b[1])[0]==404
        and get(attempt_path+'?includeHandover=invalid',a[1])[0]==400)
  check('legacy projection cannot reserve an order or change amounts',
        call(url,'/orders','POST',legacy_review,token(a[1]))[0]==409 and attempt_effects()==effects_before_rollback)
  rollback_api=os.environ.get('BTHWANI_ROLLBACK_API')
  if rollback_api:
   stage='checkout recovery on rollback binary'
   with socket.socket() as sock:
    sock.bind(('127.0.0.1',0))
    rollback_port=sock.getsockname()[1]
   rollback_origin=f'http://127.0.0.1:{rollback_port}'
   rollback_proc=sp.Popen([rollback_api],stdout=sp.PIPE,stderr=sp.DEVNULL,env={**os.environ,
       'BTHWANI_API_SYNTHETIC_LOCAL':'1','BTHWANI_API_RUNTIME_DSN':f'postgres://scope_runtime:{rp}@127.0.0.1:{dp}/stores?sslmode=disable',
       'BTHWANI_API_IDENTITY_URL':kurl,'BTHWANI_API_LISTEN':f'127.0.0.1:{rollback_port}',
       'BTHWANI_API_BROWSER_ORIGIN':'','BTHWANI_API_WEB_ROOT':str(APP/'dist')})
   try:
    if not select.select([rollback_proc.stdout],[],[],15)[0] or os.read(rollback_proc.stdout.fileno(),256)!=(rollback_origin+'\n').encode():
     raise RuntimeError('rollback API startup not verified')
    check('rollback binary decodes only the owner legacy attempt shape',call(rollback_origin,attempt_path,headers=token(a[1]))==(200,legacy_review) and call(rollback_origin,attempt_path,headers=token(b[1]))[0]==404)
    check('rollback binary cannot reserve a projection missing reviewed delivery terms',call(rollback_origin,'/orders','POST',legacy_review,token(a[1]))[0]==409 and attempt_effects()==effects_before_rollback)
    check('rollback binary closes the original owned attempt idempotently without side effects',
          call(rollback_origin,rollback_close,'POST',None,token(b[1]))[0]==404 and
          call(rollback_origin,rollback_close,'POST',None,token(a[1]))==(200,{'requestId':exact_review['requestId']}) and
          call(rollback_origin,rollback_close,'POST',None,token(a[1]))==(200,{'requestId':exact_review['requestId']}) and
          get(attempt_path,a[1])[0]==404 and call(url,'/orders','POST',exact_review,token(a[1]))[0]==409 and attempt_effects()==effects_before_rollback)
   finally:
    stop_api(rollback_proc)
  else:
   check('owner can explicitly close the projected attempt without creating an order',
         call(url,rollback_close,'POST',None,token(a[1]))==(200,{'requestId':exact_review['requestId']})
         and get(attempt_path+'?includeHandover=true',a[1])[0]==404 and attempt_effects()==effects_before_rollback)
  check('new reviewed preparation preserves original request',call(url,attempt_path,'PUT',version_req,token(a[1]))==(200,version_req))
  st,version_order=call(url,'/orders','POST',version_req,token(a[1]))
  check('HTTP order binds active version rather than mutable preview rate',st==200 and sql(f"SELECT commission_bps::text || ':' || agreement_version_id::text FROM finance.order_commission_terms WHERE order_id={version_order['id']}")=='400:82010000-0000-4000-8000-000000000001')
  vid=version_order['id']
  request_readback=f"/orders/requests/{version_req['requestId']}"
  initial_receipt={'requestId':version_req['requestId'],'order':version_order}
  readback_state=(sql("SELECT count(*) FROM commerce.orders"),sql("SELECT count(*) FROM inventory.movements"),sql("SELECT count(*) FROM finance.journal_entries"))
  check('committed request readback restores original order without write',get(request_readback,a[1])==(200,initial_receipt) and get(request_readback,a[1])==(200,initial_receipt))
  check('request readback hides foreign and unknown order identities',get(request_readback,b[1])[0]==404 and get('/orders/requests/82010000-0000-4000-8000-000000000005',a[1])[0]==404 and call(url,request_readback)[0]==401)
  check('request readback rejects malformed and nil identities',get('/orders/requests/not-a-uuid',a[1])[0]==400 and get('/orders/requests/00000000-0000-0000-0000-000000000000',a[1])[0]==400)
  check('request readback has no order inventory or financial side effects',readback_state==(sql("SELECT count(*) FROM commerce.orders"),sql("SELECT count(*) FROM inventory.movements"),sql("SELECT count(*) FROM finance.journal_entries")))
  close_path=attempt_path+'/'+version_req['requestId']+'/close'
  check('committed attempt remains recoverable until explicit closure',get(attempt_path,a[1])==(200,version_req))
  check('closing committed attempt preserves authoritative order and effects',call(url,close_path,'POST',None,token(a[1]))==(200,{'requestId':version_req['requestId']}) and get(attempt_path,a[1])[0]==404 and get(request_readback,a[1])==(200,initial_receipt) and attempt_effects()==readback_state)
  check('versioned order replays original identity and terms',call(url,'/orders','POST',version_req,token(a[1]))==(200,version_order))
  expired_req={'requestId':'82010000-0000-4000-8000-000000000005','storeId':pub_id,'items':[{'itemId':8202,'quantity':1}]}
  check('HTTP expired agreement rejects order without reservation or fallback',call(url,'/orders','POST',expired_req,token(a[1]))[0]==409 and sql("SELECT s.available_qty FROM inventory.stock s JOIN catalog.store_items i ON i.stock_id=s.id WHERE i.id=8202")=='1' and sql("SELECT count(*) FROM commerce.orders WHERE request_id='82010000-0000-4000-8000-000000000005'")=='0')
  check('versioned order holds funds',pay_order(call,url,vid,'82010000-0000-4000-8000-000000000006',token(a[1]))[0]==200)
  for action,revision in [('accept',1),('mark_ready',2),('complete',3)]:
   check('versioned order '+action,call(url,f'/stores/{pub_id}/orders/{vid}/transition','POST',{'action':action,'revision':str(revision)},token(d[1]))[0]==200)
  check('versioned rate visible in unsettled consumer',any(u['orderId']==vid and u['commissionBps']==400 for u in get('/operator/orders/unsettled',op[1])[1]))
  check('mutable preview rate cannot settle versioned order',call(url,f'/stores/{pub_id}/orders/{vid}/settle','POST',{'commissionBps':500},token(d[1]))[0]==409)
  st,receipt=call(url,f'/operator/orders/{vid}/settle','POST',None,token(op[1]))
  check('versioned order settles once with exact captured rate',st==200 and call(url,f'/operator/orders/{vid}/settle','POST',None,token(op[1]))==(200,receipt) and sql(f"SELECT settled_commission_bps FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={vid}")=='400')
  st,settled_order=get(f'/orders/{vid}',a[1])
  check('request readback returns current settled order with unchanged original intent',st==200 and settled_order['paymentStatus']=='settled' and settled_order['items']==version_order['items'] and get(request_readback,a[1])==(200,{'requestId':version_req['requestId'],'order':settled_order}))
  branch_fixture_id=qualify_branches(pub_id,pub_store['name'],d,a,op)
  if postman:
   stage='Postman product contract readback'
   # Expected balances come from the independent journal in the isolated fixture.
   customer_balance=int(sql("SELECT coalesce(sum(p.amount_minor),0) FROM finance.accounts a JOIN finance.postings p ON p.account_id=a.id WHERE a.owner_type='customer' AND a.owner_id=1 AND a.account_kind='available' AND a.currency='YER'"))
   merchant_balance=int(sql("SELECT coalesce(sum(p.amount_minor),0) FROM finance.accounts a JOIN finance.postings p ON p.account_id=a.id JOIN merchants.merchants m ON m.id=a.owner_id WHERE a.owner_type='merchant' AND m.person_id=6 AND a.account_kind='available' AND a.currency='YER'"))
   postman_reports.append(run_collection(postman,ROOT/'postman/collections/product-contract',P/'contracts/http/openapi.json',
     {'baseUrl':url,'tokenA':a[1],'tokenMerchant':d[1],'tokenOperator':op[1],'tokenCaptain':other[1],
      'storeId':pub_id,'versionOrderId':vid,'versionRequestId':version_req['requestId'],'deliveryOrderId':delivery_id,'legacyOrderId':legacy_id,
      'agreementId':agreement_id,'customerBalance':customer_balance,'merchantBalance':merchant_balance,
      'settlementEntryId':receipt['entryId'],'historyItemId':first,'historyBefore':bounded_history['recentMovements'][-1]['id'],'branchFixtureId':branch_fixture_id},check))
   check('Postman replay retains exactly one committed settlement',sql(f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_settle' AND reference_id={vid}")=='1')
   covered=set().union(*(r['coveredOperations'] for r in postman_reports))
   print(f'Postman aggregate: {sum(r["requests"] for r in postman_reports)} requests, {sum(r["assertions"] for r in postman_reports)} assertions; {len(covered)}/{postman_reports[0]["operationCount"]} OpenAPI operations',flush=True)
  stage='explicit zero offer and mixed order'
  free_req={'requestId':'b3400000-0000-4000-8000-000000000010','title':'Zero price fixture','unit':'piece','priceMinor':0,'currency':'YER','stockQty':5,'available':True}
  for bad_price in (None,-1,0.5,9007199254740992):
   check('invalid price cannot create offer '+str(bad_price),seed_legacy_offer(d[1],{**free_req,'priceMinor':bad_price})[0]==400)
  check('absent price is not explicit zero',seed_legacy_offer(d[1],{k:v for k,v in free_req.items() if k!='priceMinor'})[0]==400)
  status,free=seed_legacy_offer(d[1],free_req)
  check('historical zero price receipt replays its original intent',status==200 and free['priceMinor']==0 and seed_legacy_offer(d[1],free_req)==(200,free) and get(f"/stores/{pub_id}/item-creations/{free_req['requestId']}",d[1])[1]['priceMinor']==0)
  free_url=f"/stores/{pub_id}/items/{free['id']}"
  free_update={k:free_req[k] for k in ('title','unit','priceMinor','currency','stockQty','available')}
  status,paid=call(url,free_url,'PUT',{**free_update,'priceMinor':150,'revision':free['revision']},token(d[1]))
  check('repricing does not rewrite zero creation receipt',status==200 and paid['priceMinor']==150 and get(f"/stores/{pub_id}/item-creations/{free_req['requestId']}",d[1])[1]['priceMinor']==0)
  alias_body={'requestId':'b3400000-0000-4000-8000-000000000011','sourceRevision':paid['revision'],'priceMinor':0,'currency':'YER','available':True}
  status,alias=call(url,free_url+'/shared-offers','POST',alias_body,token(d[1]))
  check('explicit free shared offer on paid stock',status==200 and alias['priceMinor']==0 and call(url,free_url+'/shared-offers','POST',alias_body,token(d[1]))==(200,alias))
  paid_id,free_id=paid['id'],alias['itemId']
  public={item['id']:item for item in get(f'/public/stores/{pub_id}/items')[1]}
  check('public paid and free offers share exact available quantity',public[paid_id]['priceMinor']==150 and public[free_id]['priceMinor']==0 and public[paid_id]['stockQty']==public[free_id]['stockQty']==5)
  def zero_order(suffix,lines):
   return {'requestId':f'b3400000-0000-4000-8000-{suffix:012d}','storeId':pub_id,'items':[{'itemId':item,'quantity':qty,'expected':{k:public[item][k] for k in ('title','unit','priceMinor','currency')}} for item,qty in lines]}
  def zero_state():
   return (get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])[1],get('/wallet',a[1])[1],sql("SELECT count(*) FROM commerce.orders"),sql("SELECT count(*) FROM finance.journal_entries"))
  # Closure races the original order command on the same Person lock.
  # Either commit first (one reservation) or close first (no order/effects).
  race_req=zero_order(18,[(free_id,1)])
  race_close=attempt_path+'/'+race_req['requestId']+'/close'
  before_race=zero_state()
  check('prepare free command for closure race',call(url,attempt_path,'PUT',race_req,token(a[1]))==(200,race_req))
  with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
   closing=pool.submit(call,url,race_close,'POST',None,token(a[1]))
   ordering=pool.submit(call,url,'/orders','POST',race_req,token(a[1]))
   closed,ordered=closing.result(),ordering.result()
  check('concurrent closure and order agree on original identity',closed==(200,{'requestId':race_req['requestId']}) and ordered[0] in (200,409) and get(attempt_path,a[1])[0]==404)
  race_receipt='/orders/requests/'+race_req['requestId']
  if ordered[0]==200:
   rid=ordered[1]['id']
   check('commit wins closure race with exactly one reservation and no finance effect',get(race_receipt,a[1])==(200,{'requestId':race_req['requestId'],'order':ordered[1]}) and call(url,'/orders','POST',race_req,token(a[1]))==ordered and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={rid}")=='held:1' and int(zero_state()[2])==int(before_race[2])+1 and zero_state()[3]==before_race[3])
   check('cancel committed race fixture',call(url,f'/orders/{rid}/cancel','POST',{'revision':'1'},token(a[1]))[0]==200 and get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])[1]['availableQty']==5)
  else:
   check('closure wins race without order stock or money effect',get(race_receipt,a[1])[0]==404 and call(url,'/orders','POST',race_req,token(a[1]))[0]==409 and zero_state()==before_race)
  set_pickup(False)
  before_zero=zero_state()
  free_order_req=zero_order(12,[(free_id,1)])
  check('delivery-only refuses free checkout without reservations or financial effects',call(url,'/orders','POST',free_order_req,token(a[1]))[0]==409 and zero_state()==before_zero)
  set_pickup(True)
  before_ledger=sql("SELECT count(*) FROM finance.journal_entries")
  with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
   attempts=list(pool.map(lambda _:call(url,'/orders','POST',free_order_req,token(a[1])),range(3)))
  check('concurrent free checkout reserves only once and requires no payment',all(x==attempts[0] and x[0]==200 for x in attempts) and attempts[0][1]['totalMinor']==0 and attempts[0][1]['paymentStatus']=='not_required')
  fid=attempts[0][1]['id']
  set_pickup(False)
  check('committed free pickup replays after pickup disabled',call(url,'/orders','POST',free_order_req,token(a[1]))==attempts[0])
  check('free order preserves terms and exact reservation without any ledger effect',sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={fid}")=='held:1' and sql(f"SELECT count(*) FROM finance.order_commission_terms WHERE order_id={fid}")=='1' and sql("SELECT count(*) FROM finance.journal_entries")==before_ledger)
  # A syntactically valid positive amount is deliberately incompatible with the free order.
  free_projection=get(f'/orders/{fid}',a[1])[1]
  free_pay={'requestId':'b3500000-0000-4000-8000-000000000001','terms':{
   'revision':free_projection['revision'],'totalMinor':1,'currency':free_projection['currency']}}
  check('free order refuses wallet payment and foreign cancellation',call(url,f'/orders/{fid}/pay','POST',free_pay,token(a[1]))[0]==409 and call(url,f'/orders/{fid}/cancel','POST',{'revision':'1'},token(b[1]))[0]==404 and sql("SELECT count(*) FROM finance.journal_entries")==before_ledger)
  status,free_cancel=call(url,f'/orders/{fid}/cancel','POST',{'revision':'1'},token(a[1]))
  check('free cancellation restores stock once without refund or journal',status==200 and free_cancel['paymentStatus']=='not_required' and call(url,f'/orders/{fid}/cancel','POST',{'revision':'1'},token(a[1]))==(200,free_cancel) and get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])[1]['availableQty']==5 and sql("SELECT count(*) FROM finance.journal_entries")==before_ledger)
  before_zero=zero_state()
  mixed_req=zero_order(14,[(paid_id,1),(free_id,2)])
  check('delivery-only refuses unaddressed paid and mixed orders without effects',
        all(call(url,'/orders','POST',req,token(a[1]))[0]==409 for req in (zero_order(19,[(paid_id,1)]),mixed_req)) and zero_state()==before_zero)
  st,zone_city=call(url,'/operator/cities','POST',{'countryCode':'YE','name':'Synthetic mixed checkout'},token(op[1]))
  check('create mixed checkout city',st==200)
  st,zone=call(url,f"/operator/cities/{zone_city['id']}/service-areas",'POST',{'name':'Synthetic mixed zone'},token(op[1]))
  check('create mixed checkout area',st==200)
  def mixed_coverage(ids):
   current=get(avail_path,d[1])[1]
   writable={k:current[k] for k in ('acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision')}
   st,saved=call(url,avail_path,'PUT',{**writable,'serviceAreaIds':ids},token(d[1]))
   check('update mixed checkout coverage',st==200 and [area['serviceAreaId'] for area in saved['serviceAreas']]==ids)
  mixed_coverage([zone['id']])
  check('active coverage alone cannot authorize an unaddressed order',call(url,'/orders','POST',mixed_req,token(a[1]))[0]==409 and zero_state()==before_zero)
  destination={'handoverMethod':'delivery','deliveryDestination':{**del_dest,'serviceAreaId':zone['id']}}
  check('mixed shared demand still cannot oversell',call(url,'/orders','POST',{**zero_order(13,[(free_id,3),(paid_id,3)]),**destination},token(a[1]))[0]==409 and zero_state()==before_zero)
  mixed_req.update(destination)
  status,mixed=call(url,'/orders','POST',mixed_req,token(a[1]))
  check('delivery-only mixed checkout succeeds with reviewed destination',status==200 and mixed['deliveryDestination']['serviceAreaId']==zone['id'])
  mixed_coverage([])
  set_pickup(True)
  mid=mixed['id']
  check('mixed checkout snapshots free line and reserves total shared demand exactly once',mixed['totalMinor']==150 and any(i['itemId']==free_id and i['unitPriceMinor']==i['lineTotalMinor']==0 and i['quantity']==2 for i in mixed['items']) and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={mid}")=='held:3' and call(url,'/orders','POST',mixed_req,token(a[1]))==(200,mixed))
  check('synthetic credit for exact mixed-order payment',credit_fixture({'requestId':'b3400000-0000-4000-8000-000000000015','personId':1,'amountMinor':150,'currency':'YER'},token(op[1]))[0]==200)
  wallet_before=get('/wallet',a[1])[1]
  status,hold=pay_order(call,url,mid,'b3400000-0000-4000-8000-000000000016',token(a[1]))
  check('mixed order holds positive total only',status==200 and hold['amountMinor']==150 and get('/wallet',a[1])[1][0]['balanceMinor']==wallet_before[0]['balanceMinor']-150)
  held_order=get(f'/orders/{mid}',a[1])
  held_wallet=get('/wallet',a[1])
  held_stock=get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])
  check('HTTP cancellation rejects a null revision and preserves the paid order, wallet and stock',
        call(url,f'/orders/{mid}/cancel','POST',{'revision':None},token(a[1]))[0]==400
        and get(f'/orders/{mid}',a[1])==held_order and get('/wallet',a[1])==held_wallet
        and get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])==held_stock)
  status,cancelled=call(url,f'/orders/{mid}/cancel','POST',{'revision':'1'},token(a[1]))
  check('mixed order cancellation restores exact funds and stock without duplicate effects',status==200 and cancelled['paymentStatus']=='released' and get('/wallet',a[1])[1]==wallet_before and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={mid}")=='released:3' and get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])[1]['availableQty']==5 and call(url,f'/orders/{mid}/cancel','POST',{'revision':'1'},token(a[1]))==(200,cancelled))
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1' or os.environ.get('BTHWANI_CHECKOUT_BROWSER')=='1':
   before_browser={o['id'] for o in get('/orders',a[1])[1]}
   pack_id=None
   if os.environ.get('BTHWANI_BROWSER')=='1' or os.environ.get('BTHWANI_CHECKOUT_BROWSER')=='1':
    # The full and focused checkout journeys consume the same synthetic offer.
    # Provision it by its durable request identity, never by a name search.
    status,pack=seed_legacy_item(f'/stores/{pub_id}/items',{'requestId':'b3400000-0000-4000-8000-000000000099',
      'title':'Synthetic fixed mass pack','unit':'عبوة 250 غ','priceMinor':300,'currency':'YER','stockQty':8,'available':True},token(d[1]))
    check('Synthetic fixed pack prepared for the checkout browser',status==200)
    pack_id=pack['id']
    public_packs=[i for i in get(f'/public/stores/{pub_id}/items')[1] if i['id']==pack_id]
    check('Merchant fixed pack stored as exact unit, count and price',len(public_packs)==1 and public_packs[0]['unit']=='عبوة 250 غ' and public_packs[0]['stockQty']==8 and public_packs[0]['priceMinor']==300)
   second_cart=None
   if pack_id is not None:
    st,second_store=create(d[1],{'name':'متجر سلة ثان','requestId':'e5234567-1111-4111-8111-111111111111'})
    check('Second checkout Store draft created',st==200)
    sid=second_store['id']
    check('Second checkout Store submitted',call(url,f'/stores/{sid}/draft','PUT',
      {'name':'متجر سلة ثان','city':'عدن','address':'شارع المعلا','categoryId':store_category_id('المخابز والحلويات'),'revision':'1','stage':'submitted'},token(d[1]))[0]==200)
    check('Second checkout Store published',call(url,f'/operator/store-submissions/{sid}/decision','POST',
      {'decision':'publish','note':'','revision':'2'},token(op[1]))[0]==200)
    second_store_id=second_store['id']
    # Marketplace discovery requires the owner's separate consent.
    second_consent=get(f'/stores/{second_store_id}/marketplace-consent',d[1])[1]
    if not second_consent['allowed']:
     st,second_consent=call(url,f'/stores/{second_store_id}/marketplace-consent','PUT',
      {'allowed':True,'revision':second_consent['revision']},token(d[1]))
     check('Second checkout Store explicitly joins marketplace discovery',st==200 and second_consent['allowed'])
    st,second_offer=seed_legacy_item(f'/stores/{second_store_id}/items',{
     'requestId':'e3234567-1111-4111-8111-111111111111','title':'Synthetic second cart item','unit':'piece',
     'priceMinor':37,'currency':'YER','stockQty':4,'available':True,
    },token(d[1]))
    check('second Store cart fixture has an independent available offer',st==200 and second_offer['storeId']==second_store_id and second_offer['stockQty']==4)
    second_cart=[second_store_id,second_offer['id'],other[2:]]
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'catalogue/customer-price-browser.cjs'],input=json.dumps([url,a[2:],pub_id,paid_id,free_id,pack_id,d[1],second_cart]),text=True,timeout=165,check=True)
   created_browser=[o for o in get('/orders',a[1])[1] if o['id'] not in before_browser]
   browser_free=[o for o in created_browser if o['totalMinor']==0]
   browser_mixed=[o for o in created_browser if o['totalMinor']==150]
   # The scheduled purchase runs inside the fixed-pack browser scenario.
   expected_orders,expected_free=(8,2) if pack_id is not None else (2,1)
   check('actual Customer browser creates the exact pickup and mixed orders for the enabled journeys',len(created_browser)==expected_orders and len(browser_free)==expected_free and len(browser_mixed)==1 and all(o.get('handoverMethod')=='pickup' for o in created_browser) and all(o['status']=='cancelled' and o['paymentStatus']=='not_required' for o in browser_free) and sorted((i['itemId'],i['quantity'],i['lineTotalMinor']) for i in browser_mixed[0]['items'])==sorted([(paid_id,1,150),(free_id,1,0)]))
   if pack_id is not None:
    pack_orders=[o for o in created_browser if o['totalMinor']==900]
    check('all fixed pack browser orders preserve exact reviewed quantities and release stock once',len(pack_orders)==4 and all(o['status']=='cancelled' and o['items']==[{'itemId':pack_id,'title':'Synthetic fixed mass pack','unit':'عبوة 250 غ','unitPriceMinor':300,'quantity':3,'lineTotalMinor':900}] and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={o['id']}")=='released:3' for o in pack_orders) and get(f'/stores/{pub_id}/items/{pack_id}/stock',d[1])[1]['availableQty']==8)
    sibling_orders=[o for o in created_browser if o['storeId']==second_store_id]
    check('resumed sibling releases the independent Store stock once',len(sibling_orders)==1 and sibling_orders[0]['status']=='cancelled' and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={sibling_orders[0]['id']}")=='released:1' and get(f"/stores/{second_store_id}/items/{second_offer['id']}/stock",d[1])[1]['availableQty']==4)
   browser_order=browser_mixed[0]
   status,released=call(url,f"/orders/{browser_order['id']}/cancel",'POST',{'revision':browser_order['revision']},token(a[1]))
   check('mixed browser order cancellation restores shared stock without payment',status==200 and released['status']=='cancelled' and get('/wallet',a[1])[1]==wallet_before and get(f'/stores/{pub_id}/items/{paid_id}/stock',d[1])[1]['availableQty']==5)
  before_ledger=sql("SELECT count(*) FROM finance.journal_entries")
  status,free_complete=call(url,'/orders','POST',zero_order(17,[(free_id,1)]),token(a[1]))
  check('free pickup order created',status==200 and free_complete['paymentStatus']=='not_required')
  done_id=free_complete['id']
  for action,revision in [('accept',1),('mark_ready',2)]:
   check('free pickup '+action,call(url,f'/stores/{pub_id}/orders/{done_id}/transition','POST',{'action':action,'revision':str(revision)},token(d[1]))[0]==200)
  check('free pickup does not authorize unqualified delivery',call(url,f'/orders/{done_id}/delivery','POST',{'action':'request','revision':'3'},token(a[1]))[0]==409)
  set_pickup(False)
  check('merchant completes free pickup',call(url,f'/stores/{pub_id}/orders/{done_id}/transition','POST',{'action':'complete','revision':'3'},token(d[1]))[0]==200 and get(f'/orders/{done_id}',a[1])[1]['paymentStatus']=='not_required' and sql(f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={done_id}")=='consumed:1')
  set_pickup(True)
  check('completed free pickup is not a settlement obligation',all(o['orderId']!=done_id for o in get('/operator/orders/unsettled',op[1])[1]) and call(url,f'/operator/orders/{done_id}/settle','POST',None,token(op[1]))[0]==409 and sql("SELECT count(*) FROM finance.journal_entries")==before_ledger)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   stage='platform delivery from a saved attempt through custody and receipt'
   mixed_coverage([zone['id']])
   platform_req={**zero_order(21,[(paid_id,1)]),**destination,'deliverySource':'bthwani'}
   check('platform Captain has no active Store affiliation',not any(m['personId']==7+claim_winner and m['active'] for m in get(f'/stores/{pub_id}/captains',d[1])[1]))
   st,replacement_window=get(availability,other[1])
   check('replacement Captain available on the platform',st==200 and set_window(other,replacement_window['revision'],60)[0]==200)
   check('saved delivery retains platform choice',call(url,attempt_path,'PUT',platform_req,token(a[1]))==(200,platform_req))
   check('synthetic funding for platform delivery',credit_fixture({'requestId':'b3400000-0000-4000-8000-000000000022','personId':1,'amountMinor':150,'currency':'YER'},token(op[1]))[0]==200)
   # The platform order is now subject to the synthetic-preview agreement.
   # Grant the synthetic approver and use the real policy API; never bypass claim.
   sql("INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (5)")
   pay_policy={'requestId':'b3400000-0000-4000-8000-000000000023','currency':'YER','amountMinor':50}
   policy_status,policy=call(url,'/operator/captain-pay-policies','POST',pay_policy,token(op[1]))
   check('synthetic operator approves platform Captain pay before claim',policy_status==200 and policy['currency']=='YER' and policy['amountMinor']==50)
   funded=get('/wallet',a[1])[1][0]['balanceMinor']
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','platform'],input=json.dumps([url,a[2:],captain[2:],d[2:],platform_req,pub_store['name'],None,None,other[2:]]),text=True,timeout=125,check=True)
   status,receipt=get('/orders/requests/'+platform_req['requestId'],a[1])
   check('platform receipt resolves the saved checkout identity',status==200 and receipt['requestId']==platform_req['requestId'])
   received=receipt['order']
   check('platform delivery records one Captain earning for the final assignment',
     sql(f"SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id={received['id']}")=='1')
   check('platform journey records exactly one reoffer and two claims',sql(f"SELECT count(*) FROM fulfillment.events WHERE order_id={received['id']} AND action='reoffer'")=='1' and sql(f"SELECT count(*) FROM fulfillment.events WHERE order_id={received['id']} AND action='claim'")=='2' and get('/orders/deliveries?includeDeliverySource=true',other[1])==(200,[]))
   check('platform handoff has one hold, one consumption and no remaining task',received['deliverySource']=='bthwani' and received['deliveryStatus']=='delivered' and received['paymentStatus']=='held' and get('/wallet',a[1])[1][0]['balanceMinor']==funded-150 and get('/orders/deliveries?includeDeliverySource=true',captain[1])==(200,[]) and sql(f"SELECT count(*) FROM inventory.movements WHERE order_id={received['id']} AND kind='consume'")=='1')
   stage='Store delivery source configuration and enforcement'
   avail_legacy=get(f'/stores/{pub_id}/availability',d[1])
   avail_sources=get(f'/stores/{pub_id}/availability?includeDeliverySources=true',d[1])
   check('availability projects delivery sources only on opt-in',avail_legacy[0]==200 and 'storeDeliveryEnabled' not in avail_legacy[1] and avail_sources[0]==200 and avail_sources[1]['storeDeliveryEnabled'] and avail_sources[1]['platformDeliveryEnabled'])
   check('disabling both delivery sources returns 400',call(url,f'/stores/{pub_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'storeDeliveryEnabled':False,'platformDeliveryEnabled':False,'revision':avail_sources[1]['revision']},token(d[1]))[0]==400)
   location_path=f'/stores/{pub_id}/discovery-location'
   location=get(location_path,d[1])[1]
   published=call(url,location_path,'PUT',{'revision':location['revision'],'profileRevision':location['profileRevision'],'latitude':15.3,'longitude':44.2},token(d[1]))
   check('public map fixture is published by its Merchant',published[0]==200)
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','sources'],input=json.dumps([url,a[2:],captain[2:],d[2:],platform_req,pub_store['name']]),text=True,timeout=110,check=True)
   withdrawn=call(url,location_path,'PUT',{'revision':published[1]['revision'],'profileRevision':published[1]['profileRevision'],'latitude':None,'longitude':None},token(d[1]))
   check('public map fixture can be withdrawn',withdrawn[0]==200 and 'discoveryLocation' not in get(f'/public/stores/{pub_id}?includeDiscoveryLocation=true')[1])
   avail_after_toggle=get(f'/stores/{pub_id}/availability?includeDeliverySources=true',d[1])[1]
   check('disabling store delivery blocks new store orders with 409',
         call(url,f'/stores/{pub_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'storeDeliveryEnabled':False,'platformDeliveryEnabled':True,'revision':avail_after_toggle['revision']},token(d[1]))[0]==200 and
         call(url,'/orders','POST',{**zero_order(22,[(paid_id,1)]),**destination,'deliverySource':'store'},token(a[1]))[0]==409 and
         call(url,f'/stores/{pub_id}/availability','PUT',{'acceptingOrders':True,'pauseReason':'','pickupEnabled':True,'deliveryEnabled':True,'storeDeliveryEnabled':True,'platformDeliveryEnabled':True,'revision':str(int(avail_after_toggle['revision'])+1)},token(d[1]))[0]==200)
   stage='Customer saved delivery addresses'
   alternate=alternate_address_area(zone_city,pub_id,op,d)
   addr_create=call(url,'/me/addresses','POST',{'label':'تجربة','serviceAreaId':zone['id'],'address':'شارع 1','recipientName':'اختبار','isDefault':False},token(a[1]))
   check('customer creates, isolates and deletes saved address via API',
         addr_create[0]==201 and
         call(url,f"/me/addresses/{addr_create[1]['id']}",'PUT',{'label':'x','serviceAreaId':zone['id'],'address':'y','recipientName':'z','isDefault':True,'revision':'1'},token(other[1]))[0]==404 and
         call(url,f"/me/addresses/{addr_create[1]['id']}",'PUT',{'label':'x','serviceAreaId':zone['id'],'address':'y','recipientName':'z','isDefault':True,'revision':'99'},token(a[1]))[0]==409 and
         call(url,f"/me/addresses/{addr_create[1]['id']}?revision={addr_create[1]['revision']}",'DELETE',headers=token(a[1]))[0]==204)
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','addresses'],input=json.dumps([url,a[2:],other[2:],d[2:],platform_req,pub_store['name'],f"{zone_city['name']} — {zone['name']}",alternate]),text=True,timeout=110,check=True)
   stage='Customer order history on the qualified runtime'
   current_orders=get('/orders',a[1])[1]
   newest_orders=sorted(current_orders,key=lambda row:row['id'],reverse=True)[:20]
   check('bounded history matches the newest exact owned orders in the existing runtime',
         get('/orders/page?state=all',a[1])==(200,{'items':newest_orders,'more':len(current_orders)>20}))
   active_id=next(row['id'] for row in newest_orders if row['status'] in ('pending','accepted','ready'))
   past_id=next(row['id'] for row in newest_orders if row['status'] in ('completed','cancelled','rejected'))
   foreign_orders=get('/orders',b[1])[1]
   foreign_id=max((row['id'] for row in foreign_orders),default=None)
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'delivery/delivery-browser.cjs','order-history'],input=json.dumps([url,a[2:],b[2:],d[2:],[active_id,past_id,foreign_id]]),text=True,timeout=100,check=True)
   check('Customer order filters recover and isolate accounts on the qualified runtime',True)
   mixed_coverage([])
  check('no zero-valued financial posting created',sql("SELECT count(*) FROM finance.postings WHERE amount_minor=0")=='0')
  check('versioned settlement preserves journal and balance invariants',sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING SUM(amount_minor) <> 0) t")=='0' and sql("SELECT count(*) FROM finance.accounts a LEFT JOIN (SELECT account_id, COALESCE(SUM(amount_minor),0) AS total FROM finance.postings GROUP BY account_id) p ON p.account_id=a.id WHERE a.balance_minor <> COALESCE(p.total,0)")=='0')
  check('every stock movement continues its prior observed balance and latest equals authority',sql("WITH seq AS (SELECT *,lag(available_after) OVER(PARTITION BY stock_id ORDER BY id) AS prior_qty,lag(unit) OVER(PARTITION BY stock_id ORDER BY id) AS prior_unit FROM inventory.movements), latest AS (SELECT DISTINCT ON(stock_id) stock_id,unit,available_after FROM inventory.movements ORDER BY stock_id,id DESC) SELECT NOT EXISTS(SELECT FROM seq WHERE available_before IS DISTINCT FROM prior_qty OR previous_unit IS DISTINCT FROM prior_unit) AND NOT EXISTS(SELECT FROM inventory.stock s LEFT JOIN latest l ON l.stock_id=s.id WHERE l.stock_id IS NULL OR l.unit<>s.unit OR l.available_after<>s.available_qty)")=='t')
  check('reservation quantities and dispositions reconcile to exact order lines and effects',sql("WITH demand AS (SELECT oi.order_id,oi.stock_id,sum(oi.quantity)::integer AS quantity,CASE WHEN o.status IN ('pending','accepted','ready') THEN 'held' WHEN o.status IN ('cancelled','rejected') THEN 'released' ELSE 'consumed' END AS state FROM commerce.order_items oi JOIN commerce.orders o ON o.id=oi.order_id GROUP BY oi.order_id,oi.stock_id,o.status) SELECT NOT EXISTS(SELECT FROM demand d FULL JOIN inventory.reservations r USING(order_id,stock_id) WHERE d.quantity IS DISTINCT FROM r.quantity OR d.state IS DISTINCT FROM r.state) AND NOT EXISTS(SELECT FROM inventory.reservations r WHERE (SELECT count(*) FROM inventory.movements m WHERE m.order_id=r.order_id AND m.stock_id=r.stock_id AND m.kind='reserve')<>1 OR (SELECT count(*) FROM inventory.movements m WHERE m.order_id=r.order_id AND m.stock_id=r.stock_id AND m.kind IN ('release','consume'))<>CASE WHEN r.state='held' THEN 0 ELSE 1 END)")=='t')
  if os.environ.get('BTHWANI_BROWSER')=='1':
   stage='disposable browser journey'
   guest=register(4)
   sql(f"INSERT INTO identity.people VALUES(4); INSERT INTO identity.identity_links VALUES ('{guest[0]}',4); INSERT INTO merchants.merchants VALUES(104,4,'active')")
   sp.run([os.environ['BTHWANI_NODE'],TEST/'browser.cjs'],input=json.dumps([url,guest[2],guest[3]]),text=True,timeout=120,check=True)
   check('browser journey isolated from persistent preview',True)
  for state in ('pending','suspended'):
   sql(f"UPDATE merchants.merchants SET state='{state}' WHERE id=101")
   check(state+' blocks draft changes',save(dict(current,revision='4'))[0]==404)
   check(state+' blocks creation',create(a[1],{**draft,'requestId':'b3c106f2-09ca-4892-8949-324304dad787'})[0]==403)
   check(state+' owner excludes Store from list',get('/stores',a[1])==(200,[]))
   check(state+' owner blocks browser detail',browser_call(b1,'/stores/10')[0]==404)
   check(state+' leaves other Store available',get('/stores/20',b[1])[0]==200)
  sql("UPDATE merchants.merchants SET state='active' WHERE id=101")
  check('reactivation restores existing grant',get('/stores/10',a[1])[0]==200)
  # The focused global fixture runs the complete local appearance flow plus
  # global publication. Do not repeat its base browser flow in the core job.
  if os.environ.get('BTHWANI_BROWSER')=='1' and 'store-appearance' not in sharded_journeys:
   stage='store appearance browser journey'
   sp.run([os.environ['BTHWANI_NODE'],JOURNEYS/'store-appearance/browser.cjs','--fixture'],
          input=json.dumps([url,d[2:],op[2:]]),text=True,timeout=130,check=True)
   check('merchant appearance, operator publication and customer rendering',True)
  stage='grant revocation';sql('UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1')
  check('revoked owner cannot edit draft',save(dict(current,revision='4'))[0]==404)
  check('replay cannot restore revoked access',create(a[1])[0]==409)
  check('revocation immediate list',get('/stores',a[1])==(200,[]))
  check('revocation immediate detail',get('/stores/10',a[1])[0]==404)
  check('other person unaffected',get('/stores/20',b[1])[0]==200)
  check('browser grant revocation immediate',browser_call(b1,'/stores')==(200,[]))
  check('browser B unaffected by A revocation',browser_call(b2,'/stores/20')[0]==200)
  if os.environ.get('BTHWANI_DELIVERY_BROWSER')=='1':
   stage='browser end-to-end explicitly published branch pickup'
   pickup_name='متجر اختبار الاستلام من فرع'
   status,pickup_draft=call(url,'/stores','POST',{'requestId':'d9700000-0000-4000-8000-000000000003','name':pickup_name},token(d[1]))
   check('isolated browser pickup Store created',status==200)
   pickup_id=pickup_draft['id']
   check('isolated pickup Store submitted and published',call(url,f'/stores/{pickup_id}/draft','PUT',{'name':pickup_name,'city':'عدن','address':'شارع اختبار','categoryId':store_category_id('البقالات والسوبر ماركت'),'stage':'submitted','revision':'1'},token(d[1]))[0]==200 and call(url,f'/operator/store-submissions/{pickup_id}/decision','POST',{'decision':'publish','note':'','revision':'2'},token(op[1]))[0]==200)
   status,pickup_item=seed_legacy_item(f'/stores/{pickup_id}/items',{'requestId':'d9700000-0000-4000-8000-000000000004','title':'صنف اختبار الاستلام','unit':'حبة','priceMinor':250,'currency':'YER','stockQty':10,'available':True},token(d[1]))
   check('isolated branch pickup catalogue fixture',status==200)
   status,pickup_city=call(url,'/operator/cities','POST',{'name':'مدينة الاستلام التجريبية','countryCode':'YE'},token(op[1]))
   check('branch pickup city fixture',status==200)
   status,pickup_zone=call(url,f"/operator/cities/{pickup_city['id']}/service-areas",'POST',{'name':'حي الاستلام'},token(op[1]))
   check('branch pickup zone fixture',status==200)
   qualify_pickup(pickup_id,pickup_name,pickup_city,pickup_zone,pickup_item,d,b)
  if primary_mode=='runtime-only':
   verify_remaining()
   raise SystemExit(0)
  stage='integrated local development'
  go=pathlib.Path(os.environ['BTHWANI_GO'])
  pnpm=pathlib.Path(os.environ['BTHWANI_PNPM'])
  env={**os.environ,'PATH':str(pathlib.Path(os.environ['BTHWANI_NODE']).parent)+':'+str(go.parent)+':'+os.environ['PATH'],'GOTOOLCHAIN':'local','GOPROXY':'off','GOMODCACHE':str(pathlib.Path(os.environ['BTHWANI_CACHE'])/'gomod'),'GOCACHE':str(pathlib.Path(os.environ['BTHWANI_CACHE'])/'gobuild'),'XDG_CACHE_HOME':str(pathlib.Path(os.environ['BTHWANI_CACHE'])/'npm-cache'),'XDG_DATA_HOME':str(pathlib.Path(os.environ['BTHWANI_CACHE'])/'npm-data'),'EXPO_NO_TELEMETRY':'1','EXPO_OFFLINE':'1'}
  env.pop('CI',None)
  with tempfile.TemporaryDirectory(prefix='repro-dev-',dir=P.parent) as td:
   root=pathlib.Path(td);gw=root/'gateway'
   edit=root
   ui=edit/'apps/merchant';be=edit/'backend'
   ui.mkdir(parents=True);be.mkdir();gw.mkdir()
   for n in ('package.json','pnpm-lock.yaml','pnpm-workspace.yaml'):shutil.copy2(ROOT/n,edit/n)
   for n in ('app.json','package.json','tsconfig.json'):shutil.copy2(APP/n,ui/n)
   shutil.copytree(APP/'src',ui/'src')
   if (APP/'assets').is_dir():shutil.copytree(APP/'assets',ui/'assets')
   for folder in ('packages','apps/customer','apps/captain','apps/operator'):
    shutil.copytree(ROOT/folder,edit/folder,ignore=shutil.ignore_patterns('node_modules','.expo','dist*'))
   import struct,zlib
   (ui/'assets').mkdir(exist_ok=True)
   def pngchunk(kind,data):return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
   png=b'\x89PNG\r\n\x1a\n'+pngchunk(b'IHDR',struct.pack('>IIBBBBB',2,2,8,2,0,0,0))+pngchunk(b'IDAT',zlib.compress(b'\x00\x11\x88\x77\x11\x88\x77'*2))+pngchunk(b'IEND',b'')
   (ui/'assets/qualification.png').write_bytes(png)
   (ui/'src/lazy-probe.ts').write_text('export const text="BTHWANI_LAZY_MODULE_1701";\n')
   (ui/'src/app/qualification-detail.tsx').write_text('import {useState} from "react";\nimport {Image,Button,Text,View} from "react-native";\nexport default function Detail(){const [message,setMessage]=useState("");return <View><Image source={require("../../assets/qualification.png")} style={{width:32,height:32}}/><Button title="Load" onPress={()=>import("../lazy-probe").then(m=>setMessage(m.text))}/><Text>{message}</Text></View>}\n')

   for n in ('go.mod','go.sum','sqlc.yaml'):shutil.copy2(P/n,be/n)
   for n in ('internal','cmd','contracts','database'):shutil.copytree(P/n,be/n)
   digest=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
   lock=digest(edit/'pnpm-lock.yaml')
   result=sp.run([str(pnpm),'install','--offline','--frozen-lockfile','--ignore-scripts','--strict-peer-dependencies','--store-dir',str(pathlib.Path(os.environ['BTHWANI_CACHE'])/'pnpm-store')],cwd=edit,env={**env,'CI':'1'},capture_output=True,text=True,timeout=120)
   check('integrated offline frozen UI installation',result.returncode==0 and digest(edit/'pnpm-lock.yaml')==lock)
   def free_port():
    with socket.socket() as sock:sock.bind(('127.0.0.1',0));return sock.getsockname()[1]
   mp,ap=free_port(),free_port()
   assert len({mp,ap,bp,kp,dp})==5
   shutil.copy2(ROOT/'infra/dev/gateway/main.go',gw/'main.go')
   res=sp.run([str(go),'build','-o',str(gw/'gateway'),'main.go'],cwd=gw,env=env,capture_output=True,text=True,timeout=90)
   check('stdlib development gateway builds',res.returncode==0)
   src=be/'internal/transport/httpapi/response.go';original=src.read_text()
   needle='w.Header().Set("Cache-Control", "no-store")'
   def revision(v):return original.replace(needle,needle+'\n\tw.Header().Set("X-Probe-Revision", "'+v+'")',1)
   src.write_text(revision('initial'))
   (be/'air.toml').write_text("""root = "."
tmp_dir = "tmp"
env_files = []
[build]
cmd = "go build -mod=readonly -o ./tmp/backend ./cmd/api"
entrypoint = ["./tmp/backend"]
include_ext = ["go"]
exclude_dir = ["tmp"]
exclude_unchanged = true
delay = 200
stop_on_error = true
send_interrupt = true
kill_delay = 500
rerun = false
[misc]
clean_on_exit = true
[proxy]
enabled = false
""")
   benv={**env,'BTHWANI_API_SYNTHETIC_LOCAL':'1','BTHWANI_API_RUNTIME_DSN':f'postgres://scope_runtime:{rp}@127.0.0.1:{dp}/stores?sslmode=disable','BTHWANI_API_IDENTITY_URL':kurl,'BTHWANI_API_LISTEN':f'127.0.0.1:{ap}','BTHWANI_API_BROWSER_ORIGIN':url}
   genv={**env,'DEV_QUALIFICATION':'1','DEV_ORIGIN':url,'DEV_API':f'http://127.0.0.1:{ap}','DEV_METRO':f'http://127.0.0.1:{mp}'}
   stop_api(proc);proc=None
   children=[]
   def spawn(args,cwd,child_env,name):
    with (root/(name+'.log')).open('w') as log:child=sp.Popen([str(x) for x in args],cwd=cwd,env=child_env,stdout=log,stderr=sp.STDOUT)
    children.append((name,child));return child
   def raw(address,headers=None):
    try:
     with urllib.request.urlopen(urllib.request.Request(address,headers=headers or {}),timeout=25) as response:return response.status,response.read()
    except urllib.error.HTTPError as e:return e.code,e.read()
   expected=[{'id':20,'name':'Store B'}]
   def observed():
    try:
     with urllib.request.urlopen(urllib.request.Request(url+'/stores',headers=token(b[1])),timeout=2) as response:return response.status,response.headers.get('X-Probe-Revision'),json.loads(response.read())
    except (urllib.error.URLError,TimeoutError,ConnectionError):return None
   try:
    t0=time.monotonic()
    metro=spawn([ui/'node_modules/.bin/expo','start','--localhost','--port',str(mp),'--max-workers','4'],ui,env,'metro')
    watcher=spawn([pathlib.Path(os.environ['BTHWANI_AIR']),'-c','air.toml'],be,benv,'air')
    gateway=spawn([gw/'gateway'],gw,genv,'gateway')
    wait(lambda:observed()==(200,'initial',expected))
    check('scoped API read through stable development origin',True)
    def page():
     status,data=raw(url+'/');return data if status==200 and b'<html' in data.lower() else None
    class Scripts(html.parser.HTMLParser):
     def __init__(self):super().__init__();self.scripts=[]
     def handle_starttag(self,tag,attrs):
      if tag=='script' and dict(attrs).get('src'):self.scripts.append(dict(attrs)['src'])
    wait(page);parser=Scripts();parser.feed(page().decode())
    entry=next(x for x in parser.scripts if '.bundle' in x)
    parts=urllib.parse.urlsplit(urllib.parse.urljoin(url+'/',entry))
    lazyurl=urllib.parse.urlunsplit(parts)
    status,lazybody=raw(lazyurl)
    check('actual default lazy graph delivered via gateway',status==200 and len(lazybody)>100000 and b'BTHWANI_LAZY_MODULE_1701' not in lazybody)
    detailstatus,detailbody=raw(url+'/qualification-detail')
    check('direct detail route delivered through stable origin',detailstatus==200 and b'<html' in detailbody.lower())
    text=lazybody.decode()
    matches=re.findall(r'["\x27]([^"\x27\s]*lazy-probe[^"\x27\s]*\.bundle\?[^"\x27\s]+)["\x27]',text)
    check('lazy chunk URL derived from actual Metro entry',bool(matches))
    chunkurl=urllib.parse.urljoin(url+'/',matches[0])
    check('actual lazy chunk same origin',urllib.parse.urlsplit(chunkurl).netloc==urllib.parse.urlsplit(url).netloc)
    st,chunk=raw(chunkurl)
    check('actual lazy module content through gateway',st==200 and b'BTHWANI_LAZY_MODULE_1701' in chunk)
    assetpaths=re.findall(r'["\x27](/assets/\?[^"\x27\s]*qualification\.png)["\x27]',text)
    check('asset URL derived from actual Metro entry',bool(assetpaths))
    asseturl=urllib.parse.urljoin(url+'/',assetpaths[0])
    check('asset bytes delivered through gateway',raw(asseturl)==(200,png))
    check('unregistered asset denied',raw(url+'/assets/?unstable_path=.%2Fassets/unknown.png')[0]==404)
    check('asset duplicate parameter denied',raw(asseturl+'&unstable_path=.%2Fassets/qualification.png')[0]==404)
    check('direct source route denied',raw(url+'/src/lazy-probe.ts')[0]==404)
    check('unregistered module bundle denied',raw(url+'/src/unknown.bundle?platform=web')[0]==404)
    check('cross-origin asset rejected',raw(asseturl,{'Origin':'http://example.invalid'})[0]==403)
    started=time.monotonic()
    (ui/'src/lazy-probe.ts').write_text('export const text="BTHWANI_LAZY_MODULE_EDITED_1701";\n')
    wait(lambda:b'BTHWANI_LAZY_MODULE_EDITED_1701' in raw(chunkurl)[1])
    check('lazy module source edit delivered without Metro restart',metro.poll() is None)
    print('Lazy source edit seconds',round(time.monotonic()-started,3),flush=True)
    (ui/'src/lazy-probe.ts').write_text('export const text="BTHWANI_LAZY_MODULE_1701";\n')
    wait(lambda:b'BTHWANI_LAZY_MODULE_1701' in raw(chunkurl)[1])
    check('lazy module restored',raw(asseturl)==(200,png))
    params=dict(urllib.parse.parse_qsl(parts.query));params['lazy']='false'
    bundle=urllib.parse.urlunsplit((parts.scheme,parts.netloc,parts.path,urllib.parse.urlencode(params),''))
    status,js=raw(bundle)
    check('Metro HTML and actual JS through same origin',status==200 and len(js)>100000)
    check('browser session survives gateway switch',browser_call(b2,'/stores')==(200,expected))
    check('revoked grant survives gateway switch',get('/stores',a[1])==(200,[]))
    check('admin not routed',browser_call(outsider,'/admin/identities')[0]==404)
    check('cross-origin Metro request denied',raw(url+'/',{'Origin':'http://example.invalid'})[0]==403)
    check('cross-origin login denied',browser_call(b2,'/self-service/login','POST',{}, {'Origin':'http://example.invalid'})[0]==403)
    print('Integrated readiness seconds',round(time.monotonic()-t0,3),flush=True)
    listeners=sp.check_output(['ss','-ltn'],text=True)
    for port in (bp,ap,mp):
     addresses=[l.split()[3] for l in listeners.splitlines()[1:] if len(l.split())>3 and l.split()[3].endswith(':'+str(port))]
     check('local listener only '+str(port),bool(addresses) and all(a.startswith('127.0.0.1:') for a in addresses))
    helper=root/'hmr-client.mjs'
    helper.write_text("""const url=new URL(process.argv[2]);const hot=new URL(url);hot.protocol='ws:';hot.pathname='/hot';
const ws=new WebSocket(hot);ws.onopen=()=>{console.log('OPEN');ws.send(JSON.stringify({type:'register-entrypoints',entryPoints:[url.href]}))};
ws.onmessage=e=>{const s=String(e.data);const m=JSON.parse(s);console.log(m.type+' '+(s.includes('BTHWANI_LIVE_UI_ONE')?'ONE':'')+' '+(s.includes('BTHWANI_LIVE_UI_TWO')?'TWO':'')+' '+(s.includes('BTHWANI_SHARED_UI_EDIT_1701')?'SHARED':''))};
ws.onclose=()=>{console.log('CLOSED');process.exit(0)};ws.onerror=()=>{console.log('ERROR');process.exit(1)};setTimeout(()=>ws.close(),90000);
""")
    hmr=spawn([pathlib.Path(os.environ['BTHWANI_NODE']),helper,bundle],root,env,'hmr')
    hlog=root/'hmr.log';wait(lambda:'bundle-registered' in hlog.read_text())
    check('HMR registered through gateway',hmr.poll() is None)
    uisrc=ui/'src/features/dashboard/MerchantWorkspace.tsx';uisource=uisrc.read_text();heading='بثواني للأعمال'
    assert uisource.count(heading)==1
    t0=time.monotonic();uisrc.write_text(uisource.replace(heading,heading+' BTHWANI_LIVE_UI_ONE'))
    wait(lambda:'update ONE' in hlog.read_text())
    check('actual UI edit delivered via HMR and HTTP',b'BTHWANI_LIVE_UI_ONE' in raw(bundle)[1])
    print('UI edit seconds',round(time.monotonic()-t0,3),flush=True)
    # Edit the real shared component owner, rather than a copied app-local module.
    sharedsrc=edit/'packages/ui-expo/src/features/enrollment/EnrollmentPanel.tsx'
    sharedsource=sharedsrc.read_text()
    sharedneedle='طلب الانضمام قيد المراجعة.'
    assert sharedsource.count(sharedneedle)==1
    assert b'BTHWANI_SHARED_UI_EDIT_1701' not in raw(bundle)[1]
    t0=time.monotonic()
    sharedsrc.write_text(sharedsource.replace(sharedneedle,sharedneedle+' BTHWANI_SHARED_UI_EDIT_1701'))
    wait(lambda:any(line.startswith('update ') and 'SHARED' in line.split() for line in hlog.read_text().splitlines()))
    check('shared workspace source edit reaches Merchant through the existing HMR connection',
          b'BTHWANI_SHARED_UI_EDIT_1701' in raw(bundle)[1] and metro.poll() is None and hmr.poll() is None and hlog.read_text().count('OPEN')==1)
    print('Shared UI edit seconds',round(time.monotonic()-t0,3),flush=True)
    # Reading the HTTP bundle can advance Metro's graph before HMR consumes
    # the edit. Observe restoration on the same connection first.
    before_restore=len(hlog.read_text())
    sharedsrc.write_text(sharedsource)
    wait(lambda:any(line.startswith('update ') and 'SHARED' not in line
                    for line in hlog.read_text()[before_restore:].splitlines()))
    check('shared restoration reaches HMR and HTTP without graph errors',
          'error ' not in hlog.read_text() and b'BTHWANI_SHARED_UI_EDIT_1701' not in raw(bundle)[1])
    check('shared workspace source restoration keeps API and preview ready',observed()==(200,'initial',expected) and metro.poll() is None)
    # Vite must invalidate workspace modules outside the Operator app root.
    vp=free_port()
    operator=edit/'apps/operator'
    vite=spawn([operator/'node_modules/.bin/vite','--host','127.0.0.1','--port',str(vp),'--strictPort'],operator,env,'vite')
    vite_url=f'http://127.0.0.1:{vp}'
    wait(lambda:'Local:' in (root/'vite.log').read_text())
    api_index=edit/'packages/api-client/src/index.ts'
    index_source=api_index.read_text()
    index_url=vite_url+'/@fs'+str(api_index)
    check('Operator serves current shared client exports',b'formatMoney' in raw(index_url)[1])
    try:
     api_index.write_text(index_source+'\nexport const viteWatchProbe = "BTHWANI_VITE_WATCH_PROBE";\n')
     wait(lambda:b'BTHWANI_VITE_WATCH_PROBE' in raw(index_url)[1])
     check('Operator invalidates edited workspace source without restart',vite.poll() is None)
    finally:
     api_index.write_text(index_source)
    wait(lambda:b'BTHWANI_VITE_WATCH_PROBE' not in raw(index_url)[1])
    check('Operator receives restored workspace source',vite.poll() is None)
    t0=time.monotonic();src.write_text(revision('edited'))
    wait(lambda:observed()==(200,'edited',expected))
    check('Go reload without gateway/Metro restart',all(p.poll() is None for p in (hmr,metro,gateway)))
    print('Go edit seconds',round(time.monotonic()-t0,3),flush=True)
    check('browser session survives Go reload',browser_call(b2,'/stores')==(200,expected))
    t0=time.monotonic();src.write_text(revision('edited')+'\nthis_is_not_valid_go\n')
    wait(lambda:'syntax error' in (root/'air.log').read_text(errors='replace') and raw(url+'/stores',token(b[1]))[0]==503)
    check('failed Go build safely stops API but Metro stays live',raw(bundle)[0]==200 and hmr.poll() is None)
    print('Go safe failure seconds',round(time.monotonic()-t0,3),flush=True)
    t0=time.monotonic();uisrc.write_text(uisource.replace(heading,heading+' BTHWANI_LIVE_UI_TWO'))
    wait(lambda:any(line.startswith('update ') and 'TWO' in line.split()
                    for line in hlog.read_text().splitlines()))
    check('same HMR connection delivers edit during Go failure',b'BTHWANI_LIVE_UI_TWO' in raw(bundle)[1] and hlog.read_text().count('OPEN')==1 and 'CLOSED' not in hlog.read_text())
    print('UI edit during backend failure seconds',round(time.monotonic()-t0,3),flush=True)
    t0=time.monotonic();src.write_text(revision('corrected'))
    wait(lambda:observed()==(200,'corrected',expected))
    check('Go correction recovers without restarting UI',all(p.poll() is None for p in (hmr,metro,gateway)))
    print('Go correction seconds',round(time.monotonic()-t0,3),flush=True)
    check('session and revocation survive recovery',browser_call(b2,'/stores')==(200,expected) and get('/stores',a[1])==(200,[]))
    t0=time.monotonic();uisrc.write_text(uisource+'\nconst = ;\n')
    wait(lambda:raw(bundle)[0]==500)
    check('UI syntax failure leaves API working',observed()==(200,'corrected',expected))
    uisrc.write_text(uisource);wait(lambda:raw(bundle)[0]==200 and b'BTHWANI_LIVE_UI_TWO' not in raw(bundle)[1])
    check('UI correction keeps API and identity working',observed()==(200,'corrected',expected) and browser_call(b2,'/stores')==(200,expected))
    print('UI failure and correction seconds',round(time.monotonic()-t0,3),flush=True)
    check('original backend UI and lock unchanged',original==(P/'internal/transport/httpapi/response.go').read_text() and uisource==(APP/'src/features/dashboard/MerchantWorkspace.tsx').read_text() and sharedsource==(ROOT/'packages/ui-expo/src/features/enrollment/EnrollmentPanel.tsx').read_text() and lock==digest(ROOT/'pnpm-lock.yaml'))
   except Exception:
    for n in ('metro','air','gateway','hmr'):
     p=root/(n+'.log')
     if p.exists():print(n+' diagnostic',re.sub(r'[0-9a-f]{24,}','[redacted]',p.read_text(errors='replace')[-1200:]),flush=True)
    raise
   finally:
    for n,c in reversed(children):
     if c.poll() is None:
      c.send_signal(signal.SIGINT if n=='air' else signal.SIGTERM)
      try:c.wait(timeout=15)
      except sp.TimeoutExpired:c.kill();c.wait(timeout=5)
   def api_stopped():
    with socket.socket() as probe:
     probe.settimeout(1)
     return probe.connect_ex(('127.0.0.1',ap))!=0
   wait(api_stopped)
   check('integrated processes stopped',all(c.poll() is not None for _,c in children) and api_stopped())
   proc=sp.Popen([str(P/'bthwani-api')],stdout=sp.PIPE,stderr=sp.DEVNULL,text=True,env={**os.environ,'BTHWANI_API_SYNTHETIC_LOCAL':'1','BTHWANI_API_RUNTIME_DSN':f'postgres://scope_runtime:{rp}@127.0.0.1:{dp}/stores?sslmode=disable','BTHWANI_API_IDENTITY_URL':kurl,'BTHWANI_API_LISTEN':f'127.0.0.1:{bp}','BTHWANI_API_BROWSER_ORIGIN':'','BTHWANI_API_WEB_ROOT':str(APP/'dist')})
   wait(lambda:get('/stores')[0]==401)
   check('original backend resumed with same data',get('/stores',b[1])==(200,expected))
  verify_remaining()
finally:
 try:
  if recovery_gateway: stop_api(recovery_gateway)
  for ui in recovery_ui:
   ui.shutdown()
   ui.server_close()
  if proc:stop_api(proc)
 finally:
   volumes=set()
   for name in reversed(owned):
    mounts=json.loads(docker('inspect','--format','{{json .Mounts}}',name))
    volumes.update(m['Name'] for m in mounts if m['Type']=='volume')
    docker('rm','-f','-v',name)
   for volume in volumes:
    result=sp.run(['docker','volume','inspect',volume],capture_output=True,text=True,timeout=10)
    assert result.returncode!=0 and 'no such volume' in result.stderr.lower()
   print('Owned anonymous volumes removed',len(volumes),flush=True)
   if network: docker('network','rm',net)
   assert not docker('ps','-a','--filter','name='+tag,'--format','{{.Names}}')
   assert not docker('network','ls','--filter','name='+tag,'--format','{{.Name}}')
   if provider_build: provider_build.cleanup()
   print('CLEANUP verified',flush=True)
