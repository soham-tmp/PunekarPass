import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../core/geo.dart';
import '../data/network.dart';
import '../planner/models.dart';
import '../theme.dart';

// ---------------------------------------------------------------- Map
class BaseMap extends StatelessWidget {
  final MapController? controller;
  final LatLng center;
  final double zoom;
  final CameraFit? fit;
  final List<Widget> layers;
  final void Function(LatLng)? onTap;
  final bool interactive;

  const BaseMap({
    super.key,
    this.controller,
    this.center = puneCenter,
    this.zoom = 12,
    this.fit,
    this.layers = const [],
    this.onTap,
    this.interactive = true,
  });

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        initialCameraFit: fit,
        minZoom: 9,
        maxZoom: 18,
        backgroundColor: const Color(0xFFEDEBE6),
        onTap: onTap == null ? null : (_, p) => onTap!(p),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: AppConfig.userAgentPackage,
          maxNativeZoom: 19,
          tileBuilder: (context, tile, _) => ColorFiltered(colorFilter: _soften, child: tile),
        ),
        ...layers,
        const Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: EdgeInsets.all(4),
            child: Text('© OpenStreetMap contributors',
                style: TextStyle(fontSize: 9, color: Color(0xAA333333), backgroundColor: Color(0x99FFFFFF))),
          ),
        ),
      ],
    );
  }
}

/// Desaturate + lighten OSM tiles so transit lines pop.
const _soften = ColorFilter.matrix(<double>[
  0.55, 0.30, 0.08, 0, 38, //
  0.20, 0.65, 0.08, 0, 38, //
  0.20, 0.30, 0.43, 0, 38, //
  0, 0, 0, 1, 0,
]);

/// Metro network overlay (all three lines + stations).
List<Widget> metroLayers({bool labels = false, double opacity = 1}) {
  final net = Network.I;
  return [
    PolylineLayer(polylines: [
      for (final l in net.lines)
        Polyline(points: l.shape, color: l.color.withValues(alpha: opacity), strokeWidth: 5, borderColor: Colors.white, borderStrokeWidth: 1.5),
    ]),
    MarkerLayer(markers: [
      for (final s in net.stations)
        Marker(
          point: s.pos,
          width: labels ? 120 : 14,
          height: labels ? 34 : 14,
          child: labels
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  _dot(PP.lineColor(s.line)),
                  Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: PP.ink, shadows: [Shadow(color: Colors.white, blurRadius: 3)])),
                ])
              : _dot(PP.lineColor(s.line)),
        ),
    ]),
  ];
}

Widget _dot(Color c) => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: c, width: 3)),
    );

Marker pinMarker(LatLng p, {Color color = PP.pink, IconData icon = Icons.place_rounded, double size = 38}) => Marker(
      point: p,
      width: size,
      height: size,
      alignment: Alignment.topCenter,
      child: Icon(icon, color: color, size: size, shadows: const [Shadow(color: Colors.black26, blurRadius: 6)]),
    );

Marker originMarker(LatLng p) => Marker(
      point: p,
      width: 22,
      height: 22,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF2563EB),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: PP.shadow(0.25),
        ),
      ),
    );

/// Polylines for an itinerary (walk dotted, transit coloured).
List<Widget> itineraryLayers(Itinerary it, {Map<int, List<LatLng>> walkPaths = const {}}) {
  final lines = <Polyline>[];
  final markers = <Marker>[];
  for (var i = 0; i < it.legs.length; i++) {
    final l = it.legs[i];
    switch (l.mode) {
      case Mode.walk:
      case Mode.transfer:
        lines.add(Polyline(
          points: walkPaths[i] ?? l.path,
          color: PP.walk,
          strokeWidth: 4,
          pattern: StrokePattern.dotted(spacingFactor: 1.6),
        ));
      case Mode.metro:
      case Mode.bus:
      case Mode.auto:
        lines.add(Polyline(points: l.path, color: l.color ?? PP.navy, strokeWidth: 6, borderColor: Colors.white, borderStrokeWidth: 2));
        markers.add(Marker(point: l.from, width: 26, height: 26, child: _modeDot(l)));
      case Mode.stopover:
        markers.add(Marker(
          point: l.from,
          width: 34,
          height: 34,
          child: Container(
            decoration: BoxDecoration(color: PP.ai, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)),
            child: Icon(categoryIcon(l.shop?.category ?? 'coffee'), size: 18, color: Colors.white),
          ),
        ));
    }
  }
  return [
    PolylineLayer(polylines: lines),
    MarkerLayer(markers: [
      ...markers,
      originMarker(it.legs.first.from),
      pinMarker(it.legs.last.to),
    ]),
  ];
}

