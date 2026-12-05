import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../core/lang.dart';
import '../data/network.dart';
import '../planner/models.dart';
import '../services/ai.dart';
import '../services/gemini.dart';
import '../services/geocoder.dart';
import '../services/live.dart';
import '../services/speech.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'checkout_screen.dart';
import 'itinerary_screen.dart';
import 'language_picker.dart';
import 'live_screen.dart';
import 'results_screen.dart';
import 'widgets.dart';

/// Opens Saathi. Per product decision the language is asked every time.
Future<void> openAssistant(BuildContext context) async {
  final app = AppState.I;
  final lang = await pickLanguage(context, current: app.lastAssistantLang);
  if (lang == null || !context.mounted) return;
  app.lastAssistantLang = lang;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: PP.bg,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => FractionallySizedBox(heightFactor: 0.92, child: AssistantSheet(lang: lang)),
  );
  Speech.I.stopSpeaking();
}

class _Msg {
  final bool user;
  String text;
  Itinerary? it;
  List<StopCandidate>? shops;
  bool askDwell = false;
  List<ServiceAlert>? alerts;
  String? routeId;
  bool narration = false;
  _Msg(this.user, this.text);
}

class AssistantSheet extends StatefulWidget {
  final AppLang lang;
  const AssistantSheet({super.key, required this.lang});
  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet> {
  static final List<_Msg> _log = [];
  static AppLang? _logLang;
  final ctl = TextEditingController();
  final scroll = ScrollController();
  bool thinking = false;
  bool recording = false;
  Shop? pendingShop;
  int? pendingDwell;
  late AppLang lang = widget.lang;
  final app = AppState.I;

  @override
  void initState() {
    super.initState();
    if (_log.isEmpty || _logLang != lang) {
      _log.add(_Msg(false, lang.greeting));
      _logLang = lang;
    }
  }

  @override
  void dispose() {
    Speech.I.cancel();
    ctl.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _add(_Msg m) {
    setState(() => _log.add(m));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent + 400, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    });
  }

  List<(String, String)> get _history => [
        for (final m in _log.where((m) => m.text.isNotEmpty && !m.narration).toList().reversed.take(8).toList().reversed)
          (m.user ? 'User' : 'Saathi', m.text),
      ];

  Future<void> _send([String? typed]) async {
    final t = (typed ?? ctl.text).trim();
    if (t.isEmpty || thinking) return;
    ctl.clear();
    _add(_Msg(true, t));
    await _handle(text: t);
  }

