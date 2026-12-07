// Performance check for the world map (Phase 3). Not part of the app: it is a
// separate entry point that opens the real WorldMapScreen (sample data, no
// sign-in, no Firebase) and drives it with synthetic finger events.
//
//   flutter run --profile -d <iPhone> -t benchmark/world_map_benchmark.dart
//
// Results are printed as lines starting with "MAPBENCH". With
// --dart-define=MAP_BENCH_AUTO=false it only opens the map (for looking at it).
// Every map style is measured in turn (MapStyle.values); --dart-define=MAP_STYLES=flat,physical
// measures only those.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:my_app/models/map_style.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/screens/world_map_screen.dart';
import 'package:my_app/services/map_stats_repository.dart';

const _auto = bool.fromEnvironment('MAP_BENCH_AUTO', defaultValue: true);
const _styles = String.fromEnvironment('MAP_STYLES');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer(overrides: [
    mapStatsRepositoryProvider.overrideWithValue(const SampleMapStatsRepository()),
  ]);
  runApp(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _Launcher(container: container),
    ),
  ));
}

class _Launcher extends StatefulWidget {
  const _Launcher({required this.container});
  final ProviderContainer container;

  @override
  State<_Launcher> createState() => _LauncherState();
}

class _LauncherState extends State<_Launcher> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(seconds: 2)); // let start-up settle
      if (!mounted) return;
      if (_auto) {
        await _Bench(Navigator.of(context), View.of(context), widget.container).run();
      } else {
        unawaited(Navigator.of(context).push(_route()));
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('World map benchmark')));
}

Route<void> _route() => MaterialPageRoute(builder: (_) => const WorldMapScreen());

void _log(String s) => debugPrint('MAPBENCH $s');

class _Bench {
  _Bench(this.nav, this.view, this.c);
  final NavigatorState nav;
  final FlutterView view;
  final ProviderContainer c;

  final _frames = <FrameTiming>[];
  int _pointer = 100;
  final _clock = Stopwatch()..start();

  Future<void> _frame() => SchedulerBinding.instance.endOfFrame;

  Future<void> run() async {
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    final display = PlatformDispatcher.instance.displays.first;
    _log('display ${display.refreshRate.toStringAsFixed(0)} Hz, '
        '${(view.physicalSize / view.devicePixelRatio)} logical px');

    await _open('cold (first open: assets decoded and paths built)');
    _log('… closing the map');
    nav.pop();
    await _idle();
    await _open('warm (shapes already cached)');

    final styles = _styles.isEmpty
        ? MapStyle.values
        : [for (final n in _styles.split(',')) MapStyle.values.byName(n.trim())];
    for (final style in styles) {
      c.read(mapStyleProvider.notifier).set(style);
      _log('— style: ${style.label}');
      await _idle(); // its tiles load
      await _styleRun(style.name);
    }
    _log('done');
  }

