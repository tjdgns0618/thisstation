const decode = (s) => s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&');
export function parseResponse(xml) {
  const fields = (s) => Object.fromEntries([...s.matchAll(/<([\w]+)>([^]*?)<\/\1>/g)].map((m) => [m[1], decode(m[2]).trim()]));
  const header = fields(xml.match(/<msgHeader>([^]*?)<\/msgHeader>/)?.[1] ?? '');
  if (header.headerCd !== '0') throw new Error(header.headerCd === '4' ? 'NO_RESULTS' : 'UPSTREAM_ERROR');
  return [...xml.matchAll(/<itemList>([^]*?)<\/itemList>/g)].map((m) => fields(m[1]));
}
export function normalizeStops(items) {
  return items.map((s) => ({id: s.station, name: s.stationNm, sequence: Number(s.seq), direction: s.direction,
    latitude: Number(s.gpsY), longitude: Number(s.gpsX), arsId: s.arsId ?? s.stationNo ?? ''}))
    .filter((s) => s.id && s.name && Number.isInteger(s.sequence) && s.sequence > 0 && s.latitude > 33 && s.latitude < 39 && s.longitude > 124 && s.longitude < 132)
    .sort((a, b) => a.sequence - b.sequence);
}
export function createSeoulClient(key, fetcher = fetch) {
  const cache = new Map();
  return async (operation, params) => {
    if (!key) throw new Error('API_KEY_MISSING');
    const cacheKey = JSON.stringify([operation, params]);
    const old = cache.get(cacheKey);
    if (old && old.expires > Date.now()) return old.data;
    // Seoul's documented upstream currently exposes this service over HTTP.
    // Serve this proxy over HTTPS for production clients.
    const url = new URL(`http://ws.bus.go.kr/api/rest/busRouteInfo/${operation}`);
    url.search = new URLSearchParams({serviceKey: key, ...params}).toString();
    const response = await fetcher(url, {signal: AbortSignal.timeout(10000)});
    if (!response.ok) throw new Error('UPSTREAM_ERROR');
    let data;
    try { data = parseResponse(await response.text()); }
    catch (error) { if (error.message === 'NO_RESULTS') data = []; else throw error; }
    if (cache.size >= 300) cache.delete(cache.keys().next().value);
    cache.set(cacheKey, {data, expires: Date.now() + 5 * 60 * 1000});
    return data;
  };
}
