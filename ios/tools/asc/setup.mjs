// One-off: register the bundle id, report whether the App Store Connect app record exists.
//   node tools/asc/setup.mjs
import { asc, BUNDLE_ID } from './client.mjs';
let b = (await asc('GET', `/bundleIds?filter[identifier]=${BUNDLE_ID}`)).data.find((x) => x.attributes.identifier === BUNDLE_ID);
if (!b) {
  b = (await asc('POST', '/bundleIds', { data: { type: 'bundleIds', attributes: { identifier: BUNDLE_ID, name: 'Daubly', platform: 'IOS' } } })).data;
  console.log('registered bundle id', b.id);
} else console.log('bundle id exists', b.id);
const apps = (await asc('GET', `/apps?filter[bundleId]=${BUNDLE_ID}`)).data;
console.log(apps.length ? `app record: ${apps[0].attributes.name} (${apps[0].id})` : 'no app record yet');
