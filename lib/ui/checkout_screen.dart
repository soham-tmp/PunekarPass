import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../planner/models.dart';
import '../services/tickets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'tickets_screen.dart';
import 'widgets.dart';

class CheckoutScreen extends StatefulWidget {
  final Itinerary it;
  const CheckoutScreen({super.key, required this.it});
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  String method = 'Google Pay';
  bool paying = false;

  static const methods = [
    ('Google Pay', Icons.g_mobiledata_rounded, Color(0xFF4285F4)),
    ('PhonePe', Icons.phone_android_rounded, Color(0xFF5F259F)),
    ('Paytm', Icons.account_balance_wallet_rounded, Color(0xFF00BAF2)),
    ('BHIM UPI', Icons.currency_rupee_rounded, Color(0xFFF37021)),
  ];

  Future<void> _pay() async {
    setState(() => paying = true);
    await Future.delayed(const Duration(milliseconds: 1600)); // simulated UPI round-trip
    final b = await TicketStore.I.purchase(widget.it, method);
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: Curves.elasticOut,
            builder: (_, v, child) => Transform.scale(scale: v, child: child),
            child: const CircleAvatar(radius: 38, backgroundColor: PP.ok, child: Icon(Icons.check_rounded, color: Colors.white, size: 46)),
          ),
          const SizedBox(height: 16),
          Text('Paid ₹${b.total}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          Text('via $method · ${b.tickets.length} tickets issued', style: const TextStyle(color: PP.sub)),
          const SizedBox(height: 8),
          Text('Booking ${b.id}', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('View my tickets'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    AppState.I.tab.value = 3;
    TicketsScreen.focusLatest.value++;
  }

  @override
  Widget build(BuildContext context) {
    final lines = TicketStore.linesFor(widget.it);
    final total = lines.fold(0, (a, l) => a + l.fare);
    return Scaffold(
      appBar: AppBar(title: const Text('One ticket, every ride')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 140),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: PP.navyGradient, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${widget.it.legs.first.fromName}  →  ${widget.it.legs.last.toName}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 4),
              Text('${fmtTime(widget.it.start)} – ${fmtTime(widget.it.end)} · ${fmtDur(widget.it.durationSec)}',
                  style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 12),
              LegStrip(widget.it),
            ]),
          ),
          const SizedBox(height: 16),
          const Text('Fare breakdown', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const Text('Separate operators, one payment. Tickets are issued to each operator automatically.',
              style: TextStyle(color: PP.sub, fontSize: 12.5)),
          const SizedBox(height: 10),
          Panel(
            child: Column(children: [
              for (final l in lines) ...[
                Row(children: [
                  _icon(l.kind),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('${l.operator}\n${l.from} → ${l.to}', style: const TextStyle(fontSize: 12, color: PP.sub, height: 1.35)),
                    ]),
                  ),
                  Text('₹${l.fare}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                ]),
                const Divider(height: 22, color: PP.line),
              ],
              Row(children: [
                const Text('Total', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const Spacer(),
                Text('₹$total', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: PP.pink)),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          const Text('Pay with UPI', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          for (final (name, icon, color) in methods)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: method == name ? PP.pink.withValues(alpha: 0.05) : null,
                onTap: () => setState(() => method = name),
                child: Row(children: [
                  CircleAvatar(backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Icon(method == name ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      color: method == name ? PP.pink : PP.sub),
                ]),
              ),
            ),
          const SizedBox(height: 4),
          const Row(children: [
            Icon(Icons.info_outline_rounded, size: 14, color: PP.sub),
            SizedBox(width: 6),
            Expanded(
              child: Text('Demo payment (no money is charged). Production: Razorpay UPI + ONDC metro tickets + PMPML e-ticket API.',
                  style: TextStyle(fontSize: 11.5, color: PP.sub)),
            ),
          ]),
        ],
      ),
      bottomSheet: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SafeArea(
          top: false,
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: paying ? null : _pay,
              child: paying
                  ? const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)),
                      SizedBox(width: 12),
                      Text('Waiting for UPI approval…'),
                    ])
                  : Text('Pay ₹$total with $method'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(TicketKind k) {
    final (icon, color) = switch (k) {
      TicketKind.maha => (Icons.subway_rounded, PP.aqua),
      TicketKind.pink => (Icons.subway_rounded, PP.pink),
      TicketKind.bus => (Icons.directions_bus_rounded, PP.bus),
      TicketKind.auto => (Icons.electric_rickshaw_rounded, const Color(0xFFB45309)),
    };
    return CircleAvatar(backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color));
  }
}
