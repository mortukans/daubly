// Euro prices as in store/iap.md (24.99 yearly, 49.99 lifetime check) + trials that hit the rate limit.
import { asc, BUNDLE_ID } from './client.mjs';
const app = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0].id, rel = (type, id) => ({ data: { type, id } });
const g = (await asc('GET', `/apps/${app}/subscriptionGroups`)).data[0].id;
const sub = (await asc('GET', `/subscriptionGroups/${g}/subscriptions`)).data.find((s) => s.attributes.productId.endsWith('yearly')).id;
const S = { subscription: rel('subscriptions', sub) };
const go = async (l, f) => { try { await f(); console.log(l, 'ok'); } catch (e) { console.log(l, e.message.slice(0, 200)); } };
for (const t of ['ITA', 'JPN', 'KGZ', 'KHM']) await go('trial ' + t, () => asc('POST', '/subscriptionIntroductoryOffers', { data: { type: 'subscriptionIntroductoryOffers', attributes: { duration: 'ONE_WEEK', offerMode: 'FREE_TRIAL', numberOfPeriods: 1 }, relationships: { ...S, territory: rel('territories', t) } } }));
const euro = (await asc('GET', '/territories?limit=200')).data.filter((t) => t.attributes.currency === 'EUR').map((t) => t.id); console.log('euro', euro.length);
for (const t of euro) await go('24.99 ' + t, async () => { let p = `/subscriptions/${sub}/pricePoints?filter[territory]=${t}&limit=200`, hit; while (p && !hit) { const r = await asc('GET', p); hit = r.data.find((x) => x.attributes.customerPrice === '24.99'); p = r.links?.next?.split('/v1')[1]; } if (!hit) throw Error('no point');
  await asc('POST', '/subscriptionPrices', { data: { type: 'subscriptionPrices', attributes: { preserveCurrentPrice: false }, relationships: { ...S, subscriptionPricePoint: rel('subscriptionPricePoints', hit.id), territory: rel('territories', t) } } }); });
