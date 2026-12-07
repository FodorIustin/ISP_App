// Screenshots of the world map for design reviews. Not part of the app: a separate
// entry point that opens the real WorldMapScreen on the local emulators (seed data,
// docs/world-map.md) and steps through five views (world, Europe, zoomed in, Romania and
// Mongolia selected), printing "MAPSHOT <name>" when each
// is ready and holding it for a while, so `xcrun simctl io booted screenshot` can catch it.
//
//   scripts/map-emulators.sh  &&  scripts/seed-map-emulators.sh
//   flutter run -d "iPhone 17 Pro" -t benchmark/world_map_screenshots.dart \
//     --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ben
//
// Debug builds only (the emulator switch is), and never the real project.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/screens/world_map_screen.dart';
import 'package:my_app/services/emulators.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_projection.dart';

/// How long each view stays on screen after its MAPSHOT line.
const _hold = Duration(seconds: 8);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!useEmulators) {
    throw StateError('Run with --dart-define=USE_EMULATORS=true (debug build).');
  }
  await startWithEmulators();
  final container = ProviderContainer();
  runApp(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _Shots(container: container),
    ),
  ));
}

class _Shots extends StatefulWidget {
  const _Shots({required this.container});
  final ProviderContainer container;

  @override
  State<_Shots> createState() => _ShotsState();
}

class _ShotsState extends State<_Shots> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  Future<void> _wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> _shot(String name) async {
    debugPrint('MAPSHOT $name');
    await Future<void>.delayed(_hold);
  }

  TransformationController _camera() {
    late InteractiveViewer viewer;
    void visit(Element e) {
      if (e.widget is InteractiveViewer) {
        viewer = e.widget as InteractiveViewer;
        return;
      }
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.visitChildElements(visit);
    return viewer.transformationController!;
  }

  Size _viewport() {
    Size? size;
    void visit(Element e) {
      if (size != null) return;
      if (e.widget is InteractiveViewer) {
        size = (e.renderObject! as RenderBox).size;
        return;
      }
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement!.visitChildElements(visit);
    return size!;
  }

  Future<void> _run() async {
    await _wait(1500);
    if (!mounted) return;
    unawaited(Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const WorldMapScreen())));
    await _wait(6000); // numbers from the emulators, pins dropped in

    await _shot('world');

    final camera = _camera();
    final viewport = _viewport();
    final europe = Rect.fromPoints(MapProjection.project(-12, 62), MapProjection.project(42, 34));
    camera.value = MapCamera.fit(europe, viewport, minScale: 0);
    await _wait(1500);
    await _shot('europe');

    // zoomed in, nothing selected: push pins and region borders of every country in view
    final ro = MapProjection.project(25.5, 45.6);
    camera.value = MapCamera.centreOn(ro, MapCamera.minScale(viewport, const Size(4096, 2052)) * 4.5,
        Offset.zero & viewport);
    await _wait(4000); // regions load one by one
    await _shot('zoomed');

    final select = widget.container.read(mapSelectionProvider.notifier);
    select.selectCountry('RO');
    await _wait(3000); // flight, regions
    await _shot('romania');

    select.selectCountry('MN');
    await _wait(3000);
    await _shot('mongolia');
    debugPrint('MAPSHOT done');
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox.shrink());
}
