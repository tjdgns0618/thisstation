import {mkdir, readFile, writeFile, rename, readdir, stat, open, unlink} from 'node:fs/promises';
import {createTagoClient, normalizeTago} from './tago.mjs';

await mkdir('.tools/tago-cache', {recursive: true});
const lockPath = '.tools/tago-collector.lock';
try {
  const existingPid = Number(await readFile(lockPath, 'utf8'));
  let alive = false;
  try { process.kill(existingPid, 0); alive = true; } catch (error) { if (error.code !== 'ESRCH') alive = true; }
  if (alive) throw new Error('TAGO_COLLECTOR_ALREADY_RUNNING');
  await unlink(lockPath);
} catch (error) { if (error.code !== 'ENOENT') throw error; }
const lock = await open(lockPath, 'wx');
await lock.writeFile(String(process.pid));
await lock.close();
// A stopped process leaves its PID; the next run removes only a confirmed stale lock.
const dayOf = date => new Intl.DateTimeFormat('en-CA', {timeZone: 'Asia/Seoul', year:'numeric', month:'2-digit', day:'2-digit'}).format(date);
const day = dayOf(new Date());
const limit = Number(process.env.TAGO_REQUEST_LIMIT ?? 8500);
let budget;
try { budget = JSON.parse(await readFile('.tools/tago-budget.json', 'utf8')); } catch {}
if (!budget || budget.day !== day) {
  let existing = 0;
  for (const filename of await readdir('.tools/tago-cache')) {
    if (dayOf((await stat(`.tools/tago-cache/${filename}`)).mtime) === day) existing++;
  }
  // Initial migration reserves 500 calls for retries and earlier probes not recorded.
  budget = {day, used: existing + (existing ? 500 : 0)};
}
let budgetWrites = Promise.resolve();
const request = createTagoClient(process.env.TAGO_BUS_API_KEY, async (url, options) => {
  if (budget.used >= limit) throw new Error('TAGO_REQUEST_LIMIT');
  budget.used++;
  const snapshot = JSON.stringify(budget);
  budgetWrites = budgetWrites.then(async () => {
    await writeFile('.tools/tago-budget.json.tmp', snapshot);
    await rename('.tools/tago-budget.json.tmp', '.tools/tago-budget.json');
  });
  await budgetWrites;
  return fetch(url, options);
});
async function cached(operation, params) {
  const filename = `.tools/tago-cache/${operation}-${Object.values(params).map(encodeURIComponent).join('-')}.json`;
  try { return JSON.parse(await readFile(filename, 'utf8')); } catch {}
  const result = await request(operation, params);
  await writeFile(filename, JSON.stringify(result));
  await new Promise(resolve => setTimeout(resolve, 150));
  return result;
}
async function all(operation, params) {
  const rows = [];
  for (let page = 1; ; page++) {
    const result = await cached(operation, {...params, pageNo: String(page), numOfRows: '1000'});
    rows.push(...result.items);
    if (rows.length >= result.total || !result.items.length) return rows;
  }
}
const cities = (await cached('getCtyCodeList', {})).items;
if (!cities.length) throw new Error('TAGO_NO_CITIES');
const catalog = JSON.parse(await readFile('assets/regions.json', 'utf8')).filter(r => r.name === 'seoul' || r.name === 'gwangju');
const cityStatuses = [];
async function recordCity(city, reported, accepted, rejected) {
  cityStatuses.push({code: String(city.citycode), label: String(city.cityname), reported, accepted, rejected});
  await writeFile('.tools/tago-city-status.json.tmp', JSON.stringify(cityStatuses));
  await rename('.tools/tago-city-status.json.tmp', '.tools/tago-city-status.json');
}
const provinces = {'31':'경기','32':'강원','33':'충북','34':'충남','35':'전북','36':'전남','37':'경북','38':'경남','39':'제주'};
for (const city of cities) {
  if (String(city.citycode) === '11' || String(city.citycode) === '24' || /서울|광주광역/.test(city.cityname)) continue;
  const rows = await all('getRouteNoList', {cityCode: String(city.citycode)});
  const routes = [], stops = {}, rejected = [];
  let cursor = 0;
  async function collectRoute() {
    while (cursor < rows.length) {
    const row = rows[cursor++];
    try {
      const entries = await all('getRouteAcctoThrghSttnList', {cityCode: String(city.citycode), routeId: String(row.routeid)});
      const result = normalizeTago(city, row, entries);
      routes.push(result.route); stops[result.route.id] = result.stops;
    } catch (error) {
      if (/LIMIT|_22$|_30$|_31$|_403$|_401$|_MISSING$/.test(error.message)) throw error;
      rejected.push({id: String(row.routeid), reason: error.message});
    }
    }
  }
  await Promise.all(Array.from({length: 4}, collectRoute));
  routes.sort((a, b) => a.id.localeCompare(b.id));
  await recordCity(city, rows.length, routes.length, rejected.length);
  if (!routes.length) { console.log(`${city.cityname}: no usable routes`); continue; }
  const name = `tago_${city.citycode}`;
  const points = [...new Map(Object.values(stops).flat().map(s => [s.id, s])).values()];
  const median = key => {
    const values = points.map(s => s[key]).sort((a,b) => a-b);
    return values[Math.floor(values.length / 2)];
  };
  const province = String(city.citycode).length > 2 ? provinces[String(city.citycode).slice(0,2)] : '';
  const region = {name, label: `${province ? province + ' ' : ''}${city.cityname}`, asset: name, latitude: median('latitude'), longitude: median('longitude'), source: '국토교통부 TAGO', routeCount: routes.length, rejectedCount: rejected.length};
  const data = {updatedAt: new Date().toISOString(), source: region.source, routes, stops, rejected};
  await writeFile(`assets/${name}.json.tmp`, JSON.stringify(data));
  await rename(`assets/${name}.json.tmp`, `assets/${name}.json`);
  catalog.push(region);
  console.log(`${city.cityname}: ${routes.length} routes, ${rejected.length} excluded`);
  await writeFile('assets/regions.json.tmp', JSON.stringify(catalog));
  await rename('assets/regions.json.tmp', 'assets/regions.json');
}
await writeFile('.tools/tago-complete.json', JSON.stringify({completedAt: new Date().toISOString(), regions: catalog.length, processedCities: cityStatuses.length}));
console.log(`Ready: ${catalog.length} regions. API-supported cities only; verify coverage before release.`);
