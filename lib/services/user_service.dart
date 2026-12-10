// Public profiles (users/{uid}). Rules: firestore.rules (members read; each person
// edits only their own profile fields). Index required: users.lastSeen (Ascending).

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../models/app_user.dart';
import 'country_codes.dart';

class UserService {
  final _db = FirebaseFirestore.instance;

  Stream<AppUser?> getCurrentUser() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(null);
    return _db
        .collection('users')
        .doc(uid)
        .snapshots()
        .map((doc) => doc.exists ? AppUser.fromFirestore(doc) : null);
  }

  Stream<List<Map<String, dynamic>>> getCountryLeaderboard() {
    return _db
        .collection('users')
        .snapshots()
        .map((snap) => countryLeaderboard(snap.docs.map((d) => d.data())));
  }

  /// Points and members per country from user documents, best first. One row per
  /// country whatever name it was stored under ("Czech Republic" and "Czechia" are one
  /// row, Czechia).
  static List<Map<String, dynamic>> countryLeaderboard(Iterable<Map<String, dynamic>> users) {
    final Map<String, int> countryPoints = {};
    final Map<String, int> countryMembers = {};

    for (final data in users) {
      // one row per country, whatever name it was stored under ("Czech Republic" and
      // "Czechia" are both Czechia)
      final country = displayCountryName(data['country'] as String? ?? 'Unknown');
      final points = (data['points'] as num?)?.toInt() ?? 0;
      countryPoints[country] = (countryPoints[country] ?? 0) + points;
      countryMembers[country] = (countryMembers[country] ?? 0) + 1;
    }

    final leaderboard = countryPoints.entries
        .map((e) => {
              'country': e.key,
              'points': e.value,
              'members': countryMembers[e.key] ?? 0,
            })
        .toList();

    leaderboard.sort(
      (a, b) => (b['points'] as int).compareTo(a['points'] as int),
    );

    return leaderboard;
  }


  Stream<List<AppUser>> getOnlineUsers() {
    return _db.collection('users').snapshots().map((snap) {
      final twoMinutesAgo =
          DateTime.now().subtract(const Duration(minutes: 2));
      return snap.docs
          .map((doc) => AppUser.fromFirestore(doc))
          .where((u) => u.lastSeen != null && u.lastSeen!.isAfter(twoMinutesAgo))
          .toList();
    });
  }

  Stream<List<AppUser>> getAllUsersWithStatus() {
    return _db
        .collection('users')
        .snapshots()
        .map((snap) => snap.docs.map(AppUser.fromFirestore).toList());
  }

  /// A new profile photo: users/{uid}/profile.jpg (storage.rules: only the owner, an
  /// image under 10 MB), then its link on the profile. → the new link.
  Future<String?> updatePhoto(XFile image) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    final ref = FirebaseStorage.instance.ref('users/$uid/profile.jpg');
    await ref.putData(await image.readAsBytes(), SettableMetadata(contentType: 'image/jpeg'));
    final url = await ref.getDownloadURL();
    await _db.collection('users').doc(uid).update({'photoUrl': url});
    return url;
  }

  Future<void> updateProfile({
    required String name,
    required String country,
    required String? countryCode,
    required String? cityId,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await _db.collection('users').doc(uid).update({
      'name': name,
      'country': country,
      'countryCode': countryCode,
      'cityId': cityId,
    });
  }
}
