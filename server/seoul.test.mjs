import test from 'node:test';
import assert from 'node:assert/strict';
import {parseResponse, normalizeStops, createSeoulClient} from './seoul.mjs';
const xml = '<ServiceResult><msgHeader><headerCd>0</headerCd></msgHeader><msgBody><itemList><station>100000001</station><stationNm>서울역&amp;환승센터</stationNm><seq>2</seq><gpsY>37.55</gpsY><gpsX>126.97</gpsX><direction>강남</direction></itemList></msgBody></ServiceResult>';
test('서울 XML의 정류장 좌표, 순서, 엔티티를 변환한다', () => {
  const stops = normalizeStops(parseResponse(xml));
  assert.equal(stops[0].name, '서울역&환승센터');
  assert.equal(stops[0].latitude, 37.55);
  assert.equal(stops[0].sequence, 2);
});
test('인증 오류나 잘못된 응답을 정상 결과로 취급하지 않는다', () => {
  assert.throws(() => parseResponse('<msgHeader><headerCd>7</headerCd></msgHeader>'), /UPSTREAM_ERROR/);
  assert.throws(() => parseResponse('<html>error</html>'), /UPSTREAM_ERROR/);
});
test('잘못된 좌표를 제외하고 노선 순서로 정렬한다', () => {
  assert.deepEqual(normalizeStops([{station: 'a', stationNm: 'A', seq: '1', gpsX: '0', gpsY: '0'}]), []);
});
test('같은 조회를 캐시하고 인증키를 한 번만 인코딩한다', async () => {
  let count = 0;
  const client = createSeoulClient('abc+/=', async (url) => {
    count++;
    assert.equal(url.searchParams.get('serviceKey'), 'abc+/=');
    return new Response(xml);
  });
  await client('getStaionByRoute', {busRouteId: '100000001'});
  await client('getStaionByRoute', {busRouteId: '100000001'});
  assert.equal(count, 1);
});
test('키가 없으면 외부 호출 전에 오류를 반환한다', async () => {
  await assert.rejects(createSeoulClient('')('getBusRouteList', {}), /API_KEY_MISSING/);
});
