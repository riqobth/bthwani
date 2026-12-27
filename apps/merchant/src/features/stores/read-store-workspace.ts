import { ServiceError, type productClient, type Session } from '@bthwani/api-client';

type Client = ReturnType<typeof productClient>;

export async function readStoreWorkspace(client: Client, session: Session, storeId: number) {
  const store = await client.detail(session, storeId);
  const [profile, availability, areas, items, orders, captains] = await Promise.allSettled([
    client.profile(session, storeId),
    client.storeAvailability(session, storeId),
    client.listActiveServiceAreas(),
    client.items(session, storeId),
    client.storeOrderPage(session, storeId, 'all'),
    client.storeCaptains(session, storeId),
  ]);

  // A protected read may observe revocation after the initial Store lookup.
  for (const result of [profile, availability, items, orders, captains]) {
    if (result.status === 'rejected' && result.reason instanceof ServiceError &&
        [401, 403, 404].includes(result.reason.status)) {
      throw result.reason;
    }
  }

  return {
    store,
    profile: valueOrNull(profile),
    availability: valueOrNull(availability),
    areas: valueOrNull(areas),
    items: valueOrNull(items),
    orders: valueOrNull(orders),
    captains: valueOrNull(captains),
  };
}

function valueOrNull<T>(result: PromiseSettledResult<T>): T | null {
  return result.status === 'fulfilled' ? result.value : null;
}
