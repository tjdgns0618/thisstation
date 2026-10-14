import {mkdir, writeFile, rename} from 'node:fs/promises';
import {normalizeGwangjuRoute} from './gwangju.mjs';

// Public data used by Gwangju BIS's route search page; no credentials or live vehicle data.
async function post(path, params = {}) {
  const response = await fetch(`https://bus.gwangju.go.kr/busmap/${path}`, {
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
  routes.push(result.route);
  stops[result.route.id] = result.stops;
  if (routes.length % 20 === 0) console.log(`Downloaded ${routes.length}/${raw.length}`);
  await new Promise(resolve => setTimeout(resolve, 250));
}
await mkdir('assets', {recursive: true});
await writeFile('assets/gwangju_bus.json.tmp', JSON.stringify({updatedAt: new Date().toISOString(), source: '광주광역시 버스정보시스템', sourceUrl: 'https://bus.gwangju.go.kr/busmap/lineSearch', routes, stops}));
await rename('assets/gwangju_bus.json.tmp', 'assets/gwangju_bus.json');
console.log(`Saved ${routes.length} Gwangju routes`);
