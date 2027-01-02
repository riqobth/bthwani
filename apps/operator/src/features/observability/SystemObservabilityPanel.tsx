import { useEffect, useRef, useState, type CSSProperties } from "react";
import { Alert, Button, Radio, Table, Typography, theme } from "antd";
import { ServiceError, type Session, type SystemReport, type SystemRow, type SystemWindow, type productClient } from "@bthwani/api-client";
import { useOperatorScopedAccess } from "../session/useOperatorScopedAccess";
import { LinePlot, Sparkline, formatNumber, formatTime, type PlotPoint } from "./SystemCharts";

type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  active: boolean;
  onUnauthorized: () => void;
  onForbidden: () => void;
};

const date = new Intl.DateTimeFormat("ar-YE", { dateStyle: "short", timeStyle: "medium", numberingSystem: "latn" });
const milliseconds = (n: number | null) => n === null ? "غير متاح" : `≤ ${formatNumber(n)} مللي ثانية`;
const outcomes: Record<string,string> = {success:"نجاح",error:"خطأ",timeout:"انتهاء المهلة",cancelled:"إلغاء"};
const jobs: Record<string,string> = {offer_alerts:"تنبيهات العروض",store_marketing:"تسويق المتاجر",
  order_attention:"متابعة الطلبات",provider_reconciliation:"مطابقة المزود",webhook_delivery:"تسليم Webhook"};
const dependencies: Record<string,string> = {identity:"الهوية",payments:"مزود الدفع",webhook:"تسليم Webhook"};
const families: Record<string,string> = {commerce:"الطلبات",finance:"المالية",catalog:"الكتالوج والمتاجر",
  transport:"النقل والتوصيل",identity:"الهوية",other:"أخرى"};

// Display guides for the local dashboard. They do not trigger alerts or change policy.
const errorGuide = 1;
const latencyGuide = 500;
type Selection = {method:string; route:string; status?:number};
type StatusFilter = "all" | "ok" | "client" | "server";
type Detail = "timeline" | "routes" | "database" | "dependencies";

function Icon({name}:{name:"requests"|"errors"|"latency"|"database"}) {
  const paths = {
    requests:<><path d="M3 7h13m-4-4 4 4-4 4M21 17H8m4-4-4 4 4 4"/></>,
    errors:<><path d="M10.3 4.5 2.8 18a2 2 0 0 0 1.7 3h15a2 2 0 0 0 1.7-3L13.7 4.5a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4m0 4h.01"/></>,
    latency:<><circle cx="12" cy="13" r="8"/><path d="M12 9v4l3 2M9 2h6"/></>,
    database:<><ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v7c0 4 16 4 16 0V5M4 12v6c0 4 16 4 16 0v-6"/></>,
  };
  return <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8"
    strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">{paths[name]}</svg>;
}

function Panel({title,subtitle,children,extra}:{title:string;subtitle?:string;children:React.ReactNode;extra?:React.ReactNode}) {
  return <section className="system-panel">
    <div className="system-panel-heading"><div><h2>{title}</h2>{subtitle && <p>{subtitle}</p>}</div>{extra}</div>
    {children}
  </section>;
}

function Metric({label,value,unit,icon,points,color,warning,onClick}:{label:string;value:string;unit?:string;
  icon:"requests"|"errors"|"latency"|"database";points:(number|null)[];color:string;warning?:string;onClick:()=>void}) {
  return <button type="button" className="system-metric" onClick={onClick} aria-label={`${label}، ${value}، عرض البيانات`}>
    <span className="system-metric-top"><span>{label}</span><span className="system-metric-icon" style={{color}}><Icon name={icon}/></span></span>
    <span className="system-metric-value"><bdi>{value}</bdi>{unit && <small>{unit}</small>}</span>
    <span className="system-metric-bottom"><span className={warning ? "system-warning" : "system-muted"}>{warning ?? "خلال الفترة"}</span>
      <Sparkline points={points} color={color}/></span>
  </button>;
}

const matches = (status:number, filter:StatusFilter) => filter==="all" ||
  (filter==="ok" && status<400) || (filter==="client" && status>=400 && status<500) || (filter==="server" && status>=500);

