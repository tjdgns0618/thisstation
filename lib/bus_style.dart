import 'package:flutter/material.dart';

import 'domain.dart';
import 'repository.dart';

class BusAppearance {
  final String label;
  final Color color;
  const BusAppearance(this.label, this.color);
  Color get foreground =>
      color.computeLuminance() > .42 ? const Color(0xFF172B29) : Colors.white;
}

const _blue = Color(0xFF2465D6);
const _green = Color(0xFF25844A);
const _red = Color(0xFFD33E36);
const _yellow = Color(0xFFF6C543);
const _neutral = Color(0xFF607078);

BusAppearance busAppearance(BusRoute route) {
  if (route.id.startsWith('demo-')) return const BusAppearance('체험', _neutral);
  if (route.id.startsWith('gj:')) {
    // Gwangju BIS LINE_KIND; these codes differ from Seoul routeType.
    return switch (route.type) {
      '1' => const BusAppearance('급행', _red),
      '2' => const BusAppearance('간선', _yellow),
      '3' => const BusAppearance('지선', _green),
      '4' => const BusAppearance('마을', Color(0xFF6262A6)),
      '5' => const BusAppearance('공항', Color(0xFF007DAA)),
      '6' => const BusAppearance('광역', _red),
      '8' => const BusAppearance('직행', _red),
      _ => const BusAppearance('버스', _neutral),
    };
  }
  if (!route.id.startsWith('tago:')) {
    return switch (route.type) {
      '1' => const BusAppearance('공항', Color(0xFF007DAA)),
      '2' => const BusAppearance('마을', _green),
      '3' || '15' => BusAppearance(route.type == '15' ? '심야' : '간선', _blue),
      '4' => const BusAppearance('지선', _green),
      '5' => const BusAppearance('순환', _yellow),
      '6' => const BusAppearance('광역', _red),
      '7' => const BusAppearance('인천', _neutral),
      '8' => const BusAppearance('경기', _neutral),
      _ => const BusAppearance('버스', _neutral),
    };
  }
  // TAGO supplies textual types, not the city-specific numeric code tables.
  return switch (route.type.trim()) {
    '간선버스' => const BusAppearance('간선', _blue),
    '지선버스' => const BusAppearance('지선', _green),
    '마을버스' => const BusAppearance('마을', _green),
    '순환버스' => const BusAppearance('순환', _yellow),
    '광역버스' || '직행좌석버스' => const BusAppearance('광역', _red),
    '급행버스' => const BusAppearance('급행', _red),
    '광역급행버스' => const BusAppearance('광역급행', Color(0xFF007DAA)),
    '공항버스' => const BusAppearance('공항', Color(0xFF007DAA)),
    // Only regions with a known general-bus convention get that colour.
    '일반버스' when route.id.startsWith('tago:21:') => const BusAppearance(
      '일반',
      _blue,
    ),
    '일반버스' when route.id.startsWith('tago:31') => const BusAppearance(
      '일반',
      _green,
    ),
    '일반버스' => const BusAppearance('일반', _neutral),
    '좌석버스' || '농어촌(좌석)버스' => const BusAppearance('좌석', _neutral),
    '농어촌(일반)버스' => const BusAppearance('농어촌', _neutral),
    '시외버스' => const BusAppearance('시외', _neutral),
    _ => const BusAppearance('버스', _neutral),
  };
}

class RouteBadge extends StatelessWidget {
  final BusRoute route;
  final bool compact;
  final String? text;
  const RouteBadge(this.route, {super.key, this.compact = false, this.text});
  @override
  Widget build(BuildContext context) {
    final appearance = busAppearance(route);
    return Tooltip(
      message: '${appearance.label} · ${route.name}',
      child: Container(
        constraints: BoxConstraints(maxWidth: compact ? 112 : 240),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 13,
          vertical: compact ? 5 : 7,
        ),
        decoration: BoxDecoration(
          color: appearance.color,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Text(
          text ?? route.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: appearance.foreground,
            fontSize: compact ? 12 : 18,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class StopRouteBadges extends StatelessWidget {
  final StopPlace place;
  const StopRouteBadges(this.place, {super.key});
  @override
  Widget build(BuildContext context) {
    final routes = {
      for (final boarding in place.boardings) boarding.route.id: boarding.route,
    }.values.toList();
    routes.sort((a, b) => a.name.compareTo(b.name));
    if (routes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...routes.take(4).map((route) => RouteBadge(route, compact: true)),
          if (routes.length > 4)
            Text('+${routes.length - 4}', style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
