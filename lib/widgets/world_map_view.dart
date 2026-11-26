import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../providers/world_map_providers.dart';
import '../services/map_camera.dart';
import '../services/map_hit_test.dart';
import 'world_map_overlay.dart';
import 'world_map_painter.dart';
import 'world_map_palette.dart';

/// The pannable, zoomable map itself (no app bar, no sheet).
///
/// - InteractiveViewer does pan and pinch-zoom; its TransformationController
///   holds the camera (see MapCamera).
/// - Taps are tested against the city pins and bubbles, then against the land (ocean /
///   grey → null). A tap on a region selects its country.
/// - Double tap zooms in; a swipe keeps gliding; what is under the finger lights up.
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
    this.topInset = 0,
    this.legendInset = 0,
    required this.onTapCity,
    required this.onCountriesInView,
    this.regions = const {},
    this.palette = WorldMapPalette.clearSky,
  });

  final MapGeometry geometry;
  final Map<String, CountryStats> stats;
  final MapSelection selection;

  /// Height (pixels) the bottom sheet covers when a country is selected.
  final double bottomInset;

  /// Heights covered by the summary at the top and the legend at the bottom.
  final double topInset;
  final double legendInset;

  /// Called with the tapped country's code, or null for ocean / disputed areas.
  final ValueChanged<String?> onTapCountry;

  /// A city pin was tapped: its country and city.

  /// Called with a tapped city pin of the selected country.
  final void Function(String country, String cityId) onTapCity;

  /// The countries in view once zoomed in past [regionsFrom] × the world view (else
  /// none), reported when the map comes to rest: their regions get loaded.
  final ValueChanged<Set<String>> onCountriesInView;

  /// Region borders of every country in view from this zoom, × the world view.
  static const double regionsFrom = 2.5;

  /// Regions loaded for the countries being looked at.
  final Map<String, MapRegions> regions;
  final WorldMapPalette palette;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> with TickerProviderStateMixin {
  static const _padding = 24.0;

  TransformationController? _camera;
  Size _viewport = Size.zero;

  // created in initState, not lazily: a lazy one would first be created in
  // dispose() when the map was never used, which Flutter does not allow
  late final AnimationController _fly;
  Matrix4Tween? _flight;

  /// Pins drop in once, the first time there are any; online rings pulse.
  late final AnimationController _drop;
  late final AnimationController _pulse;
  bool _dropped = false;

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
  Set<String> _active = const {};
  MapOverlay? _overlay;

  // touch
  Timer? _pressTimer;
  Timer? _focusTimer;
  Offset? _downAt;
  int _pointers = 0;
  Offset? _doubleTapAt;

  /// Lit up: the country under the finger.
  Path? _lit;
  Map<String, MapRegions> _regions = const {};
  Set<String> _inView = const {};

  MapGeometry get _g => widget.geometry;

  @override
  void initState() {
    super.initState();
    _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 400))
      ..addListener(_onFlyTick);
    _drop = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    _focusTimer?.cancel();
    _overlay?.dispose();
    _fly.dispose();
    _drop.dispose();
    _pulse.dispose();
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
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 150), _updateInView);
  }

  /// Once the map is still: the countries in view (zoomed in far enough for region
  /// borders), so their regions get loaded and drawn; none when zoomed out.
  void _updateInView() {
    if (!mounted || _camera == null) return;
    final m = _camera!.value;
    final inView = MapCamera.scaleOf(m) >= _minScale * WorldMapView.regionsFrom
        ? _countriesIn(Rect.fromPoints(
            MapCamera.toMap(m, Offset.zero), MapCamera.toMap(m, _viewport.bottomRight(Offset.zero))))
        : const <String>{};
    if (setEquals(inView, _inView)) return;
    setState(() => _inView = inView); // the regions to draw follow the view
    widget.onCountriesInView(inView);
  }

  /// Countries (with regions) whose main landmass or outline is inside [area] (map units).
  Set<String> _countriesIn(Rect area) => {
        for (final c in _g.countries.values)
          if (c.regionCount > 0 &&
              (c.focus.overlaps(area) || (c.bbox.overlaps(area) && _anyPart(c, area))))
            c.code,
      };

  /// Whether some of the country really is in [area] (its full bbox may span the world).
  bool _anyPart(MapCountryShape c, Rect area) {
    final probe = Path()..addRect(area);
    return !Path.combine(PathOperation.intersect, probe, c.world).getBounds().isEmpty;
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
    if (widget.palette != old.palette) _dropOverlay();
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

  /// The loaded regions that are drawn now: of every country in view once zoomed in,
  /// and of the selected country a little earlier; never at world zoom. Decided when
  /// the map comes to rest, so panning never repaints the world. The same map while
  /// nothing changes.
  Map<String, MapRegions> _regionsToShow() {
    final scale = MapCamera.scaleOf(_camera!.value);
    final selected = widget.selection.country;
    final show = {
      for (final e in widget.regions.entries)
        if ((e.key == selected && scale > _minScale * 1.5) ||
            (_inView.contains(e.key) && scale >= _minScale * WorldMapView.regionsFrom))
          e.key: e.value,
    };
    if (!mapEquals(show, _regions)) _regions = show;
    return _regions;
  }

  void _onTapUp(TapUpDetails d) {
    final m = _camera!.value;
    final selected = widget.selection.country;
    // a bubble is drawn over the pins: a tap on the bubble itself is the bubble's
    final pin = _overlay!.pinAt(m, d.localPosition, selected);
    final onBubble = pin != null &&
        _overlay!
            .pinsAt(m, selected)
            .any((p) => identical(p.$1, pin) && p.$1.box(p.$2).contains(d.localPosition));
    final city = onBubble ? null : _overlay!.cityPinAt(m, d.localPosition, selected);
    if (city != null) {
      HapticFeedback.lightImpact();
      widget.onTapCity(city.code, city.city.id);
      return;
    }
    if (pin != null) {
      pin.isCluster ? _openCluster(pin) : _select(pin.members.single.code);
      return;
    }
    // a tap on a region is a tap on its country
    _select(hitTestCountry(_g, MapCamera.toMap(m, d.localPosition)));
  }

  /// Zooms to a cluster's countries, at least far enough that it comes apart.
  void _openCluster(MapPin pin) {
    HapticFeedback.lightImpact();
    _userMoved = true;
    var box = Rect.fromPoints(pin.members.first.anchor, pin.members.first.anchor);
    for (final p in pin.members) {
      box = box.expandToInclude(Rect.fromPoints(p.anchor, p.anchor));
    }
    _flyTo(MapCamera.fit(
      box,
      _viewport,
      padding: EdgeInsets.fromLTRB(70, 90, 70, math.max(90, widget.bottomInset + 40)),
      minScale: _minScale,
    ));
  }

  void _select(String? code) {
    if (code != null) HapticFeedback.lightImpact();
    widget.onTapCountry(code);
  }

  void _onDoubleTap() {
    final at = _doubleTapAt;
    if (at == null) return;
    _userMoved = true;
    _flyTo(MapCamera.zoomAbout(_camera!.value, at, 2.5, minScale: _minScale));
  }

  // The pressed look follows the raw finger, not the tap gesture, which is only sure
  // once a double tap is ruled out (0.3 s later).
  void _onPointerDown(PointerDownEvent e) {
    _pointers++;
    if (_pointers > 1) {
      _endPress();
      return;
    }
    _downAt = e.localPosition;
    _pressTimer?.cancel();
    // a moment's wait, so starting a swipe doesn't flash
    _pressTimer = Timer(const Duration(milliseconds: 70), _press);
  }

  void _onPointerMove(PointerMoveEvent e) {
    final from = _downAt;
    if (from != null && (e.localPosition - from).distance > 10) _endPress();
  }

  void _onPointerUp(PointerEvent e) {
    _pointers = math.max(0, _pointers - 1);
    if (_downAt == null) return;
    if (e is PointerCancelEvent) {
      _endPress();
      return;
    }
    _press(); // a quick tap shows it too, until the tap is sure
    _downAt = null;
    _pressTimer = Timer(const Duration(milliseconds: 320), _endPress);
  }

  void _press() {
    final at = _downAt;
    if (at == null || _camera == null) return;
    final m = _camera!.value;
    final selected = widget.selection.country;
    final city = _overlay?.cityPinAt(m, at, selected);
    final pin = city == null ? _overlay?.pinAt(m, at, selected) : null;
    if (pin != null && pin.isCluster) return;
    final code = city?.code ?? pin?.members.single.code ?? hitTestCountry(_g, MapCamera.toMap(m, at));
    setState(() => _lit = code == null ? null : _g.countries[code]!.detail);
  }

  void _endPress() {
    _pressTimer?.cancel();
    _downAt = null;
    if (!mounted || _lit == null) return;
    setState(() => _lit = null);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  /// The phone's "reduce motion" setting.
  bool _still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

  void _dropOverlay() {
    _overlay?.dispose();
    _overlay = null;
  }

  void _deriveFromStats(BuildContext context) {
    if (!identical(_statsSeen, widget.stats)) {
      _statsChanged = _statsSeen != null;
      _statsSeen = widget.stats;
      _active = {for (final s in widget.stats.values) s.code};
      _dropOverlay();
    }
    if (widget.stats.isNotEmpty && !_dropped) {
      _dropped = true;
      if (_still(context)) {
        _drop.value = 1;
      } else {
        _drop.forward();
      }
    }
    final pulse = !_still(context) && widget.stats.values.any((s) => (s.online ?? 0) > 0);
    if (pulse && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!pulse && _pulse.isAnimating) _pulse.reset();
    if (_overlay == null) {
      final locale = Localizations.localeOf(context);
      _overlay = MapOverlay(
        geometry: _g,
        pins: CountryPin.of(widget.stats, _g),
        cityPins: CityPin.of(widget.stats, _g),
        palette: widget.palette,
        countryName: (code) => _g.names.countryName(code, locale),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    _deriveFromStats(context);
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
      _overlay!.worldScale = _minScale; // thresholds for city pins
      final regions = _regionsToShow();
      return Listener(
        onPointerDown: _onPointerDown,
        onPointerMove: _onPointerMove,
        onPointerUp: _onPointerUp,
        onPointerCancel: _onPointerUp,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: _onTapUp,
          onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
          onDoubleTap: _onDoubleTap,
          child: Stack(
            children: [
              InteractiveViewer(
                transformationController: camera,
                constrained: false,
                // panning limits are applied by MapCamera.clampPan instead
                boundaryMargin: const EdgeInsets.all(double.infinity),
                minScale: _minScale,
                maxScale: MapCamera.maxScale,
                // a longer glide than the default (closer to 1 = less friction)
                interactionEndFrictionCoefficient: 0.002,
                onInteractionStart: (_) {
                  _userMoved = true;
                  _fly.stop();
                },
                child: Stack(
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: _g.size,
                        isComplex: true,
                        painter: WorldMapPainter(
                          geometry: _g,
                          active: _active,
                          palette: widget.palette,
                          strokeScale: _strokeScale,
                          useDetail: _useDetail,
                          selected: widget.selection.country,
                          regions: regions,
                        ),
                      ),
                    ),
                    CustomPaint(
                      size: _g.size,
                      painter: MapPressedPainter(
                          shape: _lit, clip: null, color: widget.palette.pressed),
                    ),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: MapOnlinePainter(
                      camera: camera,
                      pulse: _pulse,
                      drop: _drop,
                      overlay: _overlay!,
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
                      drop: _drop,
                      insets: EdgeInsets.only(
                        top: widget.topInset,
                        bottom: math.max(widget.bottomInset, widget.legendInset),
                      ),
                      overlay: _overlay!,
                      selected: widget.selection.country,
                      highlightedCityId: widget.selection.cityId,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
