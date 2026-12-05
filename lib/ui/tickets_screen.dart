import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/geo.dart';
import '../services/tickets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'widgets.dart';

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key});
  static final ValueNotifier<int> focusLatest = ValueNotifier(0);
  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  final store = TicketStore.I;

  @override
  void initState() {
    super.initState();
    store.addListener(_l);
  }

  @override
  void dispose() {
    store.removeListener(_l);
    super.dispose();
  }

  void _l() => mounted ? setState(() {}) : null;

  @override
  Widget build(BuildContext context) {
    final bookings = store.bookings;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My tickets'),
        actions: [
          if (bookings.isNotEmpty)
            IconButton(
              tooltip: 'Clear demo tickets',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => store.clear(),
            ),
        ],
      ),
      body: bookings.isEmpty
          ? _empty()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
              children: [
                for (final b in bookings) ...[
                  _BookingCard(b, initiallyOpen: b == bookings.first),
                  const SizedBox(height: 14),
                ],
              ],
            ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(color: PP.pink.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: const Icon(Icons.qr_code_2_rounded, size: 54, color: PP.pink),
            ),
            const SizedBox(height: 16),
            const Text('One screen for every ticket', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('Plan a trip and pay once — your Metro QR, Pink Line QR, PMPML e-ticket and shared-auto seat appear here together.',
                textAlign: TextAlign.center, style: TextStyle(color: PP.sub)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => AppState.I.tab.value = 0, child: const Text('Plan a trip')),
          ]),
        ),
      );
}

class _BookingCard extends StatefulWidget {
  final Booking b;
  final bool initiallyOpen;
  const _BookingCard(this.b, {this.initiallyOpen = false});
  @override
  State<_BookingCard> createState() => _BookingCardState();
}

class _BookingCardState extends State<_BookingCard> {
  late bool open = widget.initiallyOpen;
  final page = PageController(viewportFraction: 0.92);
  int idx = 0;

  @override
  Widget build(BuildContext context) {
    final b = widget.b;
    final active = b.tickets.any((t) => t.active);
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          onTap: () => setState(() => open = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${b.from} → ${b.to}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15), maxLines: 2),
                  const SizedBox(height: 2),
                  Text('${fmtTime(b.createdAt)} · ₹${b.total} via ${b.paidVia} · ${b.tickets.length} tickets',
                      style: const TextStyle(color: PP.sub, fontSize: 12.5)),
                ]),
              ),
              Tag(active ? 'ACTIVE' : 'USED', color: active ? PP.ok : PP.sub),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
            ]),
          ),
        ),
        if (open) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 470,
            child: PageView.builder(
              controller: page,
              itemCount: b.tickets.length,
              onPageChanged: (i) => setState(() => idx = i),
              itemBuilder: (_, i) => Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: TicketCard(b.tickets[i])),
            ),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < b.tickets.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == idx ? 20 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == idx ? PP.pink : PP.line, borderRadius: BorderRadius.circular(4)),
              ),
          ]),
        ],
      ]),
    );
  }
}

class TicketCard extends StatefulWidget {
  final Ticket t;
  const TicketCard(this.t, {super.key});
  @override
  State<TicketCard> createState() => _TicketCardState();
}

class _TicketCardState extends State<TicketCard> with SingleTickerProviderStateMixin {
  late final AnimationController anim = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  late final Timer clock = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);

  @override
  void dispose() {
    anim.dispose();
    clock.cancel();
    super.dispose();
  }

  (Color, Color, IconData, String) get style => switch (widget.t.kind) {
        TicketKind.maha => (PP.aqua, PP.purple, Icons.subway_rounded, 'PUNE METRO'),
        TicketKind.pink => (PP.pink, const Color(0xFF8E2DE2), Icons.subway_rounded, 'PUNE METRO · LINE 3'),
        TicketKind.bus => (PP.bus, const Color(0xFFB91C1C), Icons.directions_bus_rounded, 'PMPML'),
        TicketKind.auto => (PP.auto, const Color(0xFFB45309), Icons.electric_rickshaw_rounded, 'SHARED AUTO'),
      };

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final (c1, c2, icon, brand) = style;
    final now = DateTime.now();
    final left = t.validUntil.difference(now);
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: PP.shadow(0.1)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        // Animated "live" header — moving gradient + ticking clock defeats screenshots.
        AnimatedBuilder(
          animation: anim,
          builder: (_, child) => Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [c1, c2, c1],
                stops: const [0, 0.5, 1],
                begin: Alignment(-1 + anim.value * 2, 0),
                end: Alignment(1 + anim.value * 2, 0),
                tileMode: TileMode.mirror,
              ),
            ),
            child: child,
          ),
          child: Row(children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(brand, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1.2, fontSize: 12)),
                Text(t.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              const Text('LIVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
              Text(
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ]),
          ]),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(children: [
              Row(children: [
                Expanded(child: _stop('FROM', t.from)),
                const Icon(Icons.arrow_forward_rounded, color: PP.sub),
                const SizedBox(width: 8),
                Expanded(child: _stop('TO', t.to, end: true)),
              ]),
              const SizedBox(height: 10),
              Expanded(
                child: Center(
                  child: Opacity(
                    opacity: t.active ? 1 : 0.25,
                    child: QrImageView(
                      data: t.qr,
                      size: 190,
                      backgroundColor: Colors.white,
                      eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: c2),
                      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: PP.ink),
                    ),
                  ),
                ),
              ),
              Text(
                switch (t.kind) {
                  TicketKind.maha || TicketKind.pink => 'Scan at entry & exit gates',
                  TicketKind.bus => 'Show to conductor · route ${t.label}${t.extra['towards']?.isNotEmpty == true ? ' towards ${t.extra['towards']}' : ''}',
                  TicketKind.auto => 'Queue ${t.extra['queue']} · seat ${t.extra['seat']} at ${t.extra['hub']}',
                },
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Text('₹${t.fare}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                const SizedBox(width: 8),
                Text('#${t.id}', style: const TextStyle(color: PP.sub, fontSize: 12)),
                const Spacer(),
                Tag(
                  t.active ? 'Valid ${left.inMinutes >= 60 ? '${left.inHours}h ${left.inMinutes % 60}m' : '${left.inMinutes}m'}' : 'Expired',
                  color: t.active ? PP.ok : PP.danger,
                  icon: Icons.verified_rounded,
                ),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _stop(String k, String v, {bool end = false}) => Column(
        crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 10.5, color: PP.sub, fontWeight: FontWeight.w800, letterSpacing: 1)),
          Text(v, maxLines: 2, textAlign: end ? TextAlign.end : TextAlign.start, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
        ],
      );
}
