import { useCallback, useEffect, useRef, useState } from 'react';
import type { ActiveServiceArea, CustomerAddress, Session } from '@bthwani/api-client';
import { Body, Button, Row, Stack } from '@bthwani/ui-expo/components';
import type { Client } from '@bthwani/ui-expo/delivery-board';

export function savedAddressPin(address:CustomerAddress):[string,string] {
  const {latitude,longitude}=address;
  if(typeof latitude!=='number'||typeof longitude!=='number'||!Number.isFinite(latitude)||!Number.isFinite(longitude)||
    Math.abs(latitude)>90||Math.abs(longitude)>180)return ['',''];
  const coordinate=(value:number)=>value.toFixed(7).replace(/\.?0+$/,'');
  return [coordinate(latitude),coordinate(longitude)];
}

export function useServiceAddresses(client: Client, session: Session) {
  const [addresses, setAddresses] = useState<CustomerAddress[]>([]);
  const [failed, setFailed] = useState(false);
  const generation = useRef(0);
  const retry = useCallback(() => {
    const current = ++generation.current;
    setAddresses([]);
    setFailed(false);
    void client.customerAddresses(session).then(
      rows => { if (current === generation.current) setAddresses(rows); },
      () => { if (current === generation.current) setFailed(true); },
    );
  }, [client, session]);
  useEffect(() => {
    retry();
    return () => { generation.current++; };
  }, [retry]);
  return { addresses, failed, retry };
}

export function ServiceAddressChoices({ addresses, areas, label, areaId, address, recipient, disabled, onSelect }: {
  addresses: CustomerAddress[];
  areas: ActiveServiceArea[];
  label: string;
  areaId?: number;
  address: string;
  recipient?: string;
  disabled: boolean;
  onSelect: (item: CustomerAddress) => void;
}) {
  const eligible = addresses.filter(item => item.serviceAreaActive && areas.some(area => area.serviceAreaId === item.serviceAreaId));
  if (!eligible.length) return null;
  return (
    <Stack gap="xs">
      <Body color="muted">{label}</Body>
      {eligible.some(item=>savedAddressPin(item)[0]!=='')?
        <Body color="muted">قد يتضمن العنوان نقطة موقع محفوظة. يمكنك تعديلها أو حذفها قبل الإرسال.</Body>:null}
      <Row gap="xs" flexWrap="wrap">
        {eligible.map(item => {
          const selected = item.serviceAreaId === areaId && item.address === address.trim() &&
            (recipient === undefined || item.recipientName === recipient.trim());
          const duplicateLabel = eligible.some(other => other.id !== item.id &&
            other.label === item.label && other.serviceAreaId === item.serviceAreaId);
          const duplicateStreet = eligible.some(other => other.id !== item.id &&
            other.label === item.label && other.serviceAreaId === item.serviceAreaId && other.address === item.address);
          const title = `${item.label} (${item.cityName} — ${item.serviceAreaName})` +
            (duplicateLabel ? ` · ${item.address}` : '') + (duplicateStreet ? ` · ${item.recipientName}` : '');
          return (
            <Button key={item.id} aria-label={`${label} — ${title}`} compact selected={selected} variant={selected ? 'tonal' : 'secondary'}
              disabled={disabled} onPress={() => onSelect(item)}>
              {title}
            </Button>
          );
        })}
      </Row>
    </Stack>
  );
}
