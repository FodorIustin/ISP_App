import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/map_stats.dart';
import 'connection_check.dart';
import 'map_stats_repository.dart';
import 'realtime_presence_service.dart';

/// The real numbers: the mapStats collection, which the server has already filtered
/// (functions/map/logic.js). One document per country with teachers.
class FirestoreMapStatsRepository implements MapStatsRepository {
  FirestoreMapStatsRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  @override
  Stream<MapStats> watchStats() => liveStats(
        connect: _snapshots,
        connected: serverConnection(),
        hasConnection: hasInternet,
      );

  Stream<MapStatsSnapshot> _snapshots() {
    Map<String, CountryStats>? last;
    // metadata changes too: they say when cached data is confirmed by the server
    return _db.collection('mapStats').snapshots(includeMetadataChanges: true).map((snap) {
      // the same map object while only the metadata changes: nothing to redraw
      if (last == null || snap.docChanges.isNotEmpty) {
        last = {
          for (final doc in snap.docs) doc.id: ?CountryStats.fromPublic(doc.id, doc.data()),
        };
      }
      return (countries: last!, fromCache: snap.metadata.isFromCache);
    });
  }
}

typedef MapStatsSnapshot = ({Map<String, CountryStats> countries, bool fromCache});

/// What the map shows, from three signals:
///  - [connect]: the numbers. An error ends it; it is tried again after [retryDelays]
///    (the last one repeats), starting over once live numbers arrive;
///  - [connected]: the server connection. Needed because Firestore can keep calling
///    its data live for minutes after the connection is gone;
///  - [hasConnection]: asked only while something is wrong, to tell "you're offline"
///    from "the numbers aren't available" (refused, server down).
/// Never an error: the last numbers stay, with a status.
Stream<MapStats> liveStats({
  required Stream<MapStatsSnapshot> Function() connect,
  required Stream<bool> connected,
  required Future<bool> Function() hasConnection,
  List<Duration> retryDelays = const [
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
  ],
  Duration checkAfter = const Duration(seconds: 2),
  Duration checkEvery = const Duration(seconds: 30),
}) {
  late final StreamController<MapStats> out;
  StreamSubscription<MapStatsSnapshot>? numbers;
  StreamSubscription<bool>? connection;
  Timer? retry, check;
  var countries = const <String, CountryStats>{};
  var loaded = false;
  var live = false; // the numbers come from the server
  var online = true; // until known otherwise
  var failures = 0;
  var status = MapStatsStatus.connecting;
  var closed = false;

  void emit() {
    if (!closed) out.add(MapStats(countries, status: status, loaded: loaded));
  }

  Future<void> runCheck() async {
    final ok = await hasConnection();
    if (closed || (live && online)) return;
    final now = ok ? MapStatsStatus.unavailable : MapStatsStatus.offline;
    if (now != status) {
      status = now;
      emit();
    }
    check?.cancel();
    check = Timer(checkEvery, runCheck);
  }

  void update() {
    if (live && online) {
      check?.cancel();
      check = null;
      status = MapStatsStatus.live;
    } else {
      if (status == MapStatsStatus.live) status = MapStatsStatus.connecting;
      check ??= Timer(checkAfter, runCheck);
    }
  }

  void listen() {
    numbers = connect().listen(
      (s) {
        // an empty cache says nothing about the real numbers
        if (!s.fromCache || s.countries.isNotEmpty) {
          countries = s.countries;
          loaded = true;
        }
        live = !s.fromCache;
        if (live) failures = 0;
        update();
        emit();
      },
      onError: (Object e) {
        debugPrint('mapStats: $e');
        unawaited(numbers?.cancel());
        live = false;
        retry?.cancel();
        retry = Timer(retryDelays[math.min(failures, retryDelays.length - 1)], listen);
        failures++;
        update();
        emit();
      },
    );
  }

  out = StreamController<MapStats>(
    onListen: () {
      connection = connected.listen((c) {
        if (c == online) return;
        online = c;
        update();
        if (loaded) emit();
      }, onError: (Object e) => debugPrint('connection: $e'));
      update(); // nothing at all within checkAfter: say so
      listen();
    },
    onCancel: () async {
      closed = true;
      retry?.cancel();
      check?.cancel();
      await numbers?.cancel();
      await connection?.cancel();
    },
  );
  return out.stream;
}
