import { useCallback, useEffect, useState } from 'react';
import type { RegisteredVehicle, Session, productClient } from '@bthwani/api-client';
import { Body, Button, Stack } from '@bthwani/ui-expo/components';

export type VehicleAssignmentBinding = {
  vehicleId: number;
  selectionRevision: number;
  identityRevision: number;
};

type Selection =
  | { status: 'loading' | 'unavailable' | 'missing' | 'inactive' }
  | { status: 'ready'; binding: VehicleAssignmentBinding; vehicle: RegisteredVehicle };

type Client = ReturnType<typeof productClient>;

async function loadSelection(client: Client, session: Session): Promise<Selection> {
  const context = await client.captainVehicleAssignmentContext(session);
  if (!context.active) return { status: 'inactive' };
  const { vehicleId, revision } = context.selection;
  if (vehicleId === null || context.identityRevision === null || revision < 1) return { status: 'missing' };
  let before: number | undefined;
  for (;;) {
    const page = await client.captainVehicleRegistry(session, before);
    if (page.selection.vehicleId !== vehicleId || page.selection.revision !== revision) return { status: 'unavailable' };
    const vehicle = page.items.find(item => item.id === vehicleId);
    if (vehicle) {
      if (vehicle.identityRevision !== context.identityRevision || vehicle.verificationState !== 'verified') {
        return { status: 'missing' };
      }
      return {
        status: 'ready',
        binding: { vehicleId, selectionRevision: revision, identityRevision: context.identityRevision },
        vehicle,
      };
    }
    const last = page.items[page.items.length - 1];
    if (!page.more || !last) return { status: 'unavailable' };
    before = last.id;
  }
}

export function useAssignmentSelection(client: Client, session: Session, refreshKey: unknown) {
  const [generation, setGeneration] = useState(0);
  const [result, setResult] = useState<{ client: Client; session: Session; key: unknown; generation: number; selection: Selection }>();
  const refresh = useCallback(() => setGeneration(value => value + 1), []);
  useEffect(() => {
    let current = true;
    void loadSelection(client, session).then(
      selection => { if (current) setResult({ client, session, key: refreshKey, generation, selection }); },
      () => { if (current) setResult({ client, session, key: refreshKey, generation, selection: { status: 'unavailable' } }); },
    );
    return () => { current = false; };
  }, [client, session, refreshKey, generation]);
  const selection = result?.client === client && result.session === session &&
    result.key === refreshKey && result.generation === generation ? result.selection : { status: 'loading' as const };
  return { selection, refresh };
}

export function matchesOffer(selection: Selection, offer: {
  vehicleId?: number; selectionRevision?: number; identityRevision?: number;
}): boolean {
  if (selection.status === 'inactive') return true;
  if (selection.status !== 'ready') return false;
  return offer.vehicleId === undefined || (
    offer.vehicleId === selection.binding.vehicleId &&
    offer.selectionRevision === selection.binding.selectionRevision &&
    offer.identityRevision === selection.binding.identityRevision
  );
}

export function VehicleConfirmation({ selection, refresh, stale = false }: {
  selection: Selection; refresh: () => void; stale?: boolean;
}) {
  if (selection.status === 'inactive') return null;
  return <Stack gap="xs">
    {selection.status === 'ready' ? <>
      <Body emphasis="strong">المركبة المختارة للقبول</Body>
      <Body>{selection.vehicle.makeModel} · {selection.vehicle.color} · {selection.vehicle.plateNumber}</Body>
      {stale ? <Body role="status" color="muted">تغيّرت المركبة منذ توجيه العرض. اطلب من المتجر إصدار عرض جديد.</Body> : null}
    </> : <Body role="status" color="muted">{selection.status === 'loading'
      ? 'جارٍ تحميل المركبة المختارة…'
      : selection.status === 'missing' ? 'اختر مركبة موثقة من صفحة المركبة قبل قبول عرض جديد.'
      : 'تعذّر التحقق من المركبة المختارة. حدّث الاختيار قبل القبول.'}</Body>}
    <Button compact variant="ghost" onPress={refresh}>تحديث المركبة المختارة</Button>
  </Stack>;
}

export function selectionReady(selection: Selection): boolean {
  return selection.status === 'ready' || selection.status === 'inactive';
}
