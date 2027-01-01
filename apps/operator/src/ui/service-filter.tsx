import { Button, Space } from 'antd';

export const serviceFilterOptions = [
  { value: 'all', label: 'الكل' },
  { value: 'shopping', label: 'التسوق والتوصيل' },
  { value: 'rides', label: 'نقل الركاب' },
  { value: 'classifieds', label: 'السوق المفتوح' },
  { value: 'reservations', label: 'العروض والحجوزات' },
] as const;

export type ServiceFilter = typeof serviceFilterOptions[number]['value'];

export function ServiceFilterControl({ value, onChange, disabled = false, services }: {
  value: ServiceFilter;
  onChange: (value: ServiceFilter) => void;
  disabled?: boolean;
  services?: readonly ServiceFilter[];
}) {
  return <Space wrap role="group" aria-label="فلترة حسب الخدمة">
    {serviceFilterOptions.filter(option => !services || option.value === 'all' || services.includes(option.value)).map(option =>
      <Button key={option.value} type={value === option.value ? 'primary' : 'default'} disabled={disabled}
        aria-pressed={value === option.value} onClick={() => onChange(option.value)}>{option.label}</Button>)}
  </Space>;
}
