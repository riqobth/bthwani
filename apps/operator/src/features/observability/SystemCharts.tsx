import { useEffect, useId, useRef, useState } from "react";

export type PlotPoint = { at: string; values: (number | null)[]; partial: boolean };
type Series = { name: string; color: string; dashed?: boolean; axis?: "right" };
const clock = new Intl.DateTimeFormat("ar-YE", {
  hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23", numberingSystem: "latn",
});
const shortClock = new Intl.DateTimeFormat("ar-YE", {
  hour: "2-digit", minute: "2-digit", hourCycle: "h23", numberingSystem: "latn",
});
const number = new Intl.NumberFormat("ar-YE", { maximumFractionDigits: 2, numberingSystem: "latn" });
export const formatNumber = (n: number) => number.format(n);
export const formatTime = (at: string) => clock.format(new Date(at));

function ceiling(n: number) {
  if (n <= 0) return 1;
  const magnitude = 10 ** Math.floor(Math.log10(n));
  return Math.ceil(n / magnitude * 2) / 2 * magnitude;
}

function pathFor(points: PlotPoint[], index: number, x: (i: number) => number, y: (n: number) => number) {
  let drawing = false;
  return points.map((point, i) => {
    const value = point.values[index];
    if (point.partial || value == null) { drawing = false; return ""; }
    const command = drawing ? "L" : "M";
    drawing = true;
    return `${command + x(i).toFixed(2)},${y(value).toFixed(2)}`;
  }).join(" ");
}

function areaFor(points: PlotPoint[], index: number, x: (i: number) => number, y: (n: number) => number, bottom: number) {
  let path = "", start = -1, end = -1;
  const close = () => {
    if (start >= 0) path += ` L${x(end)},${bottom} L${x(start)},${bottom} Z`;
    start = -1;
  };
  points.forEach((p, i) => {
    const value = p.values[index];
    if (p.partial || value == null) { close(); return; }
    if (start < 0) start = i;
    path += `${end === i - 1 && start !== i ? " L" : " M"}${x(i)},${y(value)}`;
    end = i;
  });
  close();
  return path;
}

export function Sparkline({ points, color }: { points: (number | null)[]; color: string }) {
  const id = useId().replace(/:/g, "");
  const max = Math.max(1, ...points.filter((n): n is number => n !== null));
  const data = points.map(value => ({ at: "", values: [value], partial: false }));
  const path = pathFor(data, 0, i => 2 + i * 96 / Math.max(1, points.length - 1), n => 27 - n / max * 23);
  const filled = points.length > 1 && points.every(n => n !== null) && path.startsWith("M")
    ? `${path} L98,29 L2,29 Z` : "";
  return <svg className="system-spark" viewBox="0 0 100 30" aria-hidden="true">
    <defs><linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stopColor={color} stopOpacity=".25"/><stop offset="100%" stopColor={color} stopOpacity="0"/>
    </linearGradient></defs>
    {filled && <path d={filled} fill={`url(#${id})`}/>}
    <path d={path} stroke={color} strokeWidth="2" fill="none" vectorEffect="non-scaling-stroke" strokeLinecap="round" strokeLinejoin="round"/>
  </svg>;
}

