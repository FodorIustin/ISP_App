import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/map_stats.dart';
import 'map_stats_repository.dart';
import 'realtime_presence_service.dart';

/// The real numbers: the mapStats collection, which the server has already filtered
/// (functions/map/logic.js). One document per country with teachers.
class FirestoreMapStatsRepository implements MapStatsRepository {
  FirestoreMapStatsRepository({FirebaseFirestore? firestore})
      : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  @override
  Stream<MapStats> watchStats() =>
      staleWhenDisconnected(resilientStats(_snapshots), serverConnection());

  Stream<MapStats> _snapshots() {
    Map<String, CountryStats>? last;
    // metadata changes too: they say when the connection is lost and back
    return _db.collection('mapStats').snapshots(includeMetadataChanges: true).map((snap) {
      // the same map object while only the metadata changes: nothing to redraw
      if (last == null || snap.docChanges.isNotEmpty) {
        last = {
          for (final doc in snap.docs) doc.id: ?CountryStats.fromPublic(doc.id, doc.data()),
        };
      }
      return MapStats(last!, stale: snap.metadata.isFromCache);
    });
  }
}

/// [stats], marked stale while [connected] is false. Firestore alone is not enough: it
/// can keep calling its data live for minutes after the connection is gone.
Stream<MapStats> staleWhenDisconnected(Stream<MapStats> stats, Stream<bool> connected) {
  late final StreamController<MapStats> out;
  final subs = <StreamSubscription<Object>>[];
  MapStats? last;
  var online = true; // until known otherwise

  void emit() {
    final s = last;
    if (s != null) out.add(MapStats(s.countries, stale: s.stale || !online));
  }

  out = StreamController<MapStats>(
    onListen: () => subs.addAll([
      stats.listen((s) {
        last = s;
        emit();
      }),
      connected.listen((c) {
        if (c == online) return;
        online = c;
        emit();
      }, onError: (Object e) => debugPrint('connection: $e')),
    ]),
    onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
  );
  return out.stream;
}

/// [connect]'s stats, without errors: when it fails, the last stats again, marked
/// stale, and a new attempt after [retryAfter].
Stream<MapStats> resilientStats(
  Stream<MapStats> Function() connect, {
  Duration retryAfter = const Duration(seconds: 5),
}) {
  late final StreamController<MapStats> out;
  StreamSubscription<MapStats>? sub;
  Timer? retry;
  var last = const MapStats({}, stale: true);

  void listen() {
    sub = connect().listen(
      (stats) => out.add(last = stats),
      onError: (Object e) {
        debugPrint('mapStats: $e');
        unawaited(sub?.cancel());
        out.add(last = MapStats(last.countries, stale: true));
        retry?.cancel();
        retry = Timer(retryAfter, listen);
      },
    );
  }

  out = StreamController<MapStats>(
    onListen: listen,
    onCancel: () {
      retry?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}
