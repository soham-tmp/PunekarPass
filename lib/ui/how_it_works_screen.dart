import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'widgets.dart';

/// Explains the crew-phone tracking + AI service intelligence pipeline (for judges / PMPML).
class HowItWorksScreen extends StatelessWidget {
  const HowItWorksScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const steps = [
      (Icons.qr_code_scanner_rounded, 'Crew scans the bus QR', 'Driver and conductor scan the QR sticker inside the bus at trip start and end, using the free PunekarPass Crew app.'),
      (Icons.phone_android_rounded, 'Two phones = one reliable GPS', 'Both phones stream location every 5–10 s. If one loses network, the other keeps the bus visible. Pings are buffered offline and uploaded later.'),
      (Icons.schedule_rounded, 'Forgot to scan? Still tracked', 'With consent, during duty hours only, the phone\'s movement is matched to a route and an "inferred" trip is opened (shown in amber).'),
      (Icons.hub_rounded, 'Server fuses & map-matches', 'Positions are snapped to the route, deduplicated across the two phones, and stored as trip traces.'),
      (Icons.auto_awesome_rounded, 'AI detects service changes', 'Dwell analysis finds stops buses no longer halt at; headway change-point detection spots frequency cuts; off-route traces reveal diversions. Commuter "bus didn\'t stop" reports add evidence.'),
      (Icons.campaign_rounded, 'Auto-published, human-corrected', 'Changes go live in the app with an AI badge and confidence. Trip plans immediately avoid skipped stops. Ops staff only step in if something is wrong.'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('How live tracking works')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: PP.navyGradient, borderRadius: BorderRadius.circular(22)),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('No new hardware.', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              SizedBox(height: 6),
              Text('Many PMPML buses lack working GPS units. PunekarPass uses the phones crews already carry, and AI keeps stops and frequencies up to date automatically.',
                  style: TextStyle(color: Colors.white70, height: 1.4)),
            ]),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < steps.length; i++) ...[
            Panel(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(backgroundColor: PP.pink.withValues(alpha: 0.1), child: Icon(steps[i].$1, color: PP.pink)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i + 1}. ${steps[i].$2}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(steps[i].$3, style: const TextStyle(color: PP.sub, height: 1.4)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
          const Panel(
            color: Color(0xFFF5F3FF),
            child: Row(children: [
              Icon(Icons.privacy_tip_outlined, color: PP.ai),
              SizedBox(width: 12),
              Expanded(
                child: Text('Privacy: tracking only during duty hours, visible notification on the crew phone, consent recorded (DPDP Act 2023), traces retained for limited time.',
                    style: TextStyle(fontSize: 12.5)),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          const Panel(
            child: Row(children: [
              Icon(Icons.science_outlined, color: PP.sub),
              SizedBox(width: 12),
              Expanded(
                child: Text('Demo note: bus positions on the Live map are simulated from schedules. Real stop & route geometry comes from OpenStreetMap.',
                    style: TextStyle(fontSize: 12.5, color: PP.sub)),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
