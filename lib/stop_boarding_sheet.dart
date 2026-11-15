import 'package:flutter/material.dart';

import 'domain.dart';

import 'repository.dart';
import 'bus_style.dart';

Future<StopBoarding?> showStopBoardings(BuildContext context, StopPlace place) {
  return showModalBottomSheet<StopBoarding>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .65,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    place.stop.name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text('정류장 ${place.stop.arsId} · 이곳에서 탈 버스를 선택하세요.'),
                ],
              ),
            ),
            Expanded(
              child: place.boardings.isEmpty
                  ? const Center(child: Text('이 정류장에서 시작할 수 있는 경로가 없습니다.'))
                  : ListView.builder(
                      itemCount: place.boardings.length,
                      itemBuilder: (context, i) {
                        final boarding = place.boardings[i];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: busAppearance(boarding.route)
                                .color,
                            child: Icon(
                              Icons.directions_bus,
                              color: busAppearance(boarding.route).foreground,
                            ),
                          ),
                          title: Text('${boarding.route.name}번'),
                          subtitle: Text(
                            '${busAppearance(boarding.route).label} · ${boarding.stop.direction} · 순번 ${boarding.stop.sequence}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pop(context, boarding),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Buses that can be boarded at or near the stop where the previous bus ends.
Future<StopBoarding?> showTransferBoardings(
  BuildContext context,
  BusStop arrival,
  List<TransferPlace> places,
) {
  return showModalBottomSheet<StopBoarding>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Text(
                    '환승할 버스 선택',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${arrival.name} 하차 후 탈 수 있는 버스입니다.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            Expanded(
              child: places.isEmpty
                  ? const Center(child: Text('도착 정류장 근처에서 환승할 수 있는 버스가 없습니다.'))
                  : ListView(
                      children: [
                        for (final place in places) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                            child: Text(
                              place.meters < 1
                                  ? '${place.stop.name} · 같은 정류장'
                                  : '${place.stop.name} · 도보 약 ${place.meters.round()}m',
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          for (final boarding in place.boardings)
                            ListTile(
                              key: ValueKey(
                                'transfer-${boarding.route.id}-${boarding.stop.id}-${boarding.stop.sequence}',
                              ),
                              leading: CircleAvatar(
                                backgroundColor: busAppearance(boarding.route)
                                    .color,
                                child: Icon(
                                  Icons.directions_bus,
                                  color: busAppearance(boarding.route)
                                      .foreground,
                                ),
                              ),
                              title: Text('${boarding.route.name}번'),
                              subtitle: Text(
                                '${busAppearance(boarding.route).label} · ${boarding.stop.direction}'
                                '${place.stop.arsId.isEmpty ? '' : ' · ${place.stop.arsId}'}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(context, boarding),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}
