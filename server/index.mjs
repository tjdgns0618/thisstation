import http from 'node:http';
import {createSeoulClient, normalizeStops} from './seoul.mjs';

const client = createSeoulClient(process.env.SEOUL_BUS_API_KEY);
const host = process.env.HOST ?? '127.0.0.1';
const port = Number(process.env.PORT ?? 8787);
const allowedOrigins = new Set((process.env.ALLOWED_ORIGINS ?? 'http://localhost:8080,http://127.0.0.1:8080').split(','));
const messages = {API_KEY_MISSING: '서버에 서울 버스 API 인증키가 설정되지 않았습니다.', UPSTREAM_ERROR: '서울 버스 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.'};
const server = http.createServer(async (req, res) => {
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  const origin = req.headers.origin;
  if (origin && !allowedOrigins.has(origin)) { res.writeHead(403); res.end(JSON.stringify({error: '허용되지 않은 요청입니다.'})); return; }
  if (origin) { res.setHeader('Access-Control-Allow-Origin', origin); res.setHeader('Vary', 'Origin'); }
  if (req.method === 'OPTIONS') { res.setHeader('Access-Control-Allow-Methods', 'GET'); res.writeHead(204); res.end(); return; }
  if (req.method !== 'GET') { res.writeHead(405); res.end('{}'); return; }
  try {
    const url = new URL(req.url, 'http://localhost');
    let result;
    if (url.pathname === '/health') result = {ok: true, configured: Boolean(process.env.SEOUL_BUS_API_KEY)};
    else if (url.pathname === '/routes') {
      const query = (url.searchParams.get('query') ?? '').trim();
      if (!/^[0-9가-힣A-Za-z -]{1,20}$/.test(query)) { res.writeHead(400); res.end(JSON.stringify({error: '버스 번호를 입력해 주세요.'})); return; }
      result = (await client('getBusRouteList', {strSrch: query})).map((r) => ({id: r.busRouteId, name: r.busRouteNm, type: r.routeType, start: r.stStationNm, end: r.edStationNm}));
    } else if (/^\/routes\/\d{9}\/stops$/.test(url.pathname)) {
      result = normalizeStops(await client('getStaionByRoute', {busRouteId: url.pathname.split('/')[2]}));
    } else { res.writeHead(404); res.end('{}'); return; }
    res.end(JSON.stringify(result));
  } catch (error) {
    res.writeHead(error.message === 'API_KEY_MISSING' ? 503 : 502);
    res.end(JSON.stringify({error: messages[error.message] ?? messages.UPSTREAM_ERROR}));
  }
});
server.listen(port, host, () => console.log(`서울 버스 개발 API: http://${host}:${port} (인증키 ${process.env.SEOUL_BUS_API_KEY ? '설정됨' : '미설정'})`));
