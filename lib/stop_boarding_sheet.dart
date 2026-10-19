import 'package:flutter/material.dart';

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
                      fontWeight: FontWeight.bold,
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