export function LinePlot({ points, series, unit, label, onDetails, guide, area }: {
  points: PlotPoint[]; series: Series[]; unit: string; label: string; onDetails: () => void; guide?: number; area?: boolean;
}) {
  const gradientId = useId().replace(/:/g, "");
  const container = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(700);
  const [selected, setSelected] = useState<number | null>(null);
  useEffect(() => {
    const el = container.current;
    if (!el) return;
    const observer = new ResizeObserver(([entry]) => {
      if (entry) setWidth(Math.max(260, Math.round(entry.contentRect.width)));
    });
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  const rightAxis = series.some(s => s.axis === "right");
  const left = 46, right = width - (rightAxis ? 46 : 14), top = 14, bottom = 166;
  const max = (axis: "left" | "right") => ceiling(Math.max(0, ...points.flatMap(p =>
    p.partial ? [] : p.values.filter((v, i): v is number => v !== null && (series[i]?.axis ?? "left") === axis))));
  const limits = { left: max("left"), right: max("right") };
  const times = points.map(p => Date.parse(p.at));
  const firstTime = times[0] ?? 0, span = (times.at(-1) ?? 0) - firstTime;
  const x = (i: number) => span <= 0 ? (left + right) / 2 : left + ((times[i] ?? firstTime) - firstTime) * (right - left) / span;
  const nearest = (time: number) => times.reduce((best, t, i) =>
    Math.abs(t - time) < Math.abs((times[best] ?? firstTime) - time) ? i : best, 0);
  const y = (n: number, axis: "left" | "right" = "left") => bottom - n / limits[axis] * (bottom - top);
  const tickCount = Math.min(points.length, width < 420 ? 3 : 6);
  const ticks = [...new Set(Array.from({ length: tickCount }, (_, i) => nearest(firstTime + i * span / Math.max(1, tickCount - 1))))];
  const index = selected === null ? null : Math.min(selected, points.length - 1);
  const point = index === null ? null : points[index];
  const hasValues = points.some(p => !p.partial && p.values.some(v => v !== null));
  return <div className="system-plot" ref={container}>
    {hasValues ? <svg className="system-plot-svg" viewBox={`0 0 ${width} 194`} role="img" aria-label={label}
      onPointerMove={event => {
        const rect = event.currentTarget.getBoundingClientRect();
        const px = (event.clientX - rect.left) / rect.width * width;
        if (points.length) setSelected(nearest(firstTime + Math.max(0, Math.min(1, (px - left) / (right - left))) * span));
      }} onPointerLeave={() => setSelected(null)}>
      {area && <defs><linearGradient id={gradientId} x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stopColor={series[0]?.color} stopOpacity=".22"/>
        <stop offset="100%" stopColor={series[0]?.color} stopOpacity=".02"/>
      </linearGradient></defs>}
      <g direction="ltr">
        {Array.from({ length: 5 }, (_, i) => {
          const py = bottom - i * (bottom - top) / 4;
          return <g key={py}>
            <line x1={left} y1={py} x2={right} y2={py} className="system-grid-line"/>
            <text x={left - 8} y={py + 4} textAnchor="end">{formatNumber(limits.left * i / 4)}</text>
            {rightAxis && <text x={right + 8} y={py + 4} textAnchor="start">{formatNumber(limits.right * i / 4)}</text>}
          </g>;
        })}
        {ticks.map(i => {
          const tick = points[i];
          return tick && <text key={tick.at} x={x(i)} y="187" textAnchor={i === 0 ? "start" : i === points.length - 1 ? "end" : "middle"}>
            {span > 3600000 ? shortClock.format(new Date(tick.at)) : formatTime(tick.at)}</text>;
        })}
        {guide !== undefined && guide <= limits.left && <line x1={left} x2={right} y1={y(guide)} y2={y(guide)}
          stroke="var(--system-warning)" strokeDasharray="5 4" strokeWidth="1.5"/>}
        {area && <path d={areaFor(points, 0, x, n => y(n), bottom)} fill={`url(#${gradientId})`}/>}
        {series.map((s, i) => <g key={s.name}>
          <path d={pathFor(points, i, x, n => y(n, s.axis ?? "left"))} fill="none" stroke={s.color}
            strokeWidth="2.5" strokeDasharray={s.dashed ? "6 5" : undefined} vectorEffect="non-scaling-stroke" strokeLinejoin="round" strokeLinecap="round"/>
          {points.map((p, j) => {
            const value = p.values[i];
            return !p.partial && value != null && <circle key={p.at} cx={x(j)} cy={y(value, s.axis)} r={points.length===1 ? 3.5 : 2}
              fill={guide !== undefined && value > guide ? "var(--system-warning)" : s.color}/>;
          })}
        </g>)}
        {point && index !== null && <>
          <line x1={x(index)} x2={x(index)} y1={top} y2={bottom} className="system-cursor-line"/>
          {!point.partial && series.map((s, i) => {
            const value = point.values[i];
            return value == null ? null : <circle key={s.name} cx={x(index)} cy={y(value, s.axis)} r="4" fill={s.color}/>;
          })}
        </>}
      </g>
    </svg> : <div className="system-plot-empty">لا توجد عينات مكتملة كافية للرسم بعد.</div>}
    <div className="system-plot-footer">
      <div className="system-legend">{series.map(s => <span key={s.name}>
        <i style={{ borderColor: s.color, borderTopStyle: s.dashed ? "dashed" : "solid" }}/>{s.name}
      </span>)}</div>
      <button type="button" className="system-text-action" onClick={onDetails}>عرض البيانات</button>
    </div>
    {points.length > 0 && <div className="system-inspector">
      <button type="button" disabled={index === 0} onClick={() => setSelected(Math.max(0, (index ?? points.length) - 1))} aria-label="العينة السابقة">‹</button>
      <button type="button" disabled={index === points.length - 1} onClick={() => setSelected(Math.min(points.length - 1, (index ?? -1) + 1))} aria-label="العينة التالية">›</button>
      <span>{point ? <><bdi>{formatTime(point.at)}</bdi> · {point.partial ? "عينة غير مكتملة" :
        series.map((s, i) => {
          const value = point.values[i];
          return `${s.name} ${value == null ? "غير متاح" : formatNumber(value)}`;
        }).join(" · ")}</> : unit}</span>
    </div>}
  </div>;
}
