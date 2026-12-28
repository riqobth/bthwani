import type {ReactNode} from 'react';
import {InputNumber} from 'antd';

export const grid = { display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(min(100%, 165px), 1fr))', gap: 16 };
export const units = 'وحدة تجريبية';

export function Field({ label, id, children }: { label: string; id: string; children: ReactNode }) {
  return <div><label htmlFor={id} style={{ display: 'block', marginBottom: 6 }}>{label}</label>{children}</div>;
}

export function NumberField({ label, id, value, max, onChange }: {
  label: string; id: string; value: number; max: number; onChange: (value: number) => void;
}) {
  return <Field label={label} id={id}><InputNumber id={id} min={0} max={max} precision={0} value={value}
    onChange={v => { if (typeof v === 'number' && Number.isSafeInteger(v) && v >= 0 && v <= max) onChange(v); }}
    style={{ width: '100%' }} /></Field>;
}

export function attempt<T>(action: () => T, success: (value: T) => void, onError: (message: string) => void) {
  try { success(action()); onError(''); }
  catch (error) { onError(error instanceof Error ? error.message : 'تعذر إكمال التجربة'); }
}
