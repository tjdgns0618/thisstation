import {readFile, writeFile} from 'node:fs/promises';
const regions = JSON.parse(await readFile('assets/regions.json', 'utf8'));
const ids = new Set();
const coverage = [];
for (const region of regions) {
  const data = JSON.parse(await readFile(`assets/${region.asset}.json`, 'utf8'));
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
const lines = ['# 현재 APK 데이터 범위', '', `검증 시각: ${new Date().toISOString()}`, '', `${regions.length}개 지역, ${total}개 노선. TAGO 추가 수집 중이며 모든 전국 지역의 수집이 완료된 상태는 아닙니다. 제외 노선은 API 응답 오류·좌표·정류장 순서 문제 때문에 포함하지 않았습니다. 실제 버스에서의 하차 알림 검증은 별도로 필요합니다.`, '', '| 지역 | 노선 | 정류장 경유 횟수 | 제외 노선 |', '|---|---:|---:|---:|', ...coverage.map(r => `| ${r.label} | ${r.routes} | ${r.occurrences} | ${r.excluded} |`)];
await writeFile('docs/COVERAGE.md', lines.join('\n')+'\n');
console.log(JSON.stringify({regions: regions.length, routes: total, excluded: coverage.reduce((a,r)=>a+r.excluded,0)}));
