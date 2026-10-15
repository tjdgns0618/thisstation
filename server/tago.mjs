export function parseTago(body) {
  const gateway = body?.OpenAPI_ServiceResponse?.cmmMsgHeader;
  if (gateway) throw new Error(`TAGO_GATEWAY_${gateway.returnReasonCode ?? gateway.errMsg ?? 'ERROR'}`);
  const response = body?.response;
  if (String(response?.header?.resultCode) !== '00') throw new Error(`TAGO_ERROR_${response?.header?.resultCode ?? 'INVALID_RESPONSE'}`);
  const value = response.body?.items?.item;
  return {items: value == null || value === '' ? [] : Array.isArray(value) ? value : [value], total: Number(response.body?.totalCount ?? 0)};
}

export function createTagoClient(key, fetcher = fetch) {
  return async (operation, params = {}) => {
    if (!key) throw new Error('TAGO_KEY_MISSING');
    const url = new URL(`https://apis.data.go.kr/1613000/BusRouteInfoInqireService/${operation}`);
    url.search = new URLSearchParams({serviceKey: key, _type: 'json', ...params});
    for (let attempt = 0; ; attempt++) {
      try {
        const response = await fetcher(url, {signal: AbortSignal.timeout(20000)});
        if (!response.ok) throw new Error(`TAGO_HTTP_${response.status}`);
        return parseTago(await response.json());
      } catch (error) {
        if (attempt >= 2 || /LIMIT|_22$|_30$|_31$|_403$|_401$|_MISSING$/.test(error.message)) throw error;
        await new Promise(resolve => setTimeout(resolve, 1000 * (attempt + 1)));
      }
    }
  };
}

export function normalizeTago(city, route, rows) {
  if (city.citycode == null || route.routeid == null || route.routeno == null || rows.some(s => s.nodeid == null)) throw new Error('TAGO_MISSING_ID');
  const cityId = String(city.citycode);
  const sorted = [...rows].sort((a, b) => Number(a.nodeord) - Number(b.nodeord));
  const ordinalOffset = Number(sorted[0]?.nodeord) === 0 ? 1 : 0;
  const stops = sorted.map(s => ({
    id: `tago:${cityId}:${s.nodeid}`, name: s.nodenm, sequence: Number(s.nodeord) + ordinalOffset,
    direction: String(s.updowncd) === '1' ? `${route.startnodenm || '기점'} 방면 · 하행` : String(s.updowncd) === '0' ? `${route.endnodenm || '종점'} 방면 · 상행` : `${route.startnodenm || '기점'} → ${route.endnodenm || '종점'} · 노선 순서`,
    latitude: Number(s.gpslati), longitude: Number(s.gpslong), arsId: String(s.nodeno ?? s.nodeid),
  }));
  if (stops.length < 2 || stops.some(s => !s.name || !Number.isInteger(s.sequence) || s.sequence < 1 || !Number.isFinite(s.latitude) || !Number.isFinite(s.longitude) || s.latitude < 33 || s.latitude > 39 || s.longitude < 124 || s.longitude > 132)) throw new Error('TAGO_INVALID_ROUTE');
  for (let i = 1; i < stops.length; i++) if (stops[i].sequence <= stops[i - 1].sequence) throw new Error('TAGO_DUPLICATE_SEQUENCE');
  return {route: {id: `tago:${cityId}:${route.routeid}`, name: String(route.routeno), type: String(route.routetp ?? ''), start: route.startnodenm ?? stops[0].name, end: route.endnodenm ?? stops.at(-1).name}, stops};
}
