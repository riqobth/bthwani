"""Isolated HTTP qualification for synthetic Captain Cash Out."""
import concurrent.futures
import json
import os
import pathlib
import subprocess
import threading
import time
import uuid

from postman_evidence import run_collection


def qualify_captain_payouts(url, origins, merchant, customer, operator, store, zone, item,
                           call, get, sql, check, token, register, credit_fixture, seed_item,
                           provider_url, provider_admin, restart_provider=None, upgrade=None):
    uid = lambda: str(uuid.uuid4())
    # Preserve an actual outstanding Merchant payout across the 214→215 migration.
    merchant_wallet='23900000-0000-4000-8000-000000000010'
    sql(f"INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) "
        f"VALUES ('synthetic-a','{merchant_wallet}',1,101); "
        "INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) "
        f"VALUES (101,1,'synthetic-a',0,'{merchant_wallet}')")
    sql("""DO $$ DECLARE a bigint; clearing bigint; e bigint; BEGIN
      a:=finance.ensure_account('merchant',101,'available','YER');
      clearing:=finance.ensure_account('platform',0,'clearing','YER');
      e:=finance.next_entry('fixture_merchant_funding_239','topup',101,'YER',500);
      INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(e,clearing,-500),(e,a,500);
      UPDATE finance.accounts SET balance_minor=balance_minor-500 WHERE id=clearing;
      UPDATE finance.accounts SET balance_minor=balance_minor+500 WHERE id=a;
    END $$;""")
    sql("INSERT INTO finance.synthetic_payout_reviewers(person_id) VALUES (3)")
    merchant_command={'requestId':uid(),'provider':'synthetic-a','currency':'YER','amountMinor':100,'bindingVersion':0}
    st, merchant_receipt=call(url,'/merchant/payouts','POST',merchant_command,token(merchant[1]))
    check('Merchant payout reserved before shared ledger upgrade',st==200 and merchant_receipt['status']=='pending')
    historical={**merchant_command,'requestId':uid(),'amountMinor':50}
    status,_=call(url,'/merchant/payouts','POST',historical,token(merchant[1]))
    hr=historical['requestId']
    check('Historical Merchant payout approved and dispatched',status==200 and
          call(url,'/operator/payouts/'+hr+'/review','POST',{'decision':'approve','reason':'تمت المراجعة'},token(operator[1]))[1]['status']=='approved' and
          call(url,'/operator/payouts/'+hr+'/reconcile','POST',None,token(operator[1]))[1]['status']=='approved')
    admin={'Authorization':'Bearer '+provider_admin}
    historical_evidence={'provider':'synthetic-a','reference':hr,'walletReference':merchant_wallet,
        'ownerSubject':merchant[0],'amountMinor':50,'currency':'YER','status':'confirmed'}
    check('Historical Merchant payout settled before migration',
          call(provider_url,'/admin/payouts','POST',historical_evidence,admin)[0]==200 and
          call(url,'/operator/payouts/'+hr+'/reconcile','POST',None,token(operator[1]))[1]['status']=='confirmed')
    historical_receipt=get('/merchant/payouts/'+hr,merchant[1])
    if upgrade:
        started,stop=threading.Event(),threading.Event()
        def read_during_upgrade():
            results=[]
            while not stop.is_set():
                results.append(get('/merchant/payouts/'+hr,merchant[1]))
                started.set()
                time.sleep(.02)
            return results
        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            reader=pool.submit(read_during_upgrade)
            if not started.wait(10): raise RuntimeError('Merchant read did not start')
            try: upgrade()
            finally: stop.set()
            reads=reader.result()
        check('Merchant reads remain stable during shared ledger migration',
              bool(reads) and all(r==historical_receipt for r in reads))
    check('Historical Merchant settlement survives migration',
          get('/merchant/payouts/'+hr,merchant[1])==historical_receipt and
          call(url,'/operator/payouts/'+hr+'/reconcile','POST',None,token(operator[1]))==historical_receipt)
    check('Merchant payout survives shared ledger migration',
          get('/merchant/payouts/'+merchant_command['requestId'],merchant[1])==(200,merchant_receipt))
    captain = register(4)
    other = register(5)
    sql(f"INSERT INTO identity.people VALUES (4),(5); INSERT INTO identity.identity_links VALUES "
        f"('{captain[0]}',4),('{other[0]}',5); "
        "INSERT INTO operators.operators(id,person_id,state) VALUES (4,4,'active'); "
        "INSERT INTO finance.synthetic_payout_reviewers(person_id) VALUES (4); "
        "INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (3); "
        "INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (3)")
    check('Captains admitted',
          all(call(url, '/operator/captains/'+str(person), 'PUT', {'active': True}, token(operator[1]))[0] == 200
              for person in (4, 5)) and
          call(url, '/captain/availability', 'PUT', {'revision':'1','minutes':60}, token(captain[1]))[0] == 200)
    wallet = '23900000-0000-4000-8000-000000000001'
    sql(f"INSERT INTO finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id) VALUES "
        f"('synthetic-a','{wallet}',4),('synthetic-a','23900000-0000-4000-8000-000000000002',5); "
        "INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES "
        f"(4,'synthetic-a',0,'{wallet}'),(5,'synthetic-a',0,'23900000-0000-4000-8000-000000000002')")
    # Seed only the funded COD source. Confirmed earnings come from the actual delivery.
    sql("""DO $$ DECLARE a bigint; clearing bigint; e bigint; BEGIN
      a:=finance.ensure_account('captain',4,'available','YER');
      clearing:=finance.ensure_account('platform',0,'clearing','YER');
      e:=finance.next_entry('fixture_captain_funding_239','topup',4,'YER',250);
      INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(e,clearing,-250),(e,a,250);
      UPDATE finance.accounts SET balance_minor=balance_minor-250 WHERE id=clearing;
      UPDATE finance.accounts SET balance_minor=balance_minor+250 WHERE id=a;
    END $$;""")
    sql(f"""INSERT INTO finance.store_agreement_versions
      (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
      VALUES ('a2390000-0000-4000-8000-000000000001',{store},'YER',400,'order_total','platform','cash',
        'truncate_minor',tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
      INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
        VALUES ('a2390000-0000-4000-8000-000000000001',1,gen_random_uuid());
      INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
        VALUES ('a2390000-0000-4000-8000-000000000001',1,3,gen_random_uuid());
      INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
        SELECT id,store_id,currency,effective,3,gen_random_uuid() FROM finance.store_agreement_versions
        WHERE id='a2390000-0000-4000-8000-000000000001';""")
    status, policy = call(url, '/operator/captain-pay-policies', 'POST',
        {'requestId':uid(),'currency':'YER','amountMinor':300}, token(operator[1]))
    check('Captain pay policy approved', status == 200)
    def cash_order():
        body = {'requestId':uid(),'storeId':store,'handoverMethod':'delivery','deliverySource':'bthwani',
                'paymentMode':'cash','riskConfirmed':True,
                'deliveryDestination':{'serviceAreaId':zone['id'],'address':'شارع الاختبار','recipientName':'اختبار'},
                'items':[{'itemId':item['id'],'quantity':1,'expected':{
                    'title':item['title'],'unit':item['unit'],'priceMinor':250,'currency':'YER'}}]}
        status, order = call(url, '/orders', 'POST', body, token(customer[1]))
        check(f'cash order created ({status})', status == 200)
        oid = order['id']
        def step(action, revision):
            return call(url,f'/stores/{store}/orders/{oid}/transition','POST',
                        {'action':action,'revision':str(revision)},token(merchant[1]))[0]
        def delivery(who, action, revision, **extra):
            return call(url,f'/orders/{oid}/delivery','POST',
                        {'action':action,'revision':str(revision),**extra},token(who[1]))[0]
        check('cash order offered',step('accept',1)==step('mark_ready',2)==delivery(customer,'request',3)==200)
        return oid, step, delivery
    oid, step, delivery = cash_order()
    check('cash order assigned and picked up',delivery(captain,'claim',4)==step('authorize',5)==delivery(captain,'pickup',6)==200)
    proof = get('/orders/deliveries',captain[1])[1][0]['handoffCode']
    check('cash delivery received',delivery(customer,'receive',7,handoffCode=proof)==200)
    collect_id=uid()
    collect=lambda:call(url,f'/captain/deliveries/{oid}/cod-collect','POST',{'requestId':collect_id},token(captain[1]))
    check('cash collection credits confirmed pay once',collect()[0]==200 and collect()[0]==200 and
          get('/captain/earnings',captain[1])[1]['balances'][0]['confirmedMinor']==300)
    check('Merchant review releases migrated escrow',
          call(url,'/operator/payouts/'+merchant_command['requestId']+'/review','POST',
               {'decision':'reject','reason':'تمت مراجعة السحب'},token(operator[1]))[1]['status']=='rejected' and
          sql("SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=101 AND account_kind='available' AND currency='YER'")=='450')
    base='/captain/payouts'
    op='/operator/captain-payouts'
    def command(amount=100, version=0):
        return {'requestId':uid(),'provider':'synthetic-a','currency':'YER','amountMinor':amount,'bindingVersion':version}
    def request(body,who=captain):
        return call(url,base,'POST',body,token(who[1]))
    def review(rid,decision,who=operator):
        return call(url,op+'/'+rid+'/review','POST',{'decision':decision,'reason':'تمت مراجعة السحب'},token(who[1]))
    def reconcile(rid,who=operator):
        return call(url,op+'/'+rid+'/reconcile','POST',None,token(who[1]))
    def balance(kind):
        return int(sql("SELECT coalesce((SELECT balance_minor FROM finance.accounts WHERE owner_type='captain' "
            f"AND owner_id=4 AND account_kind='{kind}' AND currency='YER'),0)"))
    check('destination and role permissions',
          get('/captain/payout-destinations',captain[1])==(200,[{'provider':'synthetic-a','walletReference':wallet,'bindingVersion':0}]) and
          get(base,customer[1])[0] in (403,404) and get(op,captain[1])[0]==200 and
          get(op,customer[1])[0]==403 and call(url,base)[0]==401)
    check('request identity cannot cross payout roles',
          request(merchant_command)[0] in (403,409))
    check('funded balance cannot be paid out',request(command(301))[0]==409 and balance('earned')==300)
    # Race a COD offer against a payout for the same earned rights.
    race_oid, _, race_delivery=cash_order()
    race=command(200)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        claim=pool.submit(race_delivery,captain,'claim',4)
        payout=pool.submit(request,race)
        claim_status, payout_result=claim.result(),payout.result()
    check('COD claim and payout cannot spend the same earnings',
          (claim_status==200 and payout_result[0]==409) or
          (payout_result[0]==200 and claim_status in (404,409)))
    if claim_status==200:
        check('decline releases COD reservation',race_delivery(captain,'decline',5)==200)
    else:
        check('rejection restores payout reservation',review(race['requestId'],'reject')[0]==200)
    # An exact request may be canceled before a delayed submission arrives.
    canceled=command(1)
    cancel=lambda rid:call(url,base+'/'+rid+'/cancel','POST',None,token(captain[1]))
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        result=list(pool.map(lambda fn:fn(),[lambda:cancel(canceled['requestId']),lambda:request(canceled)]))
    check('cancel and submit serialize without double reservation',result[0][0]==200 and
          ((result[0][1]['cancelled'] and result[1][0]==409) or
           (not result[0][1]['cancelled'] and result[1][0]==200)))
    if result[1][0]==200:
        check('release raced request',review(canceled['requestId'],'reject')[0]==200)
    check('canceled request cannot arrive later',cancel(canceled['requestId'])[0]==200 and
          (result[1][0]==200 or request(canceled)[0]==409))
    # Browser covers committed and delayed response recovery and Finance dispatch.
    node=os.environ['BTHWANI_NODE']
    script=pathlib.Path(os.environ['BTHWANI_WORKTREE'])/'tests/journeys/support/captain-payout-browser.cjs'
    subprocess.run([node,script],input=json.dumps([origins['captain'],origins['operator'],captain[2:],
        operator[2:],captain[0],provider_url,provider_admin,wallet]),text=True,timeout=180,check=True)
    confirmed_id=sql("SELECT request_id FROM finance.synthetic_captain_payouts WHERE person_id=4 AND amount=100")
    check('browser success settled exactly once',bool(confirmed_id) and balance('earned')==200 and balance('payout_escrow')==0 and
          sql(f"SELECT count(*) FROM finance.synthetic_payout_results WHERE request_id='{confirmed_id}' AND status='confirmed'")=='1')
    failure=command(80)
    status, receipt=request(failure)
    check('request replay and conflicting intent',status==200 and request(failure)==(200,receipt) and
          request({**failure,'amountMinor':81})[0]==409 and balance('earned')==120 and balance('payout_escrow')==80)
    rid=failure['requestId']
    check('foreign and self review denied',get(base+'/'+rid,other[1])[0]==404 and
          review(rid,'approve',captain)[0]==403 and review(rid,'approve',customer)[0]==403 and
          reconcile(rid)[0]==409)
    check('approval replays and rejects conflicting decision',review(rid,'approve')[1]['status']=='approved' and
          review(rid,'approve')[1]['status']=='approved' and review(rid,'reject')[0]==409)
    check('pending provider retains escrow',reconcile(rid)[1]['status']=='approved' and balance('payout_escrow')==80)
    # Replace the wallet through its ownership authority after capture.
    replacement='23900000-0000-4000-8000-000000000003'
    change_id=uid()
    status,_=call(url,'/captain/wallet-changes','POST',{'requestId':change_id,'provider':'synthetic-a',
                  'walletReference':replacement},token(captain[1]))
    import datetime
    proof={'requestId':change_id,'provider':'synthetic-a','walletReference':replacement,'ownerSubject':captain[0],
      'proofId':uid(),'status':'verified','expiresAt':(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(minutes=5)).isoformat().replace('+00:00','Z')}
    admin={'Authorization':'Bearer '+provider_admin}
    check('wallet replacement verified',status==200 and call(provider_url,'/admin/ownership','POST',proof,admin)[0]==200 and
          call(url,'/operator/captain-wallet-changes/'+change_id+'/review','POST',
               {'decision':'approve','reason':'تم التحقق'},token(operator[1]))[0]==200)
    check('stale wallet version rejected',request(command(1,0))[0]==409)
    if restart_provider:
        restart_provider()
    evidence={'provider':'synthetic-a','reference':rid,'walletReference':wallet,'ownerSubject':captain[0],
              'amountMinor':80,'currency':'YER','status':'failed'}
    check('provider failure releases captured original wallet once',
          call(provider_url,'/admin/payouts','POST',evidence,admin)[0]==200 and
          reconcile(rid)[1]['status']=='failed' and reconcile(rid)[1]['status']=='failed' and
          balance('earned')==200 and balance('payout_escrow')==0)
    # A suspended beneficiary cannot request, while an approved obligation remains reconcilable.
    obligation=command(40,1)
    check('new wallet payout approved',request(obligation)[0]==200 and
          review(obligation['requestId'],'approve')[1]['status']=='approved')
    check('Captain suspended',call(url,'/operator/captains/4','PUT',{'active':False},token(operator[1]))[0]==200 and
          request(command(1,1))[0] in (403,404))
    obligation_id=obligation['requestId']
    check('approved obligation remains available to Finance after suspension',reconcile(obligation_id)[1]['status']=='approved')
    evidence.update(reference=obligation_id,walletReference=replacement,amountMinor=40,status='confirmed')
    check('suspended beneficiary obligation settles once',call(provider_url,'/admin/payouts','POST',evidence,admin)[0]==200 and
          reconcile(obligation_id)[1]['status']=='confirmed' and reconcile(obligation_id)[1]['status']=='confirmed' and
          balance('earned')==160 and balance('payout_escrow')==0)
    check('all journal postings balanced',sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0) x")=='0')
    # A separate currency and Captain isolate the combined-account integer boundary.
    sql("""DO $$ DECLARE a bigint; earned bigint; clearing bigint; e bigint; BEGIN
      a:=finance.ensure_account('captain',5,'available','USD');
      earned:=finance.ensure_account('captain',5,'earned','USD');
      clearing:=finance.ensure_account('platform',0,'clearing','USD');
      e:=finance.next_entry('fixture_boundary_239','topup',5,'USD',9007199254740991);
      INSERT INTO finance.postings(entry_id,account_id,amount_minor)
        VALUES(e,clearing,-9007199254740991),(e,a,9007199254740891),(e,earned,100);
      UPDATE finance.accounts SET balance_minor=-9007199254740991 WHERE id=clearing;
      UPDATE finance.accounts SET balance_minor=9007199254740891 WHERE id=a;
      UPDATE finance.accounts SET balance_minor=100 WHERE id=earned;
    END $$;""")
    boundary={**command(100),'currency':'USD'}
    check('boundary payout reserves earned funds',request(boundary,other)[0]==200)
    def credit_above_boundary():
        sql("""DO $$ DECLARE a bigint; clearing bigint; e bigint; BEGIN
          BEGIN
            a:=finance.ensure_account('captain',5,'earned','USD');
            clearing:=finance.ensure_account('platform',0,'clearing','USD');
            e:=finance.next_entry('fixture_overflow_239','topup',5,'USD',1);
            INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(e,clearing,-1),(e,a,1);
            UPDATE finance.accounts SET balance_minor=balance_minor-1 WHERE id=clearing;
            UPDATE finance.accounts SET balance_minor=balance_minor+1 WHERE id=a;
            RAISE EXCEPTION 'unexpected accepted credit';
          EXCEPTION WHEN numeric_value_out_of_range THEN NULL;
          END;
        END $$;""")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        credit=pool.submit(credit_above_boundary)
        release=pool.submit(review,boundary['requestId'],'reject')
        credit.result()
        released=release.result()
    check('combined limit preserves release and rejects concurrent excess credit',
          released[0]==200 and released[1]['status']=='rejected' and
          sql("SELECT balance_minor FROM finance.captain_coverage_totals WHERE captain_id=5 AND currency='USD'")=='9007199254740991' and
          sql("SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='fixture_overflow_239'")=='0')
    check('Captain reactivated for private receipt readback',call(url,'/operator/captains/4','PUT',{'active':True},token(operator[1]))[0]==200 and get(base+'/'+confirmed_id,captain[1])[1]['status']=='confirmed')
    if os.environ.get('BTHWANI_POSTMAN'):
        root=pathlib.Path(os.environ['BTHWANI_WORKTREE'])
        run_collection(pathlib.Path(os.environ['BTHWANI_POSTMAN']).resolve(),
          root/'tests/journeys/contract/captain-payout',root/'backend/contracts/http/openapi.json',
          {'baseUrl':url,'tokenCaptain':captain[1],'tokenOperator':operator[1],
           'tokenCustomer':customer[1],'tokenOther':other[1],'requestId':confirmed_id},check)
