// Creates the Daubly Pro group, monthly + yearly (7-day trial) subscriptions and the lifetime purchase from store/iap.md.
// Idempotent. Base territory USA, equalised elsewhere. Family Sharing stays OFF: it cannot be switched off again (owner decides).
import { asc, BUNDLE_ID } from './client.mjs';
const LOC = {
  'en-US': [['Daubly Pro Monthly', 'All Pro tools and no ads, billed monthly'], ['Daubly Pro Yearly', 'All Pro tools and no ads, 7 days free'], ['Daubly Pro Lifetime', 'All Pro tools and no ads, one payment']],
  'en-GB': [['Daubly Pro Monthly', 'All Pro tools and no ads, billed monthly'], ['Daubly Pro Yearly', 'All Pro tools and no ads, 7 days free'], ['Daubly Pro Lifetime', 'All Pro tools and no ads, one payment']],
  'de-DE': [['Daubly Pro monatlich', 'Alle Pro-Funktionen, werbefrei, monatlich'], ['Daubly Pro jährlich', 'Alle Pro-Funktionen, 7 Tage kostenlos'], ['Daubly Pro für immer', 'Alle Pro-Funktionen, einmal bezahlen']],
  'fr-FR': [['Daubly Pro mensuel', 'Tous les outils Pro, sans pub, au mois'], ['Daubly Pro annuel', 'Tous les outils Pro, 7 jours gratuits'], ['Daubly Pro à vie', 'Tous les outils Pro, un seul paiement']],
  'es-ES': [['Daubly Pro mensual', 'Todo lo de Pro, sin anuncios, al mes'], ['Daubly Pro anual', 'Todo lo de Pro, 7 días gratis'], ['Daubly Pro para siempre', 'Todo lo de Pro con un solo pago']],
  pl: [['Daubly Pro miesięcznie', 'Wszystkie funkcje Pro, bez reklam, co miesiąc'], ['Daubly Pro rocznie', 'Wszystkie funkcje Pro, 7 dni za darmo'], ['Daubly Pro na zawsze', 'Wszystkie funkcje Pro, jedna płatność']],
};
const NOTE = 'Pro unlocks more than 3 own photos, up to 40 colors and the finest detail, print kits, all four brushes, hints without a limit, and removes ads and the small mark on films. To reach the paywall: gallery, Settings (top right), Daubly Pro card. The close button is visible at once. Restore, Terms and Privacy are at the bottom. Painting works without Pro.';
const rel = (type, id) => ({ data: { type, id } });
const post = (type, attributes, relationships, path = '/' + type, extra = {}) => asc('POST', path, { data: { type, attributes, relationships }, ...extra });
const quiet = async (label, f) => { try { return await f(); } catch (e) { if (!/ENTITY_ERROR.*(DUPLICATE|already)|409/i.test(e.message)) console.log(label, e.message.slice(0, 220)); return null; } };
async function all(p) { const out = []; while (p) { const r = await asc('GET', p); out.push(...r.data); p = r.links?.next?.replace('https://api.appstoreconnect.apple.com/v1', '').replace('https://api.appstoreconnect.apple.com', ''); } return out; }
async function pool(list, f) { let i = 0, ok = 0; await Promise.all(Array.from({ length: 5 }, async () => { while (i < list.length) { const x = list[i++]; if (await f(x)) ok++; } })); return ok; }
const app = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data[0];
let group = (await all(`/apps/${app.id}/subscriptionGroups`)).find((g) => g.attributes.referenceName === 'Daubly Pro');
group ??= (await post('subscriptionGroups', { referenceName: 'Daubly Pro' }, { app: rel('apps', app.id) })).data;
for (const locale of Object.keys(LOC)) await quiet('group ' + locale, () => post('subscriptionGroupLocalizations', { locale, name: 'Daubly Pro' }, { subscriptionGroup: rel('subscriptionGroups', group.id) }));
const terr = (await all('/territories?limit=200')).map((t) => t.id), availableTerritories = { data: terr.map((id) => ({ type: 'territories', id })) };
for (const [i, key, period, price] of [[0, 'monthly', 'ONE_MONTH', '3.99'], [1, 'yearly', 'ONE_YEAR', '24.99']]) {
  const productId = `com.daubly.app.pro.${key}`;
  let sub = (await all(`/subscriptionGroups/${group.id}/subscriptions`)).find((s) => s.attributes.productId === productId);
  sub ??= (await post('subscriptions', { name: `Pro ${key}`, productId, subscriptionPeriod: period, groupLevel: 1, familySharable: false, reviewNote: NOTE }, { group: rel('subscriptionGroups', group.id) })).data;
  const S = { subscription: rel('subscriptions', sub.id) };
  for (const [locale, t] of Object.entries(LOC)) await quiet(key + locale, () => post('subscriptionLocalizations', { locale, name: t[i][0], description: t[i][1] }, S));
  await quiet(key + ' availability', () => post('subscriptionAvailabilities', { availableInNewTerritories: true }, { ...S, availableTerritories }));
  if ((await all(`/subscriptions/${sub.id}/prices?limit=200`)).length < 100) {
    const base = (await all(`/subscriptions/${sub.id}/pricePoints?filter[territory]=USA&limit=200`)).find((x) => x.attributes.customerPrice === price) ?? (await all(`/subscriptions/${sub.id}/pricePoints?filter[territory]=USA&limit=8000`)).find((x) => x.attributes.customerPrice === price);
    const eq = await all(`/subscriptionPricePoints/${base.id}/equalizations?limit=200&include=territory`);
    console.log(key, 'LVA price', eq.find((e) => e.relationships.territory.data.id === 'LVA')?.attributes.customerPrice);
    const n = await pool([{ id: base.id, t: 'USA' }, ...eq.map((e) => ({ id: e.id, t: e.relationships.territory.data.id }))], (x) => quiet('price ' + x.t, () => post('subscriptionPrices', { preserveCurrentPrice: false }, { ...S, subscriptionPricePoint: rel('subscriptionPricePoints', x.id), territory: rel('territories', x.t) })));
    console.log(key, 'prices', n);
  }
  if (key === 'yearly') console.log('trials', await pool(terr, (t) => quiet('trial ' + t, () => post('subscriptionIntroductoryOffers', { duration: 'ONE_WEEK', offerMode: 'FREE_TRIAL', numberOfPeriods: 1 }, { ...S, territory: rel('territories', t) }))));
  console.log(key, (await asc('GET', `/subscriptions/${sub.id}`)).data.attributes.state);
}
const productId = 'com.daubly.app.pro.lifetime';
let iap = (await all(`/apps/${app.id}/inAppPurchasesV2?limit=200`)).find((x) => x.attributes.productId === productId);
iap ??= (await post('inAppPurchases', { name: 'Pro lifetime', productId, inAppPurchaseType: 'NON_CONSUMABLE', reviewNote: NOTE, familySharable: false }, { app: rel('apps', app.id) }, '/v2/inAppPurchases')).data;
for (const [locale, t] of Object.entries(LOC)) await quiet('life ' + locale, () => post('inAppPurchaseLocalizations', { locale, name: t[2][0], description: t[2][1] }, { inAppPurchaseV2: rel('inAppPurchases', iap.id) }));
await quiet('life availability', () => post('inAppPurchaseAvailabilities', { availableInNewTerritories: true }, { inAppPurchase: rel('inAppPurchases', iap.id), availableTerritories }));
const pt = (await all(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=USA&limit=200`)).find((x) => x.attributes.customerPrice === '49.99');
await quiet('life price', () => post('inAppPurchasePriceSchedules', undefined, { inAppPurchase: rel('inAppPurchases', iap.id), baseTerritory: rel('territories', 'USA'), manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${p0}' }] } }, '/inAppPurchasePriceSchedules',
  { included: [{ type: 'inAppPurchasePrices', id: '${p0}', attributes: { startDate: null }, relationships: { inAppPurchasePricePoint: rel('inAppPurchasePricePoints', pt.id) } }] }));
console.log('lifetime', (await asc('GET', `/v2/inAppPurchases/${iap.id}`)).data.attributes.state);
