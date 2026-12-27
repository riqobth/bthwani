"""Verify retirement without requiring resolution of disposable commitments."""


def verify(sql, migrate, version, check):
    sql("""INSERT INTO identity.people(id) VALUES (19999811),(19999812);
        INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ('19999811-0000-4000-8000-000000000001',19999811),
        ('19999812-0000-4000-8000-000000000001',19999812);
        INSERT INTO operators.operators(id,person_id,state) VALUES (19999812,19999812,'active');
        DO $$
        DECLARE customer uuid:='19999811-0000-4000-8000-000000000001';
          operator uuid:='19999812-0000-4000-8000-000000000001';
          r jsonb; target bigint; revision bigint; iteration integer;
        BEGIN
          PERFORM logistics.save_service_policy(operator,'retirement_test',0,'Synthetic',
            true,false,ARRAY[]::text[],'Synthetic quote','Synthetic cancellation');
          FOR iteration IN 1..2 LOOP
          r:=logistics.create_service_request(customer,gen_random_uuid(),'retirement_test',1,
            'Synthetic request',NULL,NULL,NULL,NULL,NULL,NULL);
          target:=(r->>'id')::bigint; revision:=(r->>'revision')::bigint;
          r:=logistics.quote_service_request(operator,target,revision,gen_random_uuid(),
            100,'YER','Synthetic scope',clock_timestamp()+interval '1 hour');
          revision:=(r->>'revision')::bigint;
          r:=logistics.accept_service_quote(customer,target,revision);
          IF iteration=2 THEN
            PERFORM logistics.record_service_execution(operator,target,(r->>'revision')::bigint,gen_random_uuid(),'start');
          END IF;
          END LOOP;
        END $$;""")
    check("synthetic accepted and in-progress requests exist before retirement",
          sql("SELECT string_agg(status, ',' ORDER BY status) FROM logistics.service_requests "
              "WHERE customer_person_id=19999811") == "accepted,in_progress")
    result = migrate(317)
    check("retirement proceeds with synthetic accepted and in-progress requests",
          result[0] == 0 and version() == "317")
    check("retirement revokes the workflow without affecting parcel approval",
          sql("SELECT NOT has_function_privilege('scope_runtime','logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision)','EXECUTE') "
              "AND NOT has_function_privilege('scope_runtime','logistics.record_service_execution(uuid,bigint,bigint,uuid,text)','EXECUTE') "
              "AND has_function_privilege('scope_runtime','logistics.approve_customer_parcel_quote(uuid,bigint,bigint)','EXECUTE')") == "t")

def main():
    """Run the focused migration check against an isolated PostgreSQL instance."""
    import os
    from pathlib import Path
    import secrets
    import shutil
    import subprocess
    import tempfile
    import time

    root = Path(__file__).resolve().parents[2]
    image = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
    name = "bthwani-retirement-" + secrets.token_hex(6)
    password = secrets.token_hex(24)
    owned = False

    def run(*args, **kwargs):
        result = subprocess.run(args, capture_output=True, text=True, timeout=180, **kwargs)
        if result.returncode:
            raise RuntimeError(f"{args[0]} failed: {result.stderr[-2500:]}")
        return result.stdout.strip()

    def sql(statement):
        return run("docker", "exec", name, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                   "-U", "postgres", "-d", "stores", "-c", statement)

    def check(label, condition):
        if not condition:
            raise AssertionError(label)
        print("PASS", label, flush=True)

    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    with tempfile.TemporaryDirectory(prefix="bthwani-retirement-") as temporary:
        binary = str(Path(temporary) / "locked-migrate")
        run(go, "build", "-mod=readonly", "-o", binary, ".", cwd=root / "tools/locked-migrate",
            env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"})
        try:
            run("docker", "run", "--pull=never", "-d", "--name", name, "--tmpfs",
                "/var/lib/postgresql:rw,size=512m", "-p", "127.0.0.1::5432",
                "-e", "POSTGRES_PASSWORD=" + password, "-e", "POSTGRES_DB=stores", image)
            owned = True
            deadline = time.monotonic() + 60
            while subprocess.run(["docker", "exec", name, "pg_isready", "-h", "127.0.0.1",
                                  "-U", "postgres", "-d", "stores"], capture_output=True).returncode:
                if time.monotonic() >= deadline:
                    raise RuntimeError("PostgreSQL did not start")
                time.sleep(0.2)
            port = run("docker", "port", name, "5432/tcp").split(":")[-1]
            sql("CREATE ROLE scope_runtime LOGIN")
            env = {**os.environ, "BTHWANI_MIGRATION_DSN":
                   f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"}

            def migrate(target):
                return subprocess.run([binary, str(root / "backend/database/migrations"), "up", str(target)],
                                      env=env, capture_output=True, text=True, timeout=100).returncode

            def version():
                return sql("SELECT max(version_id) FROM public.goose_db_version WHERE is_applied")

            check("baseline migration succeeds", migrate(316) == 0 and version() == "316")
            def migrate_retirement(target):
                result = subprocess.run([binary, str(root / "backend/database/migrations"), "up", str(target)],
                                        env=env, capture_output=True, text=True, timeout=100)
                if result.returncode:
                    print(result.stderr[-2500:], flush=True)
                return (result.returncode,)
            verify(sql, migrate_retirement, version, check)
            latest = max(int(p.name.split("_", 1)[0]) for p in (root / "backend/database/migrations").glob("*.sql"))
            check("remaining migrations apply after retirement",
                  migrate_retirement(latest)[0] == 0 and version() == str(latest))
        finally:
            if owned:
                subprocess.run(["docker", "rm", "-fv", name], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, timeout=30)


if __name__ == "__main__":
    main()