export function SystemObservabilityPanel({client,session,active,onUnauthorized,onForbidden}:Props) {
  const [minutes,setMinutes] = useState<SystemWindow>(1440);
  const [result,setResult] = useState<{session:Session; minutes:SystemWindow; data:SystemReport} | null>(null);
  const report = result?.session===session && result.minutes===minutes ? result.data : null;
  const [state,setState] = useState<"loading"|"ready"|"denied"|"error">("loading");
  const [selected,setSelected] = useState<Selection | null>(null);
  const [filter,setFilter] = useState<StatusFilter>("all");
  const [comparison,setComparison] = useState<"latency"|"errors">("latency");
  const [open,setOpen] = useState({timeline:false,database:false,dependencies:false});
  const refresh = useRef<(() => void) | null>(null);
  const request = useRef(0);
  const timelineRef = useRef<HTMLDetailsElement>(null);
  const databaseRef = useRef<HTMLDetailsElement>(null);
  const dependencyRef = useRef<HTMLDetailsElement>(null);
  const routesRef = useRef<HTMLElement>(null);
  const detailRef = useRef<HTMLElement>(null);
  const {handle} = useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
  const {token} = theme.useToken();
  const colors = {primary:"var(--operator-accent)",error:token.colorError,success:token.colorSuccess,warning:token.colorWarning,info:token.colorInfo};
  const style = {"--system-error":colors.error,"--system-success":colors.success,"--system-warning":colors.warning,
    "--system-info":colors.info} as CSSProperties;

  useEffect(() => {
    if (!active) return;
    let live = true, pending = false, denied = false;
    const load = async () => {
      if (!live || pending || document.hidden) return;
      pending = true;
      const id = ++request.current;
      try {
        const data = await client.operatorSystemReport(session,minutes);
        if (live && id===request.current) { setResult({session,minutes,data}); setState("ready"); }
      } catch (error) {
        if (!live || id!==request.current) return;
        setResult(null); setSelected(null);
        denied = error instanceof ServiceError && error.status===403;
        setState(denied ? "denied" : "error");
        handle(error);
      } finally { pending = false; }
    };
    setResult(null); setSelected(null); setFilter("all"); setState("loading");
    refresh.current = () => { denied=false; void load(); };
    void load();
    const timer = window.setInterval(() => { if (!denied) void load(); }, 30000);
    const visibility = () => { if (!document.hidden && !denied) void load(); };
    document.addEventListener("visibilitychange",visibility);
    return () => { live=false; refresh.current=null; request.current++; window.clearInterval(timer); document.removeEventListener("visibilitychange",visibility); };
  },[active,client,session,minutes,handle]);

  function show(section:Detail) {
    if (section !== "routes") setOpen(previous=>({...previous,[section]:true}));
    if (section === "routes") setFilter("all");
    requestAnimationFrame(()=>{
      const el = section==="timeline" ? timelineRef.current : section==="database" ? databaseRef.current : section==="dependencies" ? dependencyRef.current : routesRef.current;
      el?.scrollIntoView({block:"start",behavior:"instant"});
      if (el instanceof HTMLDetailsElement) el.querySelector("summary")?.focus({preventScroll:true});
      else el?.focus({preventScroll:true});
    });
  }
  function selectRoute(route:Selection) {
    setSelected(route);
    requestAnimationFrame(()=>{ detailRef.current?.scrollIntoView({block:"nearest",behavior:"instant"}); detailRef.current?.focus({preventScroll:true}); });
  }
  function selectFilter(next:StatusFilter) {
    setFilter(next); setSelected(null);
    requestAnimationFrame(()=>{routesRef.current?.scrollIntoView({block:"start",behavior:"instant"});routesRef.current?.focus({preventScroll:true});});
  }

  if (!active) return null;
  const seconds = report ? Math.max(0,(Date.parse(report.to)-Date.parse(report.from))/1000) : 0;
  const errorRate = report?.requests ? report.errors/report.requests*100 : null;
  const points = report?.timeline ?? [];
  const rate = (n:number, from:string, to:string) => n / ((Date.parse(to)-Date.parse(from))/1000);
  const plot = (values:(p:typeof points[number])=>(number|null)[]):PlotPoint[] =>
    points.map(p=>({at:p.to,values:values(p),partial:p.partial}));
  const requestPlot = plot(p=>[rate(p.requests,p.from,p.to),rate(p.errors,p.from,p.to)]);
  const errorRatePlot = plot(p=>[p.requests ? p.errors/p.requests*100 : null]);
  const latencyPlot = plot(p=>[p.p95Millis]);
  const dbPlot = plot(p=>[rate(p.queries,p.from,p.to),rate(p.jobQueries,p.from,p.to)]);
  const jobPlot = plot(p=>[rate(p.jobs,p.from,p.to),rate(p.jobErrors,p.from,p.to)]);
  const queuePlot = plot(p=>[p.webhookQueueAvailable ? p.webhookOldestDueSeconds : null]);
  const dependencyPlot = plot(p=>[rate(p.dependencies,p.from,p.to),rate(p.dependencyErrors,p.from,p.to)]);
  const spark = (data:PlotPoint[],index:number) => data.map(p=>p.partial ? null : p.values[index] ?? null);
  const sortedRoutes = [...(report?.routes ?? [])].filter(r=>comparison!=="errors" || r.errors>0).sort((a,b)=>{
    if (comparison==="errors") return b.errors/b.count-a.errors/a.count || b.count-a.count;
    if (a.p95Millis===null || b.p95Millis===null) return a.p95Millis===b.p95Millis ? b.count-a.count : a.p95Millis===null ? -1 : 1;
    return b.p95Millis-a.p95Millis || b.count-a.count;
  }).slice(0,6);
  const statusGroups = report ? [
    {key:"ok" as const,label:"دون أخطاء 4xx أو 5xx",count:report.requests-report.clientErrors-report.errors,color:colors.success},
    {key:"client" as const,label:"أخطاء العميل 4xx",count:report.clientErrors,color:colors.warning},
    {key:"server" as const,label:"أخطاء الخادم 5xx",count:report.errors,color:colors.error},
  ] : [];
  let offset = 0;
  const routeRows = (report?.http ?? []).filter(row=>matches(row.status,filter));
  const traces = (report?.traces ?? []).filter(t=>selected && t.route===selected.route && t.method===selected.method &&
    (selected.status===undefined || t.status===selected.status));

  return <div className="system-dashboard" style={style} dir="rtl">
    <div className="system-toolbar">
      <div className="system-toolbar-info"><span className={`system-live-dot ${!report || report.stale ? "is-inactive" : ""}`}/> <strong>قياسات النظام المحلية</strong>
        {report && <span className="system-muted">آخر عينة <bdi>{date.format(new Date(report.to))}</bdi></span>}
        {report?.partial && <span className="system-partial" title="تتجمع العينات بعد تشغيل الخادم وقد تظهر فجوات عند تعذر جمعها">الفترة غير مكتملة</span>}</div>
      <div className="system-toolbar-actions">
        <Radio.Group aria-label="فترة القياس" value={minutes} onChange={e=>setMinutes(e.target.value as SystemWindow)}
          options={[{label:"دقيقة",value:1},{label:"5 دقائق",value:5},{label:"15 دقيقة",value:15},{label:"24 ساعة",value:1440}]} />
        <Button onClick={()=>refresh.current?.()}>تحديث القياسات</Button>
      </div>
    </div>
    {state==="loading" && <Alert type="info" showIcon title="جارٍ تحميل القياسات" />}
    {state==="denied" && <Alert type="warning" showIcon title="لا تملك صلاحية مراقبة النظام" />}
    {state==="error" && <Alert type="error" showIcon title="تعذر تحميل القياسات" description="أعد المحاولة باستخدام زر تحديث القياسات." />}
    {report && <>
      {report.stale && <Alert type="warning" showIcon title="القياسات قديمة أو تعذر جمعها مؤخرًا" />}
      <div className="system-metrics">
        <Metric label="الطلبات" value={formatNumber(report.requests)} icon="requests" color={colors.primary}
          points={spark(requestPlot,0)} onClick={()=>show("timeline")}/>
        <Metric label="نسبة أخطاء الخادم" value={errorRate===null ? "غير متاح" : `${formatNumber(errorRate)}٪`} icon="errors" color={colors.error}
          points={spark(errorRatePlot,0)} warning={errorRate!==null && errorRate>=errorGuide ? "تجاوز الحد الإرشادي 1٪" : undefined} onClick={()=>show("timeline")}/>
        <Metric label="زمن الاستجابة P95" value={report.p95Millis===null ? "غير متاح" : `≤ ${formatNumber(report.p95Millis)}`}
          unit={report.p95Millis===null ? undefined : "مللي ثانية"} icon="latency" color={colors.info}
          points={spark(latencyPlot,0)} warning={report.p95Millis!==null && report.p95Millis>latencyGuide ? "تجاوز الحد الإرشادي 500 مللي ثانية" : undefined} onClick={()=>show("timeline")}/>
        <Metric label="استعلامات قاعدة البيانات" value={formatNumber(points.reduce((sum,p)=>sum+(p.partial ? 0 : p.queries),0))}
          icon="database" color={colors.success} points={spark(dbPlot,0)} onClick={()=>show("database")}/>
      </div>
      <Panel title="حركة الطلبات والأخطاء" subtitle="معدل الطلبات وأخطاء الخادم في الثانية، حسب وقت العينة">
        <LinePlot area points={requestPlot} series={[{name:"الطلبات / ثانية",color:colors.primary},{name:"أخطاء الخادم / ثانية",color:colors.error,dashed:true,axis:"right"}]}
          unit="المحوران مستقلان للطلبات والأخطاء" label="مخطط زمني لمعدل الطلبات وأخطاء الخادم" onDetails={()=>show("timeline")}/>
      </Panel>
      <div className="system-two-columns">
        <Panel title="مقارنة المسارات" subtitle="أعلى المسارات ضمن الفترة"
          extra={<Radio.Group size="small" aria-label="مقياس مقارنة المسارات" value={comparison}
            onChange={e=>setComparison(e.target.value)} options={[{label:"الزمن",value:"latency"},{label:"الأخطاء",value:"errors"}]}/>}>
          <div className="system-bars">
            {sortedRoutes.length===0 && <p className="system-muted">{comparison==="errors" ? "لا توجد أخطاء خادم مسجلة في المسارات المعروضة." : "لا توجد مسارات مسجلة في الفترة."}</p>}
            {sortedRoutes.map((r,i)=>{
              const value = comparison==="latency" ? r.p95Millis : r.errors/r.count*100;
              const max = Math.max(1,...sortedRoutes.map(x=>comparison==="latency" ? x.p95Millis ?? 0 : x.errors/x.count*100));
              const exceeds = value!==null && (comparison==="latency" ? value>latencyGuide : value>=errorGuide);
              return <button type="button" className="system-bar-row" key={r.method+r.route} onClick={()=>selectRoute(r)}>
                <span className="system-bar-label"><bdi>{r.method} {r.route}</bdi><strong className={exceeds ? "system-warning" : ""}>
                  {value===null ? "غير متاح" : comparison==="latency" ? `≤ ${formatNumber(value)} مللي ثانية` : `${formatNumber(value)}٪`}</strong></span>
                <span className="system-bar-track"><span style={{width:`${value===null ? 0 : value/max*100}%`,
                  background:exceeds ? colors.warning : colors.primary}}/></span>
                <span className="system-sr-only">المسار {i+1}، عرض التفاصيل</span>
              </button>;
            })}
          </div>
        </Panel>
        <Panel title="توزيع حالات الاستجابة" subtitle="اختر حالة لعرض مساراتها">
          <div className="system-distribution">
            <div className="system-donut">
              <svg viewBox="0 0 120 120" aria-hidden="true">
                <circle cx="60" cy="60" r="46" fill="none" stroke="var(--operator-border)" strokeWidth="13"/>
                {statusGroups.map(group=>{
                  const length = report.requests ? group.count/report.requests*289.0265 : 0;
                  const start = offset; offset+=length;
                  return length>0 && <circle key={group.key} cx="60" cy="60" r="46" fill="none" stroke={group.color} strokeWidth="13"
                    strokeDasharray={`${length} ${289.0265-length}`} strokeDashoffset={-start} transform="rotate(-90 60 60)"/>;
                })}
              </svg>
              <div><strong>{formatNumber(report.requests)}</strong><span>طلب</span></div>
            </div>
            <div className="system-status-list">{statusGroups.map(group=><button type="button" key={group.key} onClick={()=>selectFilter(group.key)}>
              <i style={{background:group.color}}/><span>{group.label}</span><strong>{report.requests ? `${formatNumber(group.count/report.requests*100)}٪` : "—"}</strong>
            </button>)}</div>
          </div>
        </Panel>
      </div>
      <div className="system-two-columns">
        <Panel title="زمن الاستجابة" subtitle="الحد الأعلى لفئة P95، والحد الإرشادي 500 مللي ثانية">
          <LinePlot guide={latencyGuide} points={latencyPlot} series={[{name:"زمن P95",color:colors.info}]} unit="الزمن بالمللي ثانية"
            label="مخطط زمني لزمن استجابة الطلبات P95" onDetails={()=>show("timeline")}/>
        </Panel>
        <Panel title="قاعدة البيانات والمهام" subtitle="معدل الاستعلامات، بما فيها استعلامات المهام">
          <LinePlot points={dbPlot} series={[{name:"الاستعلامات / ثانية",color:colors.success},{name:"استعلامات المهام / ثانية",color:colors.info,dashed:true}]}
            unit="المعدل في الثانية" label="مخطط زمني لاستعلامات قاعدة البيانات والمهام" onDetails={()=>show("database")}/>
        </Panel>
      </div>
      <div className="system-two-columns">
      <Panel title="تنفيذ المهام الخلفية" subtitle="محاولات التنفيذ المكتملة في الثانية. تسليم Webhook يُقاس على مستوى الدفعة، وتُستثنى دورات الانتظار الفارغة.">
        <LinePlot points={jobPlot} series={[{name:"محاولات التنفيذ / ثانية",color:colors.info},{name:"المحاولات غير الناجحة / ثانية",color:colors.error,dashed:true}]}
          unit="المعدل في الثانية" label="مخطط زمني لتنفيذ المهام وأخطائها" onDetails={()=>show("database")}/>
      </Panel>
      <Panel title="الخدمات المرتبطة" subtitle="الطلبات الصادرة حتى وصول رؤوس الاستجابة. تشمل الأخطاء حالات HTTP من 400 فما فوق.">
        <LinePlot points={dependencyPlot} series={[{name:"الاتصالات / ثانية",color:colors.primary},{name:"الاتصالات غير الناجحة / ثانية",color:colors.error,dashed:true}]}
          unit="المعدل في الثانية" label="مخطط زمني لاتصالات الخدمات المرتبطة" onDetails={()=>show("dependencies")}/>
      </Panel>
      </div>
      <Panel title="انتظار تسليم Webhook" subtitle="عمر أقدم محاولة مستحقة وغير محجوزة عند وقت العينة. لا يشمل المحاولات المجدولة للمستقبل.">
        <Typography.Text strong role="status">{report.webhookQueue === null ? "القياس غير متاح" :
          report.webhookQueue.oldestDueSeconds === null ? "لا توجد محاولات مستحقة الآن" :
          `أقدم انتظار حالي ${formatNumber(report.webhookQueue.oldestDueSeconds)} ثانية`}</Typography.Text>
        <LinePlot points={queuePlot} series={[{name:"أقدم انتظار مستحق",color:colors.info}]}
          unit="الانتظار بالثواني" label="مخطط زمني لانتظار تسليم Webhook" onDetails={()=>show("timeline")}/>
      </Panel>
      <details className="system-details" ref={timelineRef} open={open.timeline}
        onToggle={e=>{const value=e.currentTarget.open;setOpen(p=>p.timeline===value ? p : {...p,timeline:value});}}>
        <summary>بيانات العينات الزمنية</summary>
        {/* biome-ignore lint/a11y/noNoninteractiveTabindex: Keyboard users need to scroll this wide data table. */}
        <section className="system-scroll-table" aria-label="جدول العينات الزمنية" tabIndex={0}>
        <Table size="small" pagination={false} dataSource={points} rowKey="to"
          locale={{emptyText:"لا توجد عينات بعد"}} columns={[
            {title:"وقت العينة",render:(_,p)=>formatTime(p.to)},
            {title:"الطلبات",dataIndex:"requests"},{title:"أخطاء الخادم",dataIndex:"errors"},
            {title:"زمن P95",render:(_,p)=>milliseconds(p.p95Millis)},
            {title:"الاستعلامات",dataIndex:"queries"},{title:"استعلامات المهام",dataIndex:"jobQueries"},
            {title:"أخطاء الاستعلامات",dataIndex:"queryErrors"},{title:"زمن الاستعلام P95",render:(_,p)=>milliseconds(p.queryP95Millis)},
            {title:"محاولات المهام",dataIndex:"jobs"},{title:"أخطاء المهام",dataIndex:"jobErrors"},
            {title:"زمن المهام P95",render:(_,p)=>milliseconds(p.jobP95Millis)},
            {title:"أقدم انتظار Webhook",render:(_,p)=>!p.webhookQueueAvailable ? "غير متاح" :
              p.webhookOldestDueSeconds===null ? "لا يوجد مستحق" : `${formatNumber(p.webhookOldestDueSeconds)} ثانية`},
            {title:"اتصالات الخدمات",dataIndex:"dependencies"},{title:"أخطاء الخدمات",dataIndex:"dependencyErrors"},
            {title:"زمن الخدمات P95",render:(_,p)=>milliseconds(p.dependencyP95Millis)},
            {title:"الحالة",render:(_,p)=>p.partial ? "غير مكتملة" : "مكتملة"},
          ]}/>
        </section>
      </details>
      <section className="system-details" ref={routesRef} tabIndex={-1}>
        <div className="system-details-heading"><h2>مسارات API</h2>
          {filter!=="all" && <Button size="small" onClick={()=>setFilter("all")}>عرض جميع الحالات</Button>}</div>
        <Table<SystemRow> size="small" pagination={false} dataSource={routeRows} rowKey={r=>`${r.method} ${r.route} ${r.status}`}
          locale={{emptyText:"لا توجد طلبات لهذه الحالة في القائمة"}} scroll={{x:580}} columns={[
            {title:"المسار",render:(_,r)=><bdi>{r.method} {r.route}</bdi>},
            {title:"الحالة",render:(_,r)=><span className={r.status>=500 ? "system-error" : r.status>=400 ? "system-warning" : "system-success"}><bdi>{r.status}</bdi></span>},
            {title:"العدد",dataIndex:"count"},{title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
            {title:"التفاصيل",render:(_,r)=><Button size="small" onClick={()=>selectRoute(r)}>عرض</Button>},
          ]}/>
        {report.truncated && <p className="system-muted">تعرض القائمة أعلى 100 مجموعة خلال الفترة.</p>}
      </section>
      {selected && <section className="system-details" ref={detailRef} tabIndex={-1}>
        <div className="system-details-heading"><h2>تفاصيل المسار المحدد</h2><Button size="small" onClick={()=>setSelected(null)}>إغلاق التفاصيل</Button></div>
        <p><bdi>{selected.method} {selected.route}</bdi>{selected.status!==undefined && <> · الحالة <bdi>{selected.status}</bdi></>}</p>
        <Typography.Text>عينات الطلبات التي تشمل هذا المسار</Typography.Text>
        {traces.length===0 ? <p className="system-muted">لا توجد عينة محفوظة لهذا المسار في الفترة.</p> :
          <Table size="small" pagination={false} scroll={{x:500}} rowKey={t=>`${t.at}:${t.millis}`} dataSource={traces} columns={[
            {title:"الوقت",render:(_,t)=>date.format(new Date(t.at))},{title:"زمن الطلب",render:(_,t)=>`${formatNumber(t.millis)} مللي ثانية`},
            {title:"استعلامات",dataIndex:"queries"},{title:"إجمالي زمن الاستعلامات",render:(_,t)=>`${formatNumber(t.queryMillis)} مللي ثانية`},
            {title:"أخطاء الاستعلامات",dataIndex:"queryErrors"},
          ]}/>}
      </section>}
      <p className="system-muted">تُحفظ عينات من {formatNumber(report.traceSampleRate*100)}٪ من الطلبات. العينات المحذوفة منذ التشغيل {formatNumber(report.traceDropped)}.</p>
      <details className="system-details" ref={databaseRef} open={open.database}
        onToggle={e=>{const value=e.currentTarget.open;setOpen(p=>p.database===value ? p : {...p,database:value});}}>
        <summary>عمليات قاعدة البيانات والمهام</summary>
        <p className="system-muted">تجمع القياسات أزمنة الاستعلامات حسب النتيجة والمهمة عند توفرها.</p>
        <div className="system-pool">
          <span>اتصالات مستخدمة <strong>{report.pool.used ?? "غير متاح"}</strong></span>
          <span>اتصالات خاملة <strong>{report.pool.idle ?? "غير متاح"}</strong></span>
          <span>حد الاتصالات <strong>{report.pool.limit ?? "غير متاح"}</strong></span>
          <span>مرات الانتظار <strong>{report.poolWaitCount ?? "غير متاح"}</strong></span>
          <span>إجمالي الانتظار <strong>{report.poolWaitMillis===null ? "غير متاح" : `${formatNumber(report.poolWaitMillis)} مللي ثانية`}</strong></span>
          <span>انتظارات ألغيت <strong>{report.poolCancelled ?? "غير متاح"}</strong></span>
        </div>
        <h3>تنفيذ المهام حسب النتيجة</h3>
        <Table<SystemRow> size="small" pagination={false} dataSource={report.jobs} rowKey={r=>`${r.job}:${r.outcome}`}
          locale={{emptyText:"لا توجد محاولات تنفيذ مسجلة في الفترة"}} scroll={{x:450}} columns={[
            {title:"المهمة",render:(_,r)=>jobs[r.job] ?? "غير متاح"},
            {title:"النتيجة",render:(_,r)=>outcomes[r.outcome] ?? "غير متاح"},
            {title:"العدد",dataIndex:"count"},{title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
          ]}/>
        <h3>استعلامات قاعدة البيانات والمهام</h3>
        <Table<SystemRow> size="small" pagination={false} dataSource={report.queries} rowKey={r=>`${r.job}:${r.outcome}`}
          locale={{emptyText:"لا توجد عمليات مسجلة في الفترة"}} scroll={{x:450}} columns={[
            {title:"المهمة",render:(_,r)=>jobs[r.job] ?? "طلبات أو أعمال أخرى"},
            {title:"النتيجة",render:(_,r)=>outcomes[r.outcome] ?? "غير متاح"},
            {title:"العدد",dataIndex:"count"},{title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
          ]}/>
        <h3>إحصاءات PostgreSQL</h3>
        {report.postgresState!=="available" && <Alert type="warning" showIcon title={report.postgresState==="partial" ? "فترة إحصاءات PostgreSQL غير مكتملة" : "إحصاءات PostgreSQL غير متاحة"}/>}
        {report.postgresState!=="unavailable" && <>
          <Table size="small" pagination={false} dataSource={report.statements} rowKey="family" scroll={{x:420}}
            locale={{emptyText:"لا توجد استعلامات مسجلة في الفترة"}} columns={[
              {title:"مجموعة الاستعلامات",render:(_,r)=>families[r.family] ?? "أخرى"},
              {title:"العدد",dataIndex:"calls"},{title:"إجمالي الزمن",render:(_,r)=>`${formatNumber(r.millis)} مللي ثانية`},
            ]}/>
          <h3>الانتظارات النشطة عند آخر عينة</h3>
          <Table size="small" pagination={false} dataSource={report.databaseWaits} rowKey="category"
            locale={{emptyText:"لا توجد انتظارات نشطة في آخر عينة"}} columns={[
              {title:"نوع الانتظار",dataIndex:"category"},{title:"الاتصالات",dataIndex:"connections"},
            ]}/>
        </>}
      </details>
      <details className="system-details" ref={dependencyRef} open={open.dependencies}
        onToggle={e=>{const value=e.currentTarget.open;setOpen(p=>p.dependencies===value ? p : {...p,dependencies:value});}}>
        <summary>تفاصيل الخدمات المرتبطة</summary>
        <Table size="small" pagination={false} dataSource={report.dependencies} rowKey={r=>`${r.name}:${r.outcome}`}
          locale={{emptyText:"لا توجد اتصالات مسجلة في الفترة"}} scroll={{x:450}} columns={[
            {title:"الخدمة",render:(_,r)=>dependencies[r.name] ?? "غير متاح"},
            {title:"النتيجة",render:(_,r)=>outcomes[r.outcome] ?? "غير متاح"},
            {title:"العدد",dataIndex:"count"},{title:"زمن P95",render:(_,r)=>milliseconds(r.p95Millis)},
          ]}/>
      </details>
      <p className="system-muted">حدود العرض الإرشادية محليًا 1٪ لأخطاء الخادم و500 مللي ثانية لزمن P95. لا تُنشئ تنبيهات تلقائية. الفترة الفعلية {formatNumber(seconds)} ثانية. تُحفظ القياسات في الذاكرة حتى إعادة التشغيل، وتكون عينات الفترات القديمة كل 15 دقيقة.</p>
    </>}
  </div>;
}
