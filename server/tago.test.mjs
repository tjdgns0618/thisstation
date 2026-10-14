import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseTago, normalizeTago, createTagoClient} from './tago.mjs';

test('TAGO handles single items and explicitly rejects denied access', () => {
  assert.deepEqual(parseTago({response:{header:{resultCode:'00'}, body:{items:{item:{citycode:25}},totalCount:1}}}).items, [{citycode:25}]);
  assert.throws(() => parseTago({response:{header:{resultCode:'30'}}}), /TAGO_ERROR_30/);
});
test('TAGO namespaces city IDs and preserves both directions on a loop', () => {
  const route = {routeid:'R1',routeno:'1',startnodenm:'동일기점',endnodenm:'동일기점'};
  const rows = [1,2,3,4].map(i => ({nodeid:'S1',nodenm:'정류장',nodeord:i,updowncd:i<3?0:1,gpslati:36.35,gpslong:127.38}));
  const a=normalizeTago({citycode:25},route,rows), b=normalizeTago({citycode:26},route,rows);
  assert.notEqual(a.route.id,b.route.id);
  assert.notEqual(a.stops[0].id,b.stops[0].id);
  assert.notEqual(a.stops[0].direction,a.stops[3].direction);
  assert.equal(a.stops[0].id,a.stops[3].id);
  assert.throws(() => normalizeTago({citycode:25}, route, [rows[0], rows[0]]), /DUPLICATE_SEQUENCE/);
});
test('TAGO rejects transport errors without exposing credentials', async () => {
  const client=createTagoClient('private-test-key',async()=>({ok:false,status:403}));
  await assert.rejects(client('getCtyCodeList'), {message:'TAGO_HTTP_403'});
});
