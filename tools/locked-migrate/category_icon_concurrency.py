"""Exercise concurrent icon uploads through the runtime SQL role."""


def verify(sql, writer, finish, wait, sleeping, check, operator):
    image = "decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP4z8AARCDwn+E/iAMAL+IF+0BO6YQAAAAASUVORK5CYII=','base64')"
    def command(label):
        return f"SELECT content.save_category_icon('{operator}',{image},'{label}','test rights');"
    first=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+command("first")+" SELECT pg_sleep(2); COMMIT;")
    wait(lambda:sleeping()=="1")
    second=writer("SET ROLE scope_runtime; "+command("different"))
    wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
                    "AND wait_event_type='Lock' AND query LIKE '%save_category_icon%'")=="1")
    a,b=finish(first),finish(second)
    check("Concurrent conflicting icon uploads serialize",a[0]==b[0]==0 and b[1].strip()=="409")
    result=sql(command("first"))
    check("Icon upload replay returns the original immutable asset",result.startswith("{") and
          '"label": "first"' in result and sql("SELECT count(*) FROM content.category_icons")=="1")
