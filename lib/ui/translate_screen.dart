import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/lang.dart';
import '../data/network.dart';
import '../services/ai.dart';
import '../services/speech.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'language_picker.dart';
import 'live_screen.dart';
import 'widgets.dart';

class TranslateScreen extends StatefulWidget {
  final bool active;
  const TranslateScreen({super.key, required this.active});
  @override
  State<TranslateScreen> createState() => _TranslateScreenState();
}

class _TranslateScreenState extends State<TranslateScreen> {
  CameraController? cam;
  List<CameraDescription> cams = [];
  int camIdx = 0;
  bool switching = false;
  String? camError;
  bool busy = false;
  bool live = false;
  Timer? liveTimer;
  DateTime? liveUntil;
  SignResult? result;
  Uint8List? lastFrame;
  String? error;
  AppLang get lang => AppState.I.translatorLang;
  final sampleKey = GlobalKey();
  bool askedThisVisit = false;

  @override
  void didUpdateWidget(TranslateScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      askedThisVisit = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _onOpen());
    } else if (!widget.active && old.active) {
      _stopLive();
      _disposeCam();
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.active) WidgetsBinding.instance.addPostFrameCallback((_) => _onOpen());
  }

  Future<void> _onOpen() async {
    if (askedThisVisit || !mounted) return;
    askedThisVisit = true;
    final l = await pickLanguage(context, current: lang, title: 'Translate signs into…');
    if (l != null) setState(() => AppState.I.translatorLang = l);
    await _initCam();
  }

  /// camera_web mirrors both the preview and the captured photo for every camera that is not
  /// rear-facing (laptop webcams, phone selfie cameras). Text must not be mirrored, so we undo it.
  bool get _webMirrored => kIsWeb && cam != null && cam!.description.lensDirection != CameraLensDirection.back;

  Future<void> _initCam() async {
    if (cam != null) return;
    try {
      if (cams.isEmpty) {
        final all = await availableCameras();
        if (all.isEmpty) throw 'No camera found';
        // Rear cameras first: that's what you point at a bus board.
        cams = [
          ...all.where((c) => c.lensDirection == CameraLensDirection.back),
          ...all.where((c) => c.lensDirection != CameraLensDirection.back),
        ];
        camIdx = 0;
      }
      final c = CameraController(cams[camIdx % cams.length], ResolutionPreset.medium,
          enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await c.initialize();
      if (!mounted || !widget.active) {
        await c.dispose();
        return;
      }
      setState(() {
        cam = c;
        camError = null;
      });
    } catch (e) {
      if (mounted) setState(() => camError = 'Camera unavailable ($e). Upload a photo or try the sample board.');
    }
  }

  Future<void> _switchCam() async {
    if (cams.length < 2 || switching) return;
    setState(() => switching = true);
    final wasLive = live;
    _stopLive();
    await _disposeCam();
    camIdx = (camIdx + 1) % cams.length;
    await _initCam();
    if (mounted) setState(() => switching = false);
    if (wasLive && cam != null) _toggleLive();
  }

  String _camLabel(CameraDescription c) => switch (c.lensDirection) {
        CameraLensDirection.back => 'Rear camera',
        CameraLensDirection.front => 'Front camera',
        _ => 'Camera',
      };

  /// Horizontally flips an encoded image (returns PNG).
  static Future<Uint8List> _flipX(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final src = (await codec.getNextFrame()).image;
    final rec = ui.PictureRecorder();
    ui.Canvas(rec)
      ..translate(src.width.toDouble(), 0)
      ..scale(-1, 1)
      ..drawImage(src, ui.Offset.zero, ui.Paint());
    final out = await rec.endRecording().toImage(src.width, src.height);
    final png = await out.toByteData(format: ui.ImageByteFormat.png);
    src.dispose();
    out.dispose();
    return png!.buffer.asUint8List();
  }

  Future<void> _disposeCam() async {
    final c = cam;
    cam = null;
    if (mounted) setState(() {});
    await c?.dispose();
  }

  @override
  void dispose() {
    liveTimer?.cancel();
    cam?.dispose();
    super.dispose();
  }

  Future<void> _analyze(Uint8List bytes, String mime) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      lastFrame = bytes;
    });
    try {
      final r = await AI.readSign(bytes, mime, lang);
      if (mounted) setState(() => result = r);
    } catch (e) {
      if (mounted) setState(() => error = '${lang.aiDown} ($e)');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _capture() async {
    final c = cam;
    if (c == null || !c.value.isInitialized) return;
    try {
      final x = await c.takePicture();
      final bytes = await x.readAsBytes();
      if (_webMirrored) {
        await _analyze(await _flipX(bytes), 'image/png');
      } else {
        await _analyze(bytes, 'image/jpeg');
      }
    } catch (e) {
      setState(() => error = 'Capture failed: $e');
    }
  }

  void _toggleLive() {
    if (live) {
      _stopLive();
      return;
    }
    setState(() {
      live = true;
      liveUntil = DateTime.now().add(const Duration(seconds: 45)); // auto-stop to protect API quota
    });
    _capture();
    liveTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (DateTime.now().isAfter(liveUntil!)) {
        _stopLive();
      } else if (!busy) {
        _capture();
      }
    });
  }

  void _stopLive() {
    liveTimer?.cancel();
    liveTimer = null;
    if (mounted) setState(() => live = false);
  }

  Future<void> _upload() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
    if (x == null) return;
    await _analyze(await x.readAsBytes(), x.mimeType ?? 'image/jpeg');
  }

  Future<void> _sample() async {
    final boundary = sampleKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return;
    final img = await boundary.toImage(pixelRatio: 2.5);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return;
    await _analyze(png.buffer.asUint8List(), 'image/png');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Translator'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: const Icon(Icons.translate_rounded, size: 16, color: PP.pink),
              label: Text('→ ${lang.native}'),
              onPressed: () async {
                final l = await pickLanguage(context, current: lang, title: 'Translate signs into…');
                if (l != null) setState(() => AppState.I.translatorLang = l);
              },
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Stack(fit: StackFit.expand, children: [
                if (cam != null && cam!.value.isInitialized)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      // Native cameras report a landscape sensor size while the preview is portrait;
                      // web reports the real video size.
                      width: kIsWeb ? cam!.value.previewSize?.width ?? 640 : cam!.value.previewSize?.height ?? 480,
                      height: kIsWeb ? cam!.value.previewSize?.height ?? 480 : cam!.value.previewSize?.width ?? 640,
                      // Undo camera_web's selfie mirroring so signs read correctly.
                      child: _webMirrored ? Transform.flip(flipX: true, child: CameraPreview(cam!)) : CameraPreview(cam!),
                    ),
                  )
                else
                  Container(
                    color: const Color(0xFF1B1B2F),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(20),
                    child: camError == null
                        ? const CircularProgressIndicator(color: PP.pink)
                        : Text(camError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                  ),
                // scanning frame
                IgnorePointer(
                  child: Container(
                    margin: const EdgeInsets.all(26),
                    decoration: BoxDecoration(
                      border: Border.all(color: live ? PP.ok : Colors.white70, width: 2.5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                if (busy)
                  Container(
                    color: Colors.black26,
                    alignment: Alignment.center,
                    child: const Column(mainAxisSize: MainAxisSize.min, children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 10),
                      Text('Gemini is reading the sign…', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                if (cams.length > 1 && !busy)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Material(
                      color: Colors.black45,
                      shape: const StadiumBorder(),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: switching ? null : _switchCam,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            switching
                                ? const SizedBox(
                                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.cameraswitch_rounded, color: Colors.white, size: 20),
                            const SizedBox(width: 6),
                            Text(_camLabel(cams[camIdx % cams.length]),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                if (live)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Tag('LIVE · every 4 s', color: Colors.white, icon: Icons.fiber_manual_record_rounded),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: cam == null || busy ? null : _capture,
                icon: const Icon(Icons.camera_rounded),
                label: const Text('Translate'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: cam == null ? null : _toggleLive,
                icon: Icon(live ? Icons.stop_circle_rounded : Icons.videocam_rounded, color: live ? PP.danger : PP.navy),
                label: Text(live ? 'Stop live' : 'Live mode'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(onPressed: busy ? null : _upload, icon: const Icon(Icons.photo_library_rounded), tooltip: 'Upload photo'),
          ]),
          const SizedBox(height: 14),
          if (error != null) Panel(color: const Color(0xFFFEF2F2), child: Text(error!, style: const TextStyle(color: PP.danger))),
          if (result != null) _results(result!),
          if (result == null) ...[
            const Text('No bus board nearby? Try the sample', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            GestureDetector(onTap: busy ? null : _sample, child: RepaintBoundary(key: sampleKey, child: const _SampleBoard())),
            const SizedBox(height: 6),
            const Text('Tap the board to translate it with Gemini vision.', style: TextStyle(color: PP.sub, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  Widget _results(SignResult r) {
    final known = r.routeNumber != null && Network.I.routeById.containsKey(r.routeNumber);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Panel(
        color: const Color(0xFFF5F3FF),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            AiBadge(text: 'Gemini vision · ${lang.native}'),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.volume_up_rounded, color: PP.ai),
              onPressed: r.summary == null ? null : () => Speech.I.say(r.summary!, lang),
            ),
          ]),
          if (r.routeNumber != null)
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: PP.bus, borderRadius: BorderRadius.circular(12)),
                child: Text(r.routeNumber!, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(r.destination ?? '', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              ),
            ]),
          if (r.summary != null) ...[
            const SizedBox(height: 10),
            Text(r.summary!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4)),
          ],
          if (known) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () {
                AppState.I.tab.value = 1;
                LiveScreen.routeFocus.value = null;
                LiveScreen.routeFocus.value = r.routeNumber;
              },
              icon: const Icon(Icons.sensors_rounded),
              label: Text('Track bus ${r.routeNumber} live'),
            ),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      for (final it in r.items) ...[
        Panel(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.original, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                if (it.transliteration.isNotEmpty && it.transliteration != it.original)
                  Text(it.transliteration, style: const TextStyle(color: PP.sub, fontSize: 12, fontStyle: FontStyle.italic)),
              ]),
            ),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward_rounded, size: 18, color: PP.pink)),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it.translation, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: PP.navy)),
                Tag(it.kind.replaceAll('_', ' '), color: PP.sub),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
      ],
      TextButton.icon(
        onPressed: () => setState(() => result = null),
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Clear'),
      ),
    ]);
  }
}

/// LED-style PMPML destination board (Marathi) used as an offline demo input.
class _SampleBoard extends StatelessWidget {
  const _SampleBoard();

  @override
  Widget build(BuildContext context) {
    const led = TextStyle(color: Color(0xFFFFB020), fontWeight: FontWeight.w900, shadows: [Shadow(color: Color(0xFFFF8800), blurRadius: 8)]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0B0B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF3A3A3A), width: 6),
      ),
      child: Row(children: [
        Text('११४', style: led.copyWith(fontSize: 46)),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('म्हाळुंगे गाव', style: led.copyWith(fontSize: 26)),
            Text('बाणेर - विद्यापीठ मार्गे', style: led.copyWith(fontSize: 16)),
            Text('मनपा भवन ⇄ म्हाळुंगे', style: led.copyWith(fontSize: 13, color: const Color(0xFFFFD27A))),
          ]),
        ),
      ]),
    );
  }
}
