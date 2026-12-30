#!/usr/bin/env python3
"""Run isolated PostgreSQL loyalty races. Requires local postgres:18.7 Docker image."""
from pathlib import Path
from queue import Empty, Queue
from threading import Thread
import json
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]

class Session:
    def __init__(self, name, container, database):
        self.name = name
        self.lines = Queue()
        self.process = subprocess.Popen(
            ["docker", "exec", "-i", "-e", f"PGAPPNAME={name}", container,
             "psql", "-X", "-qAt", "-U", "postgres", "-d", database, "-v", "ON_ERROR_STOP=1"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, bufsize=1)
        def read():
            for line in self.process.stdout:
                self.lines.put(line.rstrip("\n"))
            self.lines.put(None)
        self.reader = Thread(target=read, daemon=True)
        self.reader.start()
        try:
            self.execute("SET statement_timeout='12s'; SET lock_timeout='10s';")
        except BaseException:
            self.close()
            raise

    def send(self, query):
        marker = "done_" + uuid.uuid4().hex
        self.process.stdin.write(query + "\n\\echo " + marker + "\n")
        self.process.stdin.flush()
        return marker

    def receive(self, marker):
        deadline = time.monotonic() + 14
        lines = []
        while time.monotonic() < deadline:
            try:
                line = self.lines.get(timeout=max(0.01, deadline-time.monotonic()))
            except Empty:
                break
            if line is None:
                raise RuntimeError(f"{self.name} exited: {lines}")
            if line == marker:
                return "\n".join(lines)
            lines.append(line)
        raise TimeoutError(f"{self.name} did not finish: {lines}")

    def execute(self, query):
        return self.receive(self.send(query))

    def close(self):
        if self.process.poll() is None:
            self.process.stdin.close()
            try:
                self.process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.process.kill()


def blocked(sql, waiter, blocker):
    deadline = time.monotonic() + 6
    while time.monotonic() < deadline:
        value = sql(f"""SELECT EXISTS (
          SELECT FROM pg_stat_activity w JOIN pg_stat_activity b
           ON b.pid=ANY(pg_blocking_pids(w.pid))
          WHERE w.application_name='{waiter}' AND b.application_name='{blocker}'
            AND w.wait_event_type='Lock');""")
        if value == "t":
            return
        time.sleep(.03)
    raise TimeoutError(f"{waiter} never blocked on {blocker}")


def check(condition, description):
    if not condition:
        raise AssertionError(description)


def verify(database_sql, container, database):
    sql = lambda query: database_sql(query, database)
    sessions = []
    try:
        fixture = (ROOT / "backend/internal/modules/promotions/testdata/loyalty_earning_verify.sql").read_text().split("DO $$", 1)[0]
        sql(fixture + """
          SET LOCAL session_replication_role=replica;
          UPDATE commerce.orders SET status='ready' WHERE id=900101;
          SET LOCAL session_replication_role=origin;
          INSERT INTO identity.identity_links(provider_subject,person_id)
            VALUES('00000000-0000-4000-8000-000000000103',900103);
          INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(900103,900104);
          COMMIT;""")
        sql("UPDATE commerce.orders SET status='completed' WHERE id=900101;")
        for name in ("a", "b", "c"):
            sessions.append(Session("loyalty_race_"+name, container, database))
        a, b, c = sessions
        # Hold the completion transaction after it has frozen the program.
        a.execute("BEGIN; UPDATE commerce.orders SET status='completed' WHERE id=900103;")
        update = b.send("""SELECT promotions.write_loyalty_program(
          '00000000-0000-4000-8000-000000000103',gen_random_uuid(),'store',900104,1,
          false,'USD',9,100,ARRAY[900104]::bigint[],'store');""")
        blocked(sql,b.name,a.name)
        a.execute("COMMIT;")
        check(json.loads(b.receive(update))["revision"] == 2, "program update failed")
        check(sql("SELECT count(*) FROM promotions.completed_loyalty_terms WHERE order_id=900103;")=="1",
              "completion did not freeze terms")
        check(sql("SELECT count(*) FROM promotions.completed_loyalty_earnings WHERE order_id=900103;")=="0",
              "unsettled order earned")
        # A and B race the same real settlement; B must wait for A's order lock.
        settle = """SELECT finance.settle_completed_order(
          '00000000-0000-4000-8000-000000000101',900104,900103,1250);"""
        first = a.execute("BEGIN; " + settle)
        second = b.send(settle)
        blocked(sql,b.name,a.name)
        a.execute("COMMIT;")
        check(first == b.receive(second) and int(first)>0, "settlement replay mismatch")
        check(sql("""SELECT count(*) FROM promotions.loyalty_entries
          WHERE order_id=900103 AND entry_kind='earn' AND points_delta=8;""")=="1",
              "duplicate or changed frozen award")
        check(sql("""SELECT count(*) FROM promotions.completed_loyalty_terms t
          JOIN promotions.loyalty_program_revisions p ON p.id=t.candidate_revision_ids[1]
          WHERE t.order_id=900103 AND p.revision=1;""")=="1", "frozen program changed")
        # Spend all but one point while a real partial refund tries to reverse four.
        subject = "00000000-0000-4000-8000-000000000101"
        version = sql("SELECT finance.return_evidence_version(finance.return_evidence_snapshot(900101,900101));")
        check(json.loads(sql(f"SELECT finance.attest_return_coupon_evidence('{subject}',900101,900101,'{version}',false);"))["state"]=="recorded",
              "attestation failed")
        version = sql(f"SELECT finance.read_partial_inspected_wallet_refund('{subject}',900101,900101)->>'evidenceVersion';")
        check(len(version)==64, "refund evidence unavailable")
        balance = int(sql("SELECT points_balance FROM promotions.loyalty_accounts WHERE program_scope='store' AND store_id=900104 AND person_id=900102;"))
        check(balance==16, "unexpected initial points")
        a.execute(f"""BEGIN; SELECT promotions.apply_loyalty_redemption(gen_random_uuid(),
          'store',900104,900102,{balance-1},'store',NULL);""")
        key = str(uuid.uuid4())
        refund = f"""SELECT finance.refund_partial_inspected_wallet_order(
          '{subject}',900101,900101,'{key}','{version}','partial_return_verified');"""
        first = b.send(refund)
        blocked(sql,b.name,a.name)
        second = c.send(refund)
        blocked(sql,c.name,b.name)
        a.execute("COMMIT;")
        one, two = b.receive(first), c.receive(second)
        check(json.loads(one)==json.loads(two), "refund replay mismatch")
        check(sql("""SELECT count(*) FROM promotions.loyalty_refund_adjustments
          WHERE order_id=900101 AND requested_points=4 AND deducted_points=1
            AND shortfall_points=3 AND outcome='shortfall_review';""")=="1", "shortfall not recorded once")
        check(sql("""SELECT points_balance FROM promotions.loyalty_accounts
          WHERE program_scope='store' AND store_id=900104 AND person_id=900102;""")=="0",
              "negative or unexpected final balance")
        check(sql("""SELECT count(*) FROM promotions.loyalty_entries
          WHERE order_id=900101 AND entry_kind='reverse';""")=="1", "duplicate reversal")
        check(sql("SELECT count(*) FROM promotions.loyalty_review_queue WHERE order_id=900101 AND reason='shortfall_review';")=="1",
              "missing review")
        print("PASS shared program lock, frozen terms, concurrent settlement replay, concurrent spend/refund/replay, nonnegative balance and review")
    finally:
        for session in sessions:
            session.close()
