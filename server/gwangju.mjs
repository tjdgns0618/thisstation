export function normalizeGwangjuRoute(route, rows, mapRows) {
  const ars = new Map(mapRows.map(s => [String(s.BUSSTOP_ID), String(s.ARS_ID ?? '')]));
  const ordered = [...rows].sort((a, b) => Number(a.SEQ) - Number(b.SEQ));
  let returning = false;
  const turn = ordered.find(s => Number(s.RETURN_FLAG) === 3);
  const outbound = turn?.BUSSTOP_NAME ?? route.DIR_UP_NAME;
  const inbound = ordered[0]?.BUSSTOP_NAME ?? route.DIR_DOWN_NAME;
  const stops = ordered.map(s => {
    const direction = returning ? `${inbound} 방면 · 복귀` : `${outbound} 방면 · 출발`;
    if (Number(s.RETURN_FLAG) === 3) returning = true;
    return {id: `gj:${s.BUSSTOP_ID}`, name: s.BUSSTOP_NAME, sequence: Number(s.SEQ), direction,
      latitude: Number(s.LATITUDE), longitude: Number(s.LONGITUDE), arsId: ars.get(String(s.BUSSTOP_ID)) ?? ''};
  });
  if (!route.LINE_NAME || !route.LINE_ID || stops.length < 2 || new Set(stops.map(s => s.sequence)).size !== stops.length || stops.some(s => !s.name || !Number.isInteger(s.sequence) || s.sequence < 1 || !Number.isFinite(s.latitude) || !Number.isFinite(s.longitude) || s.latitude < 33 || s.latitude > 39 || s.longitude < 124 || s.longitude > 132)) {
    throw new Error(`Invalid Gwangju route: ${route.LINE_ID}`);
  }
  return {route: {id: `gj:${route.LINE_ID}`, name: route.LINE_NAME, type: String(route.LINE_KIND), start: stops[0].name, end: outbound}, stops};
}
