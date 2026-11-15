import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'bus_style.dart';
import 'domain.dart';

/// "같은 정류장" or the straight-line walk between two stops.
String transferWalkLabel(BusStop from, BusStop to) {
  if (from.id == to.id) return '같은 정류장에서 환승';
  final meters = distanceMeters(
    from.latitude,
    from.longitude,
    to.latitude,
    to.longitude,
  );
  return meters < 10 ? '같은 정류장에서 환승' : '도보 약 ${meters.round()}m';
}

/// Every bus of a trip as a chip: done, riding now, or waiting.
class LegSteps extends StatelessWidget {
  final List<BusRoute> routes;
  final int current;
  const LegSteps(this.routes, {super.key, required this.current});
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (i, route) in routes.indexed) ...[
        if (i > 0)
          const Icon(Icons.arrow_forward_rounded, size: 14, color: graphite),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: i == current
                ? lime
                : i < current
                ? parchment
                : Colors.white,
            border: i > current ? Border.all(color: ash) : null,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (i < current)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(Icons.check_rounded, size: 14, color: graphite),
                )
              else
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: busAppearance(route).color,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                i == current
                    ? '${route.name} 현재 탑승'
                    : i < current
                    ? route.name
                    : '${route.name} 대기',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: i == current ? FontWeight.w600 : FontWeight.w500,
                  color: i < current ? graphite : ink,
                ),
              ),
            ],
          ),
        ),
      ],
    ],
  );
}

/// Remaining stops inside a ring that shrinks with the remaining distance.
class RemainingRing extends StatelessWidget {
  final int remaining;
  final double ratio;
  final Color color;
  const RemainingRing({
    super.key,
    required this.remaining,
    required this.ratio,
    this.color = lime,
  });
  @override
  Widget build(BuildContext context) => Semantics(
    label: '남은 거리 ${(ratio * 100).round()}퍼센트',
    child: SizedBox.square(
      dimension: 92,
      child: CustomPaint(
        painter: _RingPainter(ratio.clamp(0, 1).toDouble(), color),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$remaining',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Text(
                '정류장',
                style: TextStyle(color: Colors.white70, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  final double ratio;
  final Color color;
  _RingPainter(this.ratio, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final ring = rect.deflate(6);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..color = Colors.white24;
    canvas.drawOval(ring, paint);
    if (ratio <= 0) return;
    paint
      ..color = color
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(ring, -math.pi / 2, 2 * math.pi * ratio, false, paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.ratio != ratio || old.color != color;
}

/// Stops of the bus being ridden, from just behind the current stop.
class StopTimeline extends StatelessWidget {
  final List<BusStop> stops;
  final int current;

  /// The bus to board after the last stop, if this stop is a transfer.
  final BusRoute? nextRoute;
  const StopTimeline({
    super.key,
    required this.stops,
    required this.current,
    this.nextRoute,
  });
  @override
  Widget build(BuildContext context) {
    final start = current > 1 ? current - 1 : 0;
    final last = stops.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (start > 0)
          Padding(
            padding: const EdgeInsets.only(left: 44, bottom: 4),
            child: Text(
              '지난 정류장 $start개',
              style: const TextStyle(color: graphite, fontSize: 12),
            ),
          ),
        for (var i = start; i <= last; i++)
          _TimelineRow(
            stop: stops[i],
            done: i < current,
            current: i == current,
            end: i == last,
            lineAbove: i > start ? (i <= current ? ink : ash) : null,
            lineBelow: i < last ? (i < current ? ink : ash) : null,
            nextRoute: i == last ? nextRoute : null,
          ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final BusStop stop;
  final bool done, current, end;
  final Color? lineAbove, lineBelow;
  final BusRoute? nextRoute;
  const _TimelineRow({
    required this.stop,
    required this.done,
    required this.current,
    required this.end,
    required this.lineAbove,
    required this.lineBelow,
    required this.nextRoute,
  });

  Widget _node() {
    if (current) {
      return Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(color: lime, shape: BoxShape.circle),
        child: const Icon(Icons.directions_bus_rounded, size: 18, color: ink),
      );
    }
    if (end) {
      return Container(
        width: 22,
        height: 22,
        decoration: const BoxDecoration(color: ink, shape: BoxShape.circle),
        child: Center(
          child: Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: lime,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: done ? ink : Colors.white,
        shape: BoxShape.circle,
        border: done ? null : Border.all(color: ash, width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget line(Color? color) => Expanded(
      child: Container(width: 3, color: color ?? Colors.transparent),
    );
    final label = end
        ? Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              nextRoute == null ? '하차 지점' : '환승 지점',
              style: const TextStyle(
                color: lime,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        : null;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 36,
            child: Column(
              children: [line(lineAbove), _node(), line(lineBelow)],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: EdgeInsets.symmetric(
                horizontal: end || current ? 14 : 4,
                vertical: 10,
              ),
              decoration: end || current
                  ? BoxDecoration(
                      color: parchment,
                      borderRadius: BorderRadius.circular(18),
                    )
                  : null,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.name,
                          style: TextStyle(
                            fontSize: end || current ? 17 : 15,
                            fontWeight: end || current
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: done ? graphite : ink,
                          ),
                        ),
                        if (current)
                          const Text(
                            '현재 위치 근처',
                            style: TextStyle(fontSize: 12, color: graphite),
                          ),
                        if (end && nextRoute != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                RouteBadge(
                                  nextRoute!,
                                  compact: true,
                                  text: '${nextRoute!.name}번',
                                ),
                                const SizedBox(width: 2),
                                const Text(
                                  '으로 환승',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: graphite,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  ?label,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One bus of a planned trip: a route-coloured rail from boarding to alighting.
class LegBlock extends StatelessWidget {
  final Journey leg;
  final bool last;
  const LegBlock(this.leg, {super.key, required this.last});
  @override
  Widget build(BuildContext context) {
    final color = busAppearance(leg.route).color;
    Widget dot() => Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 4),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                const SizedBox(height: 30),
                dot(),
                Expanded(child: Container(width: 4, color: color)),
                dot(),
                const SizedBox(height: 8),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    RouteBadge(
                      leg.route,
                      compact: true,
                      text: '${leg.route.name}번',
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${leg.stops.first.direction.isEmpty ? '' : '${leg.stops.first.direction} · '}${leg.stops.length - 1}개 정류장 이동',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: graphite, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  '탑승',
                  style: TextStyle(color: graphite, fontSize: 12),
                ),
                Text(
                  leg.stops.first.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  last ? '하차' : '환승 하차',
                  style: const TextStyle(color: graphite, fontSize: 12),
                ),
                Text(
                  leg.stops.last.name,
                  style: TextStyle(
                    fontSize: last ? 20 : 16,
                    fontWeight: last ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
