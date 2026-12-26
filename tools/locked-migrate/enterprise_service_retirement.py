"""Check retirement against outstanding and preserved synthetic commitments."""


def verify(sql, migrate, version, check):
    sql("""INSERT INTO identity.people(id) VALUES (19999811),(19999812);
        INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ('19999811-0000-4000-8000-000000000001',19999811),
        ('19999812-0000-4000-8000-000000000001',19999812);
        INSERT INTO operators.operators(id,person_id,state) VALUES (19999812,19999812,'active');
        DO $$
        DECLARE customer uuid:='19999811-0000-4000-8000-000000000001';
          operator uuid:='19999812-0000-4000-8000-000000000001';
          r jsonb; target bigint; revision bigint;
        BEGIN
          PERFORM logistics.save_service_policy(operator,'retirement_test',0,'Synthetic',
            true,false,ARRAY[]::text[],'Synthetic quote','Synthetic cancellation');
          r:=logistics.create_service_request(customer,gen_random_uuid(),'retirement_test',1,
            'Synthetic request',NULL,NULL,NULL,NULL,NULL,NULL);
          target:=(r->>'id')::bigint; revision:=(r->>'revision')::bigint;
          r:=logistics.quote_service_request(operator,target,revision,gen_random_uuid(),
            100,'YER','Synthetic scope',clock_timestamp()+interval '1 hour');
          revision:=(r->>'revision')::bigint;
          PERFORM logistics.accept_service_quote(customer,target,revision);
        END $$;""")
    result = migrate(317)
    check("retirement refuses outstanding accepted commitments",
          result[0] != 0 and "Resolve outstanding accepted enterprise service commitments" in result[2]
          and version() == "316")
    check("failed retirement preserves access and commitment",
          sql("SELECT has_function_privilege('scope_runtime','logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision)','EXECUTE') "
              "AND (SELECT count(*) FROM logistics.service_requests WHERE status='accepted' AND customer_person_id=19999811)=1") == "t")
    sql("""DO $$
        DECLARE operator uuid:='19999812-0000-4000-8000-000000000001';
          target bigint; revision bigint;
        BEGIN
          SELECT id,r.revision INTO target,revision FROM logistics.service_requests r
            WHERE customer_person_id=19999811;
          PERFORM logistics.record_service_execution(operator,target,revision,gen_random_uuid(),'start');
          PERFORM logistics.record_service_execution(operator,target,revision+1,gen_random_uuid(),'complete');
        END $$;""")
    result = migrate(317)
    check("retirement succeeds after synthetic commitment completes",
          result[0] == 0 and version() == "317")
    check("retirement retains completed commitment and execution evidence",
          sql("SELECT count(*) FROM logistics.service_requests r JOIN logistics.service_execution_events e "
              "ON e.request_id=r.id WHERE r.customer_person_id=19999811 AND r.status='completed'") == "2")
