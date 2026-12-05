import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../theme.dart';

/// Asked every time the assistant / translator opens (product decision).
Future<AppLang?> pickLanguage(BuildContext context, {AppLang? current, String title = 'Which language do you prefer?'}) {
  return showModalBottomSheet<AppLang>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: PP.line, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const Text('भाषा निवडा  ·  भाषा चुनें', style: TextStyle(color: PP.sub, fontWeight: FontWeight.w600)),
          const SizedBox(height: 16),
          for (final l in AppLang.values) ...[
            Material(
              color: l == current ? PP.pink.withValues(alpha: 0.08) : PP.bg,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.pop(ctx, l),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: l == current ? PP.pink : Colors.white,
                      child: Text(
                        switch (l) { AppLang.en => 'A', AppLang.hi => 'हि', AppLang.mr => 'म' },
                        style: TextStyle(fontWeight: FontWeight.w900, color: l == current ? Colors.white : PP.ink),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.native, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        Text(l.english, style: const TextStyle(color: PP.sub, fontSize: 12.5)),
                      ]),
                    ),
                    if (l == current) const Icon(Icons.check_circle_rounded, color: PP.pink),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ]),
      ),
    ),
  );
}