Widget _modeDot(Leg l) => Container(
      decoration: BoxDecoration(color: l.color ?? PP.navy, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)),
      child: Icon(modeIcon(l.mode), size: 14, color: l.mode == Mode.auto ? PP.autoDark : Colors.white),
    );

// ---------------------------------------------------------------- Badges
IconData modeIcon(Mode m) => switch (m) {
      Mode.walk => Icons.directions_walk_rounded,
      Mode.metro => Icons.subway_rounded,
      Mode.bus => Icons.directions_bus_rounded,
      Mode.auto => Icons.electric_rickshaw_rounded,
      Mode.transfer => Icons.transfer_within_a_station_rounded,
      Mode.stopover => Icons.local_cafe_rounded,
    };

IconData categoryIcon(String c) => switch (c) {
      'coffee' => Icons.local_cafe_rounded,
      'gift' => Icons.card_giftcard_rounded,
      'food' => Icons.restaurant_rounded,
      'books' => Icons.menu_book_rounded,
      _ => Icons.storefront_rounded,
    };

class LegChip extends StatelessWidget {
  final Leg leg;
  const LegChip(this.leg, {super.key});

  @override
  Widget build(BuildContext context) {
    final l = leg;
    if (l.mode == Mode.walk) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.directions_walk_rounded, size: 18, color: PP.walk),
        Text('${(l.rideSec / 60).round()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: PP.walk)),
      ]);
    }
    if (l.mode == Mode.stopover) {
      return _pill(PP.ai, Colors.white, categoryIcon(l.shop?.category ?? 'coffee'), '${l.dwellMin}m');
    }
    final fg = l.mode == Mode.auto ? PP.autoDark : Colors.white;
    final txt = switch (l.mode) {
      Mode.metro => Network.I.lineById[l.routeId]?.short.replaceAll('Line ', 'L') ?? '',
      _ => l.label ?? '',
    };
    return _pill(l.color ?? PP.navy, fg, modeIcon(l.mode), txt);
  }

  Widget _pill(Color bg, Color fg, IconData icon, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: fg),
          if (t.isNotEmpty) ...[
            const SizedBox(width: 3),
            Text(t, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12)),
          ],
        ]),
      );
}

class LegStrip extends StatelessWidget {
  final Itinerary it;
  const LegStrip(this.it, {super.key});

  @override
  Widget build(BuildContext context) {
    final legs = it.legs.where((l) => l.mode != Mode.transfer).toList();
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      runSpacing: 6,
      children: [
        for (var i = 0; i < legs.length; i++) ...[
          LegChip(legs[i]),
          if (i < legs.length - 1) const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFFB0B3C2)),
        ],
      ],
    );
  }
}

class Tag extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Tag(this.text, {super.key, this.color = PP.pink, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(text, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ]),
      );
}

class AiBadge extends StatelessWidget {
  final String text;
  const AiBadge({super.key, this.text = 'AI-detected'});
  @override
  Widget build(BuildContext context) => Tag(text, color: PP.ai, icon: Icons.auto_awesome_rounded);
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color, this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: padding,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: PP.line)),
            child: child,
          ),
        ),
      );
}

class AlertTile extends StatelessWidget {
  final ServiceAlert a;
  final bool compact;
  final VoidCallback? onDispute;
  const AlertTile(this.a, {super.key, this.compact = false, this.onDispute});

  IconData get icon => switch (a.type) {
        'stop_not_served' => Icons.wrong_location_rounded,
        'frequency_change' => Icons.schedule_rounded,
        'diversion' => Icons.alt_route_rounded,
        _ => Icons.info_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: PP.warn, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 4, children: [
              const AiBadge(),
              Tag('${(a.confidence * 100).round()}% confidence', color: PP.sub),
              Tag('since ${a.since.substring(5)}', color: PP.sub),
            ]),
            if (!compact) ...[
              const SizedBox(height: 6),
              Text(a.advice, style: const TextStyle(fontSize: 12.5, color: PP.ink)),
              const SizedBox(height: 4),
              Text('Evidence: ${a.evidence}', style: const TextStyle(fontSize: 11.5, color: PP.sub)),
              if (onDispute != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: onDispute,
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: const Text('Report incorrect'),
                  ),
                ),
            ],
          ]),
        ),
      ]),
    );
  }
}

String ago(int sec) => sec < 60 ? '${sec}s ago' : '${sec ~/ 60} min ago';
