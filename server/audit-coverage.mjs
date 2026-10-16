import {readFile, writeFile} from 'node:fs/promises';
const regions = JSON.parse(await readFile('assets/regions.json', 'utf8'));
const ids = new Set();
const coverage = [];
const excludedRoutes = [];
for (const region of regions) {
  const data = JSON.parse(await readFile(`assets/${region.asset}.json`, 'utf8'));
  for (const rejected of data.rejected ?? []) {
    const cell = value => String(value ?? '').replaceAll('|', '\\|').replace(/[\r\n]/g, ' ');
    excludedRoutes.push(`| ${cell(region.label)} | ${cell(rejected.id)} | ${cell(rejected.reason)} |`);
  }
  if (!data.routes.length) throw new Error(`Empty region: ${region.name}`);
  let occurrences = 0;
  for (const route of data.routes) {
    if (ids.has(route.id)) throw new Error('Cross-region route collision');
    ids.add(route.id);
    const stops = data.stops[route.id];
    if (!stops || stops.length < 2) throw new Error('Missing stops');
    for (let i = 0; i < stops.length; i++) {
      const s = stops[i];
      if (!s.id || !s.name || !Number.isFinite(s.latitude) || !Number.isFinite(s.longitude) || s.latitude < 33 || s.latitude > 39 || s.longitude < 124 || s.longitude > 132) throw new Error('Invalid stop');
      if (i && s.sequence <= stops[i - 1].sequence) throw new Error('Invalid occurrence order');
    }
    occurrences += stops.length;
  }
  coverage.push({label: region.label, routes: data.routes.length, occurrences, excluded: data.rejected?.length ?? 0});
}
const total = coverage.reduce((a,r) => a+r.routes,0);
let statuses = [], cities = [], completed = false;
try { statuses = JSON.parse(await readFile('.tools/tago-city-status.json', 'utf8')); } catch {}
try { cities = JSON.parse(await readFile('.tools/tago-cache/getCtyCodeList-.json', 'utf8')).items.filter(c => String(c.citycode) !== '11' && String(c.citycode) !== '24'); } catch {}
try { completed = Boolean(JSON.parse(await readFile('.tools/tago-complete.json', 'utf8')).completedAt); } catch {}
const processed = new Set(statuses.map(s => String(s.code)));
const pending = cities.filter(c => !processed.has(String(c.citycode)));
if (completed && (!cities.length || pending.length)) throw new Error('Completion marker does not match processed city list');
for (const status of statuses.filter(s => s.accepted > 0)) {
  if (!regions.some(r => r.name === `tago_${status.code}`)) throw new Error('Processed city missing from published region catalog');
}
const unavailable = statuses.filter(s => !s.accepted);
const statusText = completed ? 'TAGO 도시 목록 전체의 수집 처리를 마쳤습니다. 다만 아래 미제공 지역과 제외 노선은 사용할 수 없습니다.' : `TAGO 추가 수집 중입니다. 아직 처리하지 않은 지역은 ${pending.length}개입니다.`;
const lines = ['# 현재 APK 데이터 범위', '', `검증 시각: ${new Date().toISOString()}`, '', `${regions.length}개 지역, ${total}개 노선. ${statusText} 제외 노선은 API 응답 오류·좌표·정류장 순서 문제 때문에 포함하지 않았습니다. 실제 버스에서의 하차 알림 검증은 별도로 필요합니다.`, '', '| 지역 | 노선 | 정류장 경유 횟수 | 제외 노선 |', '|---|---:|---:|---:|', ...coverage.map(r => `| ${r.label} | ${r.routes} | ${r.occurrences} | ${r.excluded} |`), '', '## API 미제공 또는 전부 제외된 지역', '', '| 지역 | API 노선 수 | 제외 노선 수 |', '|---|---:|---:|', ...unavailable.map(r => `| ${r.label} (${r.code}) | ${r.reported} | ${r.rejected} |`), '', '## 아직 수집하지 않은 지역', '', ...pending.map(c => `- ${c.cityname} (${c.citycode})`)];
if (!pending.length) lines.push('- 없음');
lines.push('', '## 제외 노선 상세', '', '| 지역 | 원본 노선 ID | 제외 사유 |', '|---|---|---|', ...excludedRoutes);
await writeFile('docs/COVERAGE.md', lines.join('\n')+'\n');
console.log(JSON.stringify({regions: regions.length, routes: total, excluded: coverage.reduce((a,r)=>a+r.excluded,0), unavailable: unavailable.length, pending: pending.length, completed}));
