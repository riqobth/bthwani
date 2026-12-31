import { useEffect, useRef, useState } from "react";
import { Alert, Button, Descriptions, Radio, Space, Table, Typography } from "antd";
import { ServiceError, type Session, type SystemReport, type SystemRow, type SystemWindow, type productClient } from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const date = new Intl.DateTimeFormat("ar-YE", { dateStyle: "short", timeStyle: "medium" });
const milliseconds = (value: number | null) => value === null ? "غير متاح" : `≤ ${value} مللي ثانية`;
const outcomes: Record<string,string> = {success:"نجاح",error:"خطأ",timeout:"انتهاء المهلة",cancelled:"إلغاء"};
const jobs: Record<string,string> = {offer_alerts:"تنبيهات العروض",store_marketing:"تسويق المتاجر",
 order_attention:"متابعة الطلبات",provider_reconciliation:"مطابقة المزود",webhook_delivery:"تسليم Webhook"};
const families: Record<string,string> = {commerce:"الطلبات",finance:"المالية",catalog:"الكتالوج والمتاجر",
 transport:"النقل والتوصيل",identity:"الهوية",other:"أخرى"};

export function SystemObservabilityPanel({client,session,active,onUnauthorized,onForbidden}: Props) {
  const [minutes,setMinutes] = useState<SystemWindow>(1);
  const [result,setResult] = useState<{session:Session; minutes:SystemWindow; data:SystemReport} | null>(null);
  const report = result?.session===session && result.minutes===minutes ? result.data : null;
  const [state,setState] = useState<"loading"|"ready"|"denied"|"error">("loading");
  const [selected,setSelected] = useState<SystemRow | null>(null);
  const refresh = useRef<(() => void) | null>(null);
  const request = useRef(0);
  const {handle} = useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);

  useEffect(() => {
    if (!active) return;
    let live = true;
    let pending = false;
    let denied = false;
    const load = async () => {
      if (!live || pending || document.hidden) return;
      pending = true;
      const id = ++request.current;
      try {
        const data = await client.operatorSystemReport(session,minutes);
        if (live && id===request.current) { setResult({session,minutes,data}); setState("ready"); }
      } catch (error) {
        if (!live || id!==request.current) return;
        setResult(null);
        setSelected(null);
        denied = error instanceof ServiceError && error.status===403;
        setState(denied ? "denied" : "error");
        handle(error);
      } finally { pending = false; }
    };
    setResult(null);
    setSelected(null);
    setState("loading");
    refresh.current = () => { denied=false; void load(); };
    void load();
    const timer = window.setInterval(() => { if (!denied) void load(); }, 30000);
    const visibility = () => { if (!document.hidden && !denied) void load(); };
    document.addEventListener("visibilitychange",visibility);
    return () => { live=false; refresh.current=null; request.current++; window.clearInterval(timer); document.removeEventListener("visibilitychange",visibility); };
  },[active,client,session,minutes,handle]);

  if (!active) return null;
  const seconds = report ? Math.max(0,(Date.parse(report.to)-Date.parse(report.from))/1000) : 0;
  return <Space orientation="vertical" size="middle" style={{width:"100%"}}>
    <Space wrap>
      <Radio.Group aria-label="فترة القياس" value={minutes} onChange={e=>setMinutes(e.target.value as SystemWindow)}
        options={[{label:"دقيقة",value:1},{label:"5 دقائق",value:5},{label:"15 دقيقة",value:15}]} />
      <Button onClick={()=>refresh.current?.()}>تحديث القياسات</Button>
    </Space>
    {state==="loading" && <Alert type="info" showIcon title="جارٍ تحميل القياسات" />}
    {state==="denied" && <Alert type="warning" showIcon title="لا تملك صلاحية مراقبة النظام" />}
    {state==="error" && <Alert type="error" showIcon title="تعذر تحميل القياسات" description="أعد المحاولة باستخدام زر تحديث القياسات." />}
    {report && <>
      {report.stale && <Alert type="warning" showIcon title="القياسات قديمة أو تعذر جمعها مؤخرًا" />}
      {report.partial && <Alert type="info" showIcon title="الفترة غير مكتملة" description="تتجمع القياسات تدريجيًا بعد تشغيل الخادم أو عند فقد بعض العينات." />}
      {report.truncated && <Alert type="info" showIcon title="القوائم تعرض أعلى 100 مجموعة" />}
      <Typography.Text type="secondary">من {date.format(new Date(report.from))} إلى {date.format(new Date(report.to))}</Typography.Text>
      <Descriptions bordered size="small" column={{xs:1,sm:2,lg:3}}>
        <Descriptions.Item label="الطلبات">{report.requests}</Descriptions.Item>
        <Descriptions.Item label="أخطاء الخادم">{report.errors}</Descriptions.Item>
        <Descriptions.Item label="طلبات في الثانية">{seconds>0 ? (report.requests/seconds).toFixed(2) : "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="نسبة أخطاء الخادم">{report.requests>0 ? (100*report.errors/report.requests).toFixed(2)+"٪" : "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="اتصالات مستخدمة">{report.pool.used ?? "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="اتصالات خاملة">{report.pool.idle ?? "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="حد الاتصالات">{report.pool.limit ?? "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="مرات انتظار اتصال">{report.poolWaitCount ?? "غير متاح"}</Descriptions.Item>
        <Descriptions.Item label="إجمالي انتظار الاتصالات">{report.poolWaitMillis===null ? "غير متاح" : report.poolWaitMillis.toFixed(2)+" مللي ثانية"}</Descriptions.Item>
        <Descriptions.Item label="انتظارات ألغيت">{report.poolCancelled ?? "غير متاح"}</Descriptions.Item>
      </Descriptions>
      <Typography.Title level={3}>مسارات API</Typography.Title>
      <Table<SystemRow> size="small" pagination={false} dataSource={report.http} rowKey={r=>`${r.method} ${r.route} ${r.status}`}
        locale={{emptyText:"لا توجد طلبات مسجلة في هذه الفترة"}} scroll={{x:580}} columns={[
          {title:"المسار",render:(_,r)=><Typography.Text dir="ltr">{r.method} {r.route}</Typography.Text>},
          {title:"الحالة",dataIndex:"status"},{title:"العدد",dataIndex:"count"},
          {title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
          {title:"التفاصيل",render:(_,r)=><Button size="small" onClick={()=>setSelected(r)}>عرض</Button>},
        ]}/>
      {selected && <Alert type="info" showIcon title="تفاصيل المسار المحدد" description={
        <Space orientation="vertical" style={{width:"100%"}}><Space wrap><Typography.Text dir="ltr">{selected.method} {selected.route}</Typography.Text>
          <span>الحالة {selected.status}</span><span>{selected.count} طلب</span>
          <span>{milliseconds(selected.p95Millis)}</span><Button size="small" onClick={()=>setSelected(null)}>إغلاق التفاصيل</Button></Space>
          <Typography.Text>عينات الطلبات التي تشمل هذا المسار</Typography.Text>
          {report.traces.filter(t=>t.route===selected.route && t.method===selected.method && t.status===selected.status).length===0
            ? <Typography.Text type="secondary">لا توجد عينة محفوظة لهذا المسار في الفترة.</Typography.Text>
            : <Table size="small" pagination={false} scroll={{x:500}}
              rowKey={t=>t.at+":"+t.millis}
              dataSource={report.traces.filter(t=>t.route===selected.route && t.method===selected.method && t.status===selected.status)}
              columns={[
                {title:"الوقت",render:(_,t)=>date.format(new Date(t.at))},
                {title:"زمن الطلب",render:(_,t)=>t.millis.toFixed(2)+" مللي ثانية"},
                {title:"استعلامات",dataIndex:"queries"},
                {title:"إجمالي زمن الاستعلامات",render:(_,t)=>t.queryMillis.toFixed(2)+" مللي ثانية"},
                {title:"أخطاء الاستعلامات",dataIndex:"queryErrors"},
              ]}/>}
        </Space>
      }/>}
      <Typography.Text type="secondary">تُحفظ عينات من {(report.traceSampleRate*100).toFixed(0)}٪ من الطلبات. العينات المحذوفة منذ التشغيل {report.traceDropped}.</Typography.Text>
      <Typography.Title level={3}>عمليات قاعدة البيانات والمهام</Typography.Title>
      <Typography.Text type="secondary">تجمع هذه القياسات أزمنة الاستعلامات حسب النتيجة والمهمة عند توفرها. لا تثبت سبب بطء طلب بعينه.</Typography.Text>
      <Typography.Title level={3}>إحصاءات PostgreSQL</Typography.Title>
      {report.postgresState==="unavailable" && <Alert type="warning" showIcon title="إحصاءات PostgreSQL غير متاحة" />}
      {report.postgresState==="partial" && <Alert type="info" showIcon title="فترة إحصاءات PostgreSQL غير مكتملة"
        description="قد تكون الإحصاءات أعيد ضبطها أو حُذفت سجلات منها أو تعذر جمع بعض العينات." />}
      {report.postgresState==="available" && <Table size="small" pagination={false} dataSource={report.statements}
        rowKey="family" locale={{emptyText:"لا توجد استعلامات مسجلة في هذه الفترة"}} scroll={{x:420}} columns={[
          {title:"مجموعة الاستعلامات",render:(_,r)=>families[r.family] ?? "أخرى"},
          {title:"العدد",dataIndex:"calls"},{title:"إجمالي الزمن",render:(_,r)=>r.millis.toFixed(2)+" مللي ثانية"},
        ]}/>}
      <Typography.Text type="secondary">الانتظارات النشطة عند آخر عينة</Typography.Text>
      {report.postgresState==="unavailable" ? null : <Table size="small" pagination={false}
        dataSource={report.databaseWaits} rowKey="category" locale={{emptyText:"لا توجد انتظارات نشطة في آخر عينة"}}
        columns={[{title:"نوع الانتظار",dataIndex:"category"},{title:"الاتصالات",dataIndex:"connections"}]}/>}
      <Table<SystemRow> size="small" pagination={false} dataSource={report.queries} rowKey={r=>`${r.job}:${r.outcome}`}
        locale={{emptyText:"لا توجد عمليات مسجلة في هذه الفترة"}} scroll={{x:450}} columns={[
          {title:"المهمة",render:(_,r)=>jobs[r.job] ?? "طلبات أو أعمال أخرى"},
          {title:"النتيجة",render:(_,r)=>outcomes[r.outcome] ?? "غير متاح"},
          {title:"العدد",dataIndex:"count"},{title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
        ]}/>
    </>}
  </Space>;
}
