import {test} from 'node:test';
import assert from 'node:assert/strict';
import {normalizeGwangjuRoute} from './gwangju.mjs';

test('Gwangju preserves occurrence order and splits at the official terminal flag', () => {
  const rows = [
    {BUSSTOP_ID: 1, BUSSTOP_NAME: '기점', SEQ: 1, RETURN_FLAG: 2},
    {BUSSTOP_ID: 2, BUSSTOP_NAME: '종점', SEQ: 6, RETURN_FLAG: 3},
    {BUSSTOP_ID: 1, BUSSTOP_NAME: '기점', SEQ: 11, RETURN_FLAG: 4},
  ].map(s => ({...s, LATITUDE: 35.16, LONGITUDE: 126.85}));
  const result = normalizeGwangjuRoute({LINE_ID: 1, LINE_NAME: '순환01', LINE_KIND: 1}, rows, [{BUSSTOP_ID: 1, ARS_ID: '1234'}]);
  assert.equal(result.route.id, 'gj:1');
  assert.equal(result.stops[0].id, result.stops[2].id);
  assert.deepEqual(result.stops.map(s => s.sequence), [1, 6, 11]);
  assert.equal(result.stops[0].direction, result.stops[1].direction);
  assert.notEqual(result.stops[1].direction, result.stops[2].direction);
  assert.equal(result.stops[0].arsId, '1234');
});

test('Gwangju rejects invalid coordinates rather than shipping a broken route', () => {
  assert.throws(() => normalizeGwangjuRoute({LINE_ID: 1}, [{SEQ: 1, BUSSTOP_NAME: 'A', LATITUDE: 0, LONGITUDE: 0}], []));
});

test('Gwangju rejects missing coordinates and duplicate sequence numbers', () => {
  const route = {LINE_ID: 239, LINE_NAME: '1001', LINE_KIND: 8};
  const stop = {BUSSTOP_ID: 1, BUSSTOP_NAME: '기점', SEQ: 1, LATITUDE: 35.16, LONGITUDE: 126.85};
  assert.throws(() => normalizeGwangjuRoute(route, [stop, {...stop, SEQ: 2, LATITUDE: undefined}], []));
  assert.throws(() => normalizeGwangjuRoute(route, [stop, stop], []));
});