  Future<void> _styleRun(String style) async {
    Future<void> measure(String label, Future<void> Function() body) =>
        _measure('[$style] $label', body);
    final size = view.physicalSize / view.devicePixelRatio;
    final mid = Offset(size.width / 2, size.height * 0.45);

    await measure('world: pan', () async {
      for (var i = 0; i < 3; i++) {
        await _drag(mid + const Offset(120, 0), mid - const Offset(120, 0), 40);
        await _drag(mid - const Offset(120, 0), mid + const Offset(120, 0), 40);
      }
    });
    await measure('world: pinch zoom in/out', () async {
      for (var i = 0; i < 2; i++) {
        await _pinch(mid, 40, 140, 45);
        await _pinch(mid, 140, 40, 45);
      }
    });
    await measure('fly to Romania (tap → 400 ms animation)', () async {
      c.read(mapSelectionProvider.notifier).selectCountry('RO');
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    // Romania is now framed above the sheet (detail outlines); stay in the
    // upper, uncovered part of the screen
    final upper = Offset(size.width / 2, size.height * 0.28);
    await measure('Europe: pan', () async {
      for (var i = 0; i < 3; i++) {
        await _drag(upper + const Offset(110, 0), upper - const Offset(110, 30), 40);
        await _drag(upper - const Offset(110, 30), upper + const Offset(110, 0), 40);
      }
    });
    await measure('Europe: pinch zoom in/out', () async {
      for (var i = 0; i < 2; i++) {
        await _pinch(upper, 40, 120, 45);
        await _pinch(upper, 120, 40, 45);
      }
    });
    await measure('fly back (close)', () async {
      c.read(mapSelectionProvider.notifier).clear();
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await measure('Explore: 3 long flights (arcs)', () async {
      final tour = c.read(mapTourProvider.notifier);
      tour.start(['MN', 'KH', 'RO', 'NP']);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      for (var i = 0; i < 2; i++) {
        tour.next();
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
      tour.stop(clear: true);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    });
  }

  Future<void> _idle() async {
    // nothing animates while idle, so no new frames; the engine reports frame
    // timings in batches, this lets the last batch arrive
    await Future<void>.delayed(const Duration(milliseconds: 1500));
  }

  Future<void> _open(String label) async {
    await _idle();
    _frames.clear();
    final t0 = _clock.elapsedMicroseconds;
    unawaited(nav.push(_route()));
    // listen (not just read) so the auto-disposing stats provider stays alive
    final stats = c.listen(mapStatsProvider, (_, _) {});
    final geo = c.listen(mapGeometryProvider, (_, _) {});
    while (!(geo.read().hasValue && stats.read().hasValue)) {
      await _frame();
    }
    stats.close();
    geo.close();
    final ready = _clock.elapsedMicroseconds;
    await _frame(); // the first frame that contains the map
    await _frame();
    final built = _clock.elapsedMicroseconds;
    await _idle();
    // raster (GPU thread) time of the slowest frame since the push: the map's
    // first frame is that one
    final raster = _frames.isEmpty
        ? 0
        : _frames.map((f) => f.rasterDuration.inMicroseconds).reduce(math.max);
    _log('open $label: data ready ${_ms(ready - t0)}, map frame built ${_ms(built - t0)}, '
        'its raster ${_ms(raster)} → visible after ≈ ${_ms(built - t0 + raster)}');
  }

  Future<void> _measure(String label, Future<void> Function() body) async {
    _log('… $label');
    await _idle();
    _frames.clear();
    await body();
    await _idle();
    final f = List<FrameTiming>.of(_frames);
    if (f.isEmpty) {
      _log('$label: no frames');
      return;
    }
    List<int> sorted(Iterable<Duration> d) => d.map((x) => x.inMicroseconds).toList()..sort();
    final ui = sorted(f.map((x) => x.buildDuration));
    final gpu = sorted(f.map((x) => x.rasterDuration));
    int p(List<int> l, double q) => l[((l.length - 1) * q).round()];
    double avg(List<int> l) => l.reduce((a, b) => a + b) / l.length;
    final over = f
        .where((x) => math.max(x.buildDuration.inMicroseconds, x.rasterDuration.inMicroseconds) > 16667)
        .length;
    _log('$label: ${f.length} frames | UI avg ${_ms(avg(ui))} p90 ${_ms(p(ui, .9))} max ${_ms(ui.last)}'
        ' | raster avg ${_ms(avg(gpu))} p90 ${_ms(p(gpu, .9))} max ${_ms(gpu.last)}'
        ' | over 16.7 ms: $over (${(100 * over / f.length).toStringAsFixed(1)}%)');
  }

  String _ms(num micros) => '${(micros / 1000).toStringAsFixed(1)} ms';

  // ── synthetic touches, one move per frame ───────────────────────────────────

  Duration get _now => Duration(microseconds: _clock.elapsedMicroseconds);
  void _send(PointerEvent e) => GestureBinding.instance.handlePointerEvent(e);

  Future<void> _drag(Offset from, Offset to, int steps) async {
    final id = _pointer++;
    _send(PointerDownEvent(pointer: id, device: id, position: from, timeStamp: _now));
    var prev = from;
    for (var i = 1; i <= steps; i++) {
      await _frame();
      final p = Offset.lerp(from, to, Curves.easeInOut.transform(i / steps))!;
      _send(PointerMoveEvent(pointer: id, device: id, position: p, delta: p - prev, timeStamp: _now));
      prev = p;
    }
    _send(PointerUpEvent(pointer: id, device: id, position: to, timeStamp: _now));
    await Future<void>.delayed(const Duration(milliseconds: 600)); // fling settles
  }

  Future<void> _pinch(Offset centre, double r0, double r1, int steps) async {
    final a = _pointer++;
    final b = _pointer++;
    Offset at(double r, int sign) => centre + Offset(sign * r, 0);
    _send(PointerDownEvent(pointer: a, device: a, position: at(r0, -1), timeStamp: _now));
    _send(PointerDownEvent(pointer: b, device: b, position: at(r0, 1), timeStamp: _now));
    var r = r0;
    for (var i = 1; i <= steps; i++) {
      await _frame();
      final next = r0 + (r1 - r0) * Curves.easeInOut.transform(i / steps);
      _send(PointerMoveEvent(
          pointer: a, device: a, position: at(next, -1), delta: Offset(r - next, 0), timeStamp: _now));
      _send(PointerMoveEvent(
          pointer: b, device: b, position: at(next, 1), delta: Offset(next - r, 0), timeStamp: _now));
      r = next;
    }
    _send(PointerUpEvent(pointer: a, device: a, position: at(r1, -1), timeStamp: _now));
    _send(PointerUpEvent(pointer: b, device: b, position: at(r1, 1), timeStamp: _now));
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
}
