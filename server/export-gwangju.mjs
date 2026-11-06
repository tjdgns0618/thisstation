import {mkdir, writeFile, rename} from 'node:fs/promises';
import {normalizeGwangjuRoute} from './gwangju.mjs';

// Public data used by Gwangju BIS's route search page; no credentials or live vehicle data.
const baseUrl = 'https://bus.jeonnam-gwangju.go.kr';
const page = await fetch(`${baseUrl}/busmap/lineSearch`, {signal: AbortSignal.timeout(20000)});
if (!page.ok) throw new Error(`BIS page HTTP ${page.status}`);
const cookie = page.headers.getSetCookie().map(value => value.split(';')[0]).join('; ');
const token = (await page.text()).match(/name="csrf-token"\s+content="([^"]+)"/)?.[1];
if (!token || !cookie) throw new Error('Missing BIS session or CSRF token');
async function post(path, params = {}) {
  const response = await fetch(`${baseUrl}/busmap/${path}`, {
    headers: {Cookie: cookie, 'X-CSRF-TOKEN': token, Referer: `${baseUrl}/busmap/lineSearch`},
    method: 'POST', body: new URLSearchParams(params), signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw new Error(`BIS HTTP ${response.status}`);
  const body = await response.json();
  if (!Array.isArray(body.list)) throw new Error('Invalid BIS response');
  return body.list;
}
const raw = (await post('lineSearchListTemp2?auth=null')).filter(r => Number(r.METRO_FLAG) === 0);
if (!raw.length) throw new Error('No Gwangju routes');
const routes = [], stops = {};
for (const row of raw) {
  const params = {LINE_ID: String(row.LINE_ID)};
  const ordered = await post('lineDetailStationListTemp2', params);
  const locations = await post('lineStationListTemp2', params);
  const result = normalizeGwangjuRoute(row, ordered, locations);
  if (stops[result.route.id]) throw new Error(`Duplicate route: ${result.route.id}`);
  routes.push(result.route);
  stops[result.route.id] = result.stops;
  if (routes.length % 20 === 0) console.log(`Downloaded ${routes.length}/${raw.length}`);
  await new Promise(resolve => setTimeout(resolve, 250));
}
await mkdir('assets', {recursive: true});
await writeFile('assets/gwangju_bus.json.tmp', JSON.stringify({updatedAt: new Date().toISOString(), source: '광주광역시 버스정보시스템', sourceUrl: `${baseUrl}/busmap/lineSearch`, routes, stops}));
await rename('assets/gwangju_bus.json.tmp', 'assets/gwangju_bus.json');
console.log(`Saved ${routes.length} Gwangju routes`);
