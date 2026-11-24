import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import '../providers/world_map_providers.dart';
import '../services/map_camera.dart';
import '../services/map_hit_test.dart';
import 'world_map_painter.dart';
import 'world_map_palette.dart';

/// The pannable, zoomable map itself (no app bar, no sheet).
///
/// - InteractiveViewer does pan and pinch-zoom; its TransformationController
///   holds the camera (see MapCamera).
/// - Taps are turned into map coordinates and hit-tested (ocean / grey → null).
/// - When [selection] changes, the camera "flies" there (400 ms, ease-in-out),
///   leaving [bottomInset] pixels free at the bottom for the sheet.
class WorldMapView extends StatefulWidget {
  const WorldMapView({
    super.key,
    required this.geometry,
    required this.stats,
    required this.selection,
    required this.bottomInset,
    required this.onTapCountry,
    this.palette = WorldMapPalette.light,
  });

  final MapGeometry geometry;
  final Map<String, CountryStats> stats;
  final MapSelection selection;

  /// Height (pixels) the bottom sheet covers when a country is selected.
  final double bottomInset;

  /// Called with the tapped country's code, or null for ocean / disputed areas.
  final ValueChanged<String?> onTapCountry;
  final WorldMapPalette palette;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> with SingleTickerProviderStateMixin {
  static const _padding = 24.0;

  TransformationController? _camera;
  Size _viewport = Size.zero;

  // created in initState, not lazily: a lazy one would first be created in
  // dispose() when the map was never used, which Flutter does not allow
  late final AnimationController _fly;
  Matrix4Tween? _flight;

  /// Where the camera was before the first country was selected, to go back to.
  Matrix4? _beforeSelection;

  /// Until the user moves the map or selects something, the first view keeps
  /// fitting every country with teachers: it is fitted again when the screen
  /// size or the data changes (e.g. Firestore sends cached data, then fresh).
  bool _userMoved = false;
  Size? _fittedViewport;
  bool _statsChanged = false;

  double _strokeScale = 1;
  bool _useDetail = false;

  // derived from stats, recomputed only when stats change
  Map<String, CountryStats>? _statsSeen;
  Map<String, Color> _fills = const {};
  /// Countries with someone online, and where their Gold dot goes.
  List<(String, Offset)> _online = const [];

  MapGeometry get _g => widget.geometry;

  @override
  void initState() {
    super.initState();
    _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))
      ..addListener(_onFlyTick);
  }

  @override
  void dispose() {
    _fly.dispose();
    _camera?.dispose();
    super.dispose();
  }

  // ── Camera ────────────────────────────────────────────────────────────────

  double get _minScale => MapCamera.minScale(_viewport, _g.size);

  Matrix4 _initialView() {
    Rect? box;
    for (final s in widget.stats.values) {
      final c = _g.countries[s.code];
      if (c == null) continue;
      box = box == null ? c.focus : box.expandToInclude(c.focus);
    }
    return MapCamera.fit(
      box ?? MapCamera.europe,
      _viewport,
      padding: const EdgeInsets.all(_padding),
      minScale: _minScale,
    );
  }

  void _onCamera() {
    final camera = _camera!;
    final clamped = MapCamera.clampPan(camera.value, _viewport, _g.size);
    if (!identical(clamped, camera.value)) {
      camera.value = clamped; // calls this listener again, with a valid camera
      return;
    }
    _updateDetail(MapCamera.scaleOf(camera.value), rebuild: true);
  }

  /// Rounds the zoom to steps of 2^(1/4) (~19%) so the map repaints only when
  /// the border width really needs to change.
  void _updateDetail(double scale, {required bool rebuild}) {
    final step = math.pow(2, (math.log(scale) / math.ln2 * 4).round() / 4).toDouble();
    final detail = scale >= MapCamera.detailScale;
    if (step == _strokeScale && detail == _useDetail) return;
    _strokeScale = step;
    _useDetail = detail;
    if (rebuild) setState(() {});
  }

  void _flyTo(Matrix4 target) {
    final camera = _camera;
    if (camera == null) return;
    _flight = Matrix4Tween(begin: camera.value.clone(), end: target);
    _fly.forward(from: 0);
  }

  void _onFlyTick() {
    final flight = _flight;
    if (flight == null) return;
    _camera!.value = flight.lerp(Curves.easeInOut.transform(_fly.value));
  }

  /// The part of the screen not covered by the sheet.
  Rect get _visibleArea =>
      Rect.fromLTRB(0, 0, _viewport.width, math.max(1, _viewport.height - widget.bottomInset));

  @override
  void didUpdateWidget(WorldMapView old) {
    super.didUpdateWidget(old);
    final sel = widget.selection;
    if (sel.request == old.selection.request || _camera == null) return;

    final country = sel.country == null ? null : _g.countries[sel.country];
    if (country == null) {
      // closed: back to where the user was before selecting anything
      _flyTo(_beforeSelection ?? _initialView());
      _beforeSelection = null;
      return;
    }
    _userMoved = true;
    _beforeSelection ??= _camera!.value.clone();

    final city = sel.cityId == null ? null : _g.city(country.code, sel.cityId!);
    if (city != null) {
      final scale = math.max(MapCamera.scaleOf(_camera!.value), MapCamera.detailScale * 4);
      _flyTo(MapCamera.centreOn(city.position, scale, _visibleArea.deflate(_padding)));
      return;
    }
    _flyTo(MapCamera.fit(
      country.focus,
      _viewport,
      padding: EdgeInsets.fromLTRB(_padding, _padding, _padding, widget.bottomInset + _padding),
      minScale: _minScale,
    ));
  }

  // ── Taps ──────────────────────────────────────────────────────────────────

  void _onTapUp(TapUpDetails d) {
    final m = _camera!.value;
    final s = MapCamera.scaleOf(m);
    final t = m.getTranslation();
    final mapPoint = Offset((d.localPosition.dx - t.x) / s, (d.localPosition.dy - t.y) / s);
    widget.onTapCountry(hitTestCountry(_g, mapPoint));
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  void _deriveFromStats() {
    if (identical(_statsSeen, widget.stats)) return;
    _statsChanged = _statsSeen != null;
    _statsSeen = widget.stats;
    _fills = {
      for (final s in widget.stats.values) s.code: widget.palette.fillFor(s.bucket),
    };
    _online = [
      for (final s in widget.stats.values)
        if ((s.online ?? 0) > 0 && _g.countries[s.code] != null)
          (s.code, _g.countries[s.code]!.label),
    ];
  }

  List<MapCity> _pins() {
    final code = widget.selection.country;
    final cities = code == null ? null : widget.stats[code]?.cities;
    if (code == null || cities == null) return const [];
    return [for (final id in cities.keys) ?_g.city(code, id)];
  }

  @override
  Widget build(BuildContext context) {
    _deriveFromStats();
    return LayoutBuilder(builder: (context, constraints) {
      _viewport = constraints.biggest;
      if (_camera == null) {
        // first layout: start on the countries that have teachers
        final initial = _initialView();
        _updateDetail(MapCamera.scaleOf(initial), rebuild: false);
        _camera = TransformationController(initial)..addListener(_onCamera);
        _fittedViewport = _viewport;
        _statsChanged = false;
      } else if (!_userMoved && (_viewport != _fittedViewport || _statsChanged)) {
        _fittedViewport = _viewport;
        _statsChanged = false;
        // not during build: changing the camera notifies listeners
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_userMoved) _camera!.value = _initialView();
        });
      }
      final camera = _camera!;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _onTapUp,
        child: Stack(
          children: [
            InteractiveViewer(
              transformationController: camera,
              constrained: false,
              // panning limits are applied by MapCamera.clampPan instead
              boundaryMargin: const EdgeInsets.all(double.infinity),
              minScale: _minScale,
              maxScale: MapCamera.maxScale,
              onInteractionStart: (_) {
                _userMoved = true;
                _fly.stop();
              },
              child: RepaintBoundary(
                child: CustomPaint(
                  size: _g.size,
                  isComplex: true,
                  painter: WorldMapPainter(
                    geometry: _g,
                    fills: _fills,
                    palette: widget.palette,
                    strokeScale: _strokeScale,
                    useDetail: _useDetail,
                    selected: widget.selection.country,
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: WorldMapOverlayPainter(
                    camera: camera,
                    // the selected country's dot is hidden: the sheet shows the
                    // count, and the dot would look like one of its Orange pins
                    onlineAt: [
                      for (final (code, at) in _online)
                        if (code != widget.selection.country) at,
                    ],
                    pins: _pins(),
                    highlightedCityId: widget.selection.cityId,
                    palette: widget.palette,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}
