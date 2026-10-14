import {mkdir, writeFile, rename} from 'node:fs/promises';
import {createSeoulClient, normalizeStops} from './seoul.mjs';

const client = createSeoulClient(process.env.SEOUL_BUS_API_KEY);
const items = await client('getBusRouteList', {strSrch: ''});
if (!items.length) throw new Error('No routes returned');
const routes = [];
const stops = {};
for (const r of items) {
  const entries = await client('getStaionByRoute', {busRouteId: r.busRouteId});
  const normalized = normalizeStops(entries);
  if (normalized.length < 2) throw new Error(`Invalid stops: ${r.busRouteId}`);
  routes.push({id: r.busRouteId, name: r.busRouteNm, type: r.routeType, start: r.stStationNm, end: r.edStationNm});
  stops[r.busRouteId] = normalized;
  if (routes.length % 25 === 0) console.log(`Downloaded ${routes.length}/${items.length} routes`);
}
await mkdir('assets', {recursive: true});
await writeFile('assets/seoul_bus.json.tmp', JSON.stringify({updatedAt: new Date().toISOString(), source: '서울특별시 버스정보시스템', routes, stops}));
await rename('assets/seoul_bus.json.tmp', 'assets/seoul_bus.json');
console.log(`Saved ${routes.length} routes`);