  Future<void> _mic() async {
    if (thinking) return;
    if (!recording) {
      await Speech.I.stopSpeaking();
      final ok = await Speech.I.start();
      if (!ok) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Microphone permission is needed for voice.')));
        return;
      }
      setState(() => recording = true);
    } else {
      setState(() => recording = false);
      final wav = await Speech.I.stop();
      if (wav == null) return;
      final m = _Msg(true, '🎤 …');
      _add(m);
      await _handle(audio: wav, userMsg: m);
    }
  }

  String _lastUserText = '';

  Future<void> _handle({String? text, Uint8List? audio, _Msg? userMsg}) async {
    setState(() => thinking = true);
    try {
      final intent = await AI.understand(lang: lang, text: text, wavAudio: audio, history: _history, tripContext: app.tripContext());
      _lastUserText = text ?? intent.transcript ?? '';
      debugPrint('[saathi] intent=${intent.intent} origin=${intent.origin} dest=${intent.destination} cat=${intent.category} dwell=${intent.dwellMinutes} route=${intent.routeNumber}');
      if (userMsg != null) setState(() => userMsg.text = '🎤 ${intent.transcript ?? '(voice)'}');
      await _act(intent);
    } on GeminiException catch (e) {
      debugPrint('AI error: $e');
      _add(_Msg(false, lang.aiDown));
    } catch (e) {
      debugPrint('Assistant error: $e');
      _add(_Msg(false, lang.aiDown));
    } finally {
      if (mounted) setState(() => thinking = false);
    }
  }

  Future<void> _act(AssistantIntent i) async {
    switch (i.intent) {
      case 'plan_trip':
        await _planTrip(i);
      case 'add_stop':
        _addStop(i.category ?? 'coffee', i.reply, dwell: i.dwellMinutes);
      case 'set_stop_duration':
        if (pendingShop != null && i.dwellMinutes != null) {
          await _applyStop(pendingShop!, i.dwellMinutes!);
        } else {
          _say(i.reply);
        }
      case 'bus_status':
        final r = i.routeNumber == null ? null : Network.I.routeById[devanagariDigits(i.routeNumber!).toUpperCase()];
        if (r == null) {
          _say(i.reply.isEmpty ? 'That bus is not in the demo dataset yet.' : i.reply);
        } else {
          final live = LiveService.buses(routeFilter: r.id);
          final m = _Msg(false, '${i.reply}\n\nRoute ${r.id}: ${r.name}\n${live.length} buses running now · every ${Network.I.effectiveHeadway(r)} min')
            ..routeId = r.id
            ..alerts = Network.I.alertsForRoute(r.id);
          _add(m);
          Speech.I.say(i.reply, lang);
        }
      case 'service_alerts':
        _add(_Msg(false, i.reply)..alerts = Network.I.alerts.where((a) => !a.disputed).toList());
        Speech.I.say(i.reply, lang);
      case 'show_tickets':
        _say(i.reply);
        Navigator.pop(context);
        app.tab.value = 3;
      case 'buy_tickets':
        _say(i.reply);
        if (app.selected != null) {
          Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(it: app.selected!)));
        }
      default:
        _say(i.reply);
    }
  }

  void _say(String t) {
    if (t.isEmpty) return;
    _add(_Msg(false, t));
    Speech.I.say(t, lang);
  }

  Future<void> _planTrip(AssistantIntent i) async {
    // Fallback when the model omits a field: look for known places in the user's own words.
    final mentioned = Geocoder.mentions(_lastUserText);
    PlaceRef? origin;
    if (i.origin != null && i.origin != 'CURRENT_LOCATION') origin = await Geocoder.resolve(i.origin!);
    if (origin == null && mentioned.length >= 2) origin = mentioned.first;
    origin ??= app.origin;
    PlaceRef? dest = i.destination == null ? null : await Geocoder.resolve(i.destination!);
    if (dest == null && mentioned.isNotEmpty) {
      final o = origin;
      dest = mentioned.lastWhere((m) => haversine(m.pos, o.pos) > 300, orElse: () => mentioned.last);
    }
    if (dest == null) {
      _say(i.reply.isNotEmpty ? i.reply : lang.notFound);
      return;
    }
    app.setOrigin(origin, gps: app.originIsGps && origin == app.origin);
    app.setDestination(dest);
    final res = app.plan();
    if (res.isEmpty) {
      _say(lang.notFound);
      return;
    }
    _add(_Msg(false, i.reply)..it = res.first);
    unawaited(_narrate(res.first)); // don't block the conversation on the narration
  }

  bool narratingSteps = false;

  Future<void> _narrate(Itinerary it) async {
    setState(() => narratingSteps = true);
    try {
      final t = await AI.narrate(it, lang);
      if (!mounted) return;
      _add(_Msg(false, t)..narration = true);
      Speech.I.say(t, lang);
    } catch (_) {
      // card is already shown; narration is a bonus
    } finally {
      if (mounted) setState(() => narratingSteps = false);
    }
  }

  void _addStop(String category, String reply, {int? dwell}) {
    final it = app.selected;
    if (it == null) {
      _say(lang.needTrip);
      return;
    }
    final list = app.stopsAlong(it, category);
    pendingDwell = dwell;
    if (list.isEmpty) {
      _say(reply);
      return;
    }
    _add(_Msg(false, '${reply.isNotEmpty ? '$reply\n' : ''}${lang.pickShop}')..shops = list);
    Speech.I.say(reply.isNotEmpty ? reply : lang.pickShop, lang);
  }

  Future<void> _pickShop(Shop s) async {
    pendingShop = s;
    _add(_Msg(true, s.name));
    if (pendingDwell != null) {
      await _applyStop(s, pendingDwell!);
    } else {
      _add(_Msg(false, lang.howLong)..askDwell = true);
      Speech.I.say(lang.howLong, lang);
    }
  }

  Future<void> _applyStop(Shop s, int minutes) async {
    final before = app.selected;
    final it = app.addStop(s, minutes);
    pendingShop = null;
    pendingDwell = null;
    if (it == null) {
      _say(lang.aiDown);
      return;
    }
    final delta = before == null ? minutes : ((it.end.difference(before.end).inSeconds) / 60).round();
    final msg = switch (lang) {
      AppLang.en => 'Done! ${s.name} added for $minutes min. New arrival ${fmtTime(it.end)} (+$delta min).',
      AppLang.hi => 'हो गया! ${s.name} पर $minutes मिनट का स्टॉप जोड़ा। नया पहुँचने का समय ${fmtTime(it.end)} (+$delta मिनट)।',
      AppLang.mr => 'झालं! ${s.name} इथे $minutes मिनिटांचा थांबा जोडला. नवीन पोहोचण्याची वेळ ${fmtTime(it.end)} (+$delta मिनिटे).',
    };
    _add(_Msg(false, msg)..it = it);
    Speech.I.say(msg, lang);
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = switch (lang) {
      AppLang.en => ['Balewadi Phata to Panchshil Towers', 'I also want to grab a coffee', 'Is bus 148 running?', 'Any bus disruptions?'],
      AppLang.hi => ['बालेवाडी फाटा से पंचशील टॉवर्स जाना है', 'रास्ते में कॉफ़ी पीनी है', 'बस 114 कहाँ है?', 'कोई बस बदलाव?'],
      AppLang.mr => ['मला बालेवाडी फाट्यावरून पंचशील टॉवर्सला जायचं आहे', 'मला वाटेत कॉफी घ्यायची आहे', 'बस १४८ चालू आहे का?', 'बस सेवेत काही बदल?'],
    };
    return Column(children: [
      // Header
      Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
        decoration: const BoxDecoration(gradient: PP.heroGradient, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        child: Row(children: [
          const CircleAvatar(backgroundColor: Colors.white24, child: Icon(Icons.auto_awesome_rounded, color: Colors.white)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Saathi', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
              Text('Gemini · ${lang.native}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: Speech.I.speaking,
            builder: (_, s, _) => s
                ? IconButton(onPressed: Speech.I.stopSpeaking, icon: const Icon(Icons.volume_off_rounded, color: Colors.white))
                : const SizedBox.shrink(),
          ),
          IconButton(
            tooltip: 'Change language',
            onPressed: () async {
              final l = await pickLanguage(context, current: lang);
              if (l != null && l != lang && mounted) {
                app.lastAssistantLang = l;
                Speech.I.stopSpeaking();
                setState(() => lang = l);
                _logLang = l;
                _add(_Msg(false, l.greeting));
              }
            },
            icon: const Icon(Icons.translate_rounded, color: Colors.white),
          ),
          IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.white)),
        ]),
      ),
      Expanded(
        child: ListView.builder(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          itemCount: _log.length + (thinking || narratingSteps ? 1 : 0),
          itemBuilder: (_, i) => i == _log.length ? _typing(steps: !thinking) : _bubble(_log[i]),
        ),
      ),
      if (_log.length <= 2)
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              for (final s in suggestions)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(label: Text(s), backgroundColor: Colors.white, onPressed: () => _send(s)),
                ),
            ],
          ),
        ),
      // Input
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Row(children: [
            Expanded(
              child: recording
                  ? Container(
                      height: 52,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(color: PP.pink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        const Icon(Icons.graphic_eq_rounded, color: PP.pink),
                        const SizedBox(width: 8),
                        Text(lang.listening, style: const TextStyle(fontWeight: FontWeight.w700, color: PP.pink)),
                      ]),
                    )
                  : TextField(
                      controller: ctl,
                      onSubmitted: (_) => _send(),
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(hintText: lang.typeHint, hintStyle: const TextStyle(fontSize: 13)),
                    ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _mic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: recording ? null : PP.heroGradient,
                  color: recording ? PP.danger : null,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: (recording ? PP.danger : PP.pink).withValues(alpha: 0.4), blurRadius: recording ? 18 : 10)],
                ),
                child: Icon(recording ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white),
              ),
            ),
            if (!recording) ...[
              const SizedBox(width: 4),
              IconButton(onPressed: thinking ? null : () => _send(), icon: const Icon(Icons.send_rounded, color: PP.navy)),
            ],
          ]),
        ),
      ),
    ]);
  }

  Widget _typing({bool steps = false}) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: PP.pink)),
            const SizedBox(width: 10),
            Text(steps ? '${lang.thinking} (steps)' : lang.thinking, style: const TextStyle(color: PP.sub, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _bubble(_Msg m) {
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 340),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: m.user ? PP.navy : (m.narration ? const Color(0xFFF5F3FF) : Colors.white),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(m.user ? 18 : 4),
          bottomRight: Radius.circular(m.user ? 4 : 18),
        ),
        border: m.user ? null : Border.all(color: PP.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (m.narration) const Padding(padding: EdgeInsets.only(bottom: 6), child: AiBadge(text: 'Step-by-step')),
        if (m.text.isNotEmpty)
          Text(m.text, style: TextStyle(color: m.user ? Colors.white : PP.ink, height: 1.45, fontSize: 14.5)),
      ]),
    );
    return Align(
      alignment: m.user ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(crossAxisAlignment: m.user ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
        bubble,
        if (m.it != null) _tripCard(m.it!),
        if (m.shops != null) _shopChips(m.shops!),
        if (m.askDwell) _dwellChips(),
        if (m.alerts != null) for (final a in m.alerts!) Padding(padding: const EdgeInsets.only(bottom: 8), child: AlertTile(a, compact: true)),
        if (m.routeId != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                app.tab.value = 1;
                LiveScreen.routeFocus.value = null;
                LiveScreen.routeFocus.value = m.routeId;
              },
              icon: const Icon(Icons.sensors_rounded),
              label: Text('Track ${m.routeId} live'),
            ),
          ),
      ]),
    );
  }

  Widget _tripCard(Itinerary it) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(children: [
          ItineraryCard(it, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ItineraryScreen(it: it)))),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ItineraryScreen(it: it))),
                child: const Text('Details & map'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                onPressed: it.fare == 0 ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(it: it))),
                child: Text('Buy ₹${it.fare}'),
              ),
            ),
          ]),
        ]),
      );

  Widget _shopChips(List<StopCandidate> list) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(children: [
          for (final c in list.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                onTap: () => _pickShop(c.shop),
                child: Row(children: [
                  Icon(categoryIcon(c.shop.category), color: c.shop.inStation ? PP.pink : PP.navy),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.shop.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text(c.where, style: const TextStyle(fontSize: 12, color: PP.sub)),
                    ]),
                  ),
                  if (c.shop.inStation) const Tag('0 min detour', color: PP.ok),
                ]),
              ),
            ),
        ]),
      );

  Widget _dwellChips() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in [10, 15, 20, 30])
            ActionChip(
              label: Text('$m min'),
              backgroundColor: Colors.white,
              onPressed: pendingShop == null
                  ? null
                  : () {
                      _add(_Msg(true, '$m min'));
                      _applyStop(pendingShop!, m);
                    },
            ),
        ]),
      );
}
