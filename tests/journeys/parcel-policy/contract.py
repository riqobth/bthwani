"""Concurrent HTTP evidence for the versioned parcel-policy owner.

Runs only against the disposable qualification database. The final policy is
compatible with the subsequent Customer, Captain and Operator browser journey.
"""
import concurrent.futures
import threading
import time
import uuid


def verify_parcel_policy(url, customer, other, operator, area, call, token, check):
    started = time.monotonic()
    policy_path = '/operator/logistics/parcel-policy'
    customer_policy = '/logistics/parcel-policy'
    parcels = '/logistics/parcels'

    def send(path, method, body, actor):
        return call(url, path, method, body, token(actor), timeout=10)

    def read(path, actor):
        return call(url, path, headers=token(actor), timeout=10)

    def parallel(actions):
        # Release all requests together so each exercises a competing
        # transaction, rather than relying on incidental thread scheduling.
        barrier = threading.Barrier(len(actions))

        def start(action):
            barrier.wait(timeout=10)
            return action()

        with concurrent.futures.ThreadPoolExecutor(max_workers=len(actions)) as pool:
            return list(pool.map(start, actions))

    def uid():
        return str(uuid.uuid4())

    def publication(version, item='documents', size='small', grams=1000, reasons=None):
        return {
            'requestId': uid(), 'expectedVersion': version,
            'allowedItemTypes': [item], 'allowedSizeClasses': [size],
            'maxWeightGrams': grams, 'returnReasons': reasons if reasons is not None else ['recipient_refused'],
        }

    def publish(body):
        return send(policy_path, 'POST', body, operator)

    def create(body):
        return send(parcels, 'POST', body, customer)

    def parcel(item='documents', size='small', grams=900):
        return {
            'requestId': uid(), 'pickupAreaId': area, 'pickupAddress': 'شارع اختبار الاستلام',
            'dropoffAreaId': area, 'dropoffAddress': 'شارع اختبار التسليم',
            'recipientName': 'مستلم الاختبار', 'parcelDescription': 'طرد اختبار التزامن',
            'pickupLatitude': 15.3, 'pickupLongitude': 44.2,
            'dropoffLatitude': 15.4, 'dropoffLongitude': 44.3,
            'itemType': item, 'sizeClass': size, 'weightGrams': grams, 'fragile': False,
        }

    status, original = read(customer_policy, customer)
    check('parcel policy read is authorized', status == 200 and (original is None or original['version'] > 0))
    version = original['version'] if original else 0
    first = publication(version)
    check('customer cannot publish parcel policy', send(policy_path, 'POST', first, customer)[0] == 403)

    repeated = parallel([lambda: publish(first) for _ in range(4)])
    check('concurrent same-key policy publication returns one version',
          repeated[0][0] == 200 and all(result == repeated[0] for result in repeated))
    first_receipt = repeated[0][1]
    first_version = first_receipt['version']
    check('changed publication key and stale head conflict',
          publish({**first, 'maxWeightGrams': 999})[0] == 409 and
          publish(publication(version))[0] == 409 and
          read(customer_policy, customer) == (200, first_receipt))

    original_intent = parcel()
    creates = parallel([lambda: create(original_intent) for _ in range(4)])
    check('concurrent same-key parcel creation returns one receipt',
          creates[0][0] == 201 and all(result == creates[0] for result in creates))
    original_parcel = creates[0][1]
    check('parcel retains the first policy and is private',
          original_parcel['parcelPolicyVersion'] == first_version and
          original_parcel['parcelPolicyReturnReasons'] == first_receipt['returnReasons'] and
          read('/logistics/parcels/submissions/' + original_intent['requestId'], customer) == (200, original_parcel) and
          read('/logistics/parcels/submissions/' + original_intent['requestId'], other)[0] == 404)

    competing_key = uid()
    variants = [{**parcel(), 'requestId': competing_key, 'parcelDescription': text}
                for text in ('النسخة الأولى', 'النسخة الثانية')]
    competing = parallel([lambda body=body: create(body) for body in variants])
    check('concurrent different parcel intents cannot share a key',
          sorted(result[0] for result in competing) == [201, 409])
    winner_index = next(i for i, result in enumerate(competing) if result[0] == 201)
    winner = competing[winner_index][1]
    check('winning parcel intent is replayable after a key conflict',
          create(variants[winner_index]) == (201, winner) and
          read('/logistics/parcels/submissions/' + competing_key, customer) == (200, winner))

    candidates = [publication(first_version, 'electronics', 'large', 2000, ['damaged']),
                  publication(first_version, 'food', 'medium', 1500, ['damaged'])]
    publishes = parallel([lambda body=body: publish(body) for body in candidates])
    check('competing policy publications serialize against one head',
          sorted(result[0] for result in publishes) == [200, 409])
    chosen = next(i for i, result in enumerate(publishes) if result[0] == 200)
    second = publishes[chosen][1]
    second_version = second['version']
    check('policy head and original publication replay retain distinct versions',
          second_version > first_version and read(customer_policy, customer) == (200, second) and
          publish(first) == (200, first_receipt) and publish(candidates[chosen]) == (200, second))
    check('original parcel replay keeps its original version after publication',
          create(original_intent) == (201, original_parcel) and
          read('/logistics/parcels/submissions/' + original_intent['requestId'], customer) == (200, original_parcel) and
          create({**original_intent, 'itemType': second['allowedItemTypes'][0],
                  'sizeClass': second['allowedSizeClasses'][0], 'weightGrams': 1000})[0] == 409)
    check('new parcels reject the superseded policy values', create(parcel())[0] == 400)

    # Publication and a new parcel contend for the policy head. The new
    # parcel must either commit under the old head or be rejected under the
    # new one. Either ordering is valid, and a successful replay stays bound.
    race_intent = parcel(second['allowedItemTypes'][0], second['allowedSizeClasses'][0], 1000)
    final_intent = publication(second_version)
    race = parallel([lambda: create(race_intent), lambda: publish(final_intent)])
    created_status, created = race[0]
    final_status, final = race[1]
    check('publication and creation serialize against one policy snapshot',
          final_status == 200 and final['version'] > second_version and
          (created_status == 400 or
           (created_status == 201 and created['parcelPolicyVersion'] == second_version and
            created['parcelPolicyReturnReasons'] == second['returnReasons'])))
    if created_status == 201:
        check('racing parcel replays with its original snapshot',
              create(race_intent) == (201, created) and
              read('/logistics/parcels/submissions/' + race_intent['requestId'], customer) == (200, created))
    else:
        check('rejected racing parcel has no durable receipt',
              read('/logistics/parcels/submissions/' + race_intent['requestId'], customer)[0] == 404)
    status, final_parcel = create(parcel())
    check('new parcel uses the final policy', status == 201 and final_parcel['parcelPolicyVersion'] == final['version'] and
          read(customer_policy, customer) == (200, final))
    print('PARCEL POLICY HTTP seconds', round(time.monotonic() - started, 3), flush=True)
