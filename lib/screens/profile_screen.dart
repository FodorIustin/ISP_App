import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_user.dart';
import '../models/lesson.dart';
import '../services/country_codes.dart';
import '../widgets/country_picker.dart';
import '../widgets/city_picker.dart';
import '../services/auth_service.dart';
import '../services/lesson_service.dart';
import '../services/map_refresh_service.dart';
import '../services/session.dart';
import '../services/user_service.dart';
import '../providers/admin_providers.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _userService = UserService();
  final _lessonService = LessonService();
  StreamSubscription<List<Lesson>>? _lessonSub;

  List<Lesson> _lessons = [];
  Map<String, bool> _completions = {};
  String _language = '';

  @override
  void initState() {
    super.initState();
    _loadLanguage();
    _lessonSub = _lessonService.getLessons().listen((lessons) async {
      if (!mounted) return;
      setState(() => _lessons = lessons);
      final completions = await Future.wait(
        lessons.map((l) => _lessonService.isLessonCompleted(l.id)),
      );
      if (!mounted) return;
      setState(() {
        _completions = Map.fromIterables(
          lessons.map((l) => l.id),
          completions,
        );
      });
    });
  }

  @override
  void dispose() {
    _lessonSub?.cancel();
    super.dispose();
  }

  Future<void> _loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _language = prefs.getString('selected_language') ?? 'English',
      );
    }
  }

  void _showEditProfile(AppUser user) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => EditProfileSheet(user: user),
    );
  }

  @override
  Widget build(BuildContext context) {
    final completedCount = _completions.values.where((v) => v).length;
    final total = _lessons.length;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                _HeaderCard(
                  userService: _userService,
                  completedCount: completedCount,
                  total: total,
                  onEditProfile: _showEditProfile,
                ),
                const Text(
                  'My progress',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Color(0xff0f1923),
                  ),
                ),
                const SizedBox(height: 10),
                if (_lessons.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xff003e6d),
                      ),
                    ),
                  )
                else
                  Column(
                    children: [
                      for (var i = 0; i < _lessons.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        _LessonProgressCard(
                          lesson: _lessons[i],
                          isCompleted: _completions[_lessons[i].id] ?? false,
                        ),
                      ],
                    ],
                  ),
                const SizedBox(height: 16),
                const Text(
                  'Account',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: Color(0xff0f1923),
                  ),
                ),
                const SizedBox(height: 10),
                _AccountSection(
                  language: _language,
                  userService: _userService,
                  onEditProfile: _showEditProfile,
                  onLanguageTap: () async {
                    await context.push('/change-language');
                    _loadLanguage();
                  },
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Header Card ──────────────────────────────────────────────────────────────

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.userService,
    required this.completedCount,
    required this.total,
    required this.onEditProfile,
  });

  final UserService userService;
  final int completedCount;
  final int total;
  final void Function(AppUser) onEditProfile;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUser?>(
      stream: userService.getCurrentUser(),
      builder: (_, userSnap) {
        final user = userSnap.data;
        return StreamBuilder<List<Map<String, dynamic>>>(
          stream: userService.getCountryLeaderboard(),
          builder: (_, lbSnap) {
            final leaderboard = lbSnap.data ?? [];

            int rank = 0;
            if (user != null) {
              for (var i = 0; i < leaderboard.length; i++) {
                if (leaderboard[i]['country'] == user.country) {
                  rank = i + 1;
                  break;
                }
              }
            }

            final points = user?.points ?? 0;
            final lessonsLabel = '$completedCount/$total';
            final rankLabel = rank > 0 ? '#$rank' : '—';

            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
              decoration: BoxDecoration(
                color: const Color(0xff003e6d),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  _buildAvatar(user),
                  const SizedBox(height: 10),
                  Text(
                    user?.name ?? '',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${user?.country ?? ''} · ISP Europe 2026',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.6),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildStatsRow(
                    points: points,
                    lessonsLabel: lessonsLabel,
                    rankLabel: rankLabel,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildAvatar(AppUser? user) {
    if (user != null && user.photoUrl.isNotEmpty) {
      return CircleAvatar(
        radius: 36,
        backgroundImage: NetworkImage(user.photoUrl),
      );
    }
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: const Color(0xff007398),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.3),
          width: 3,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        user?.initials ?? '?',
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildStatsRow({
    required int points,
    required String lessonsLabel,
    required String rankLabel,
  }) {
    final divider = Container(
      width: 0.5,
      height: 32,
      color: Colors.white.withValues(alpha: 0.15),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _StatItem(
          value: '$points',
          label: 'points',
          valueColor: const Color(0xfff9b625),
        ),
        divider,
        _StatItem(value: lessonsLabel, label: 'lessons'),
        divider,
        _StatItem(value: rankLabel, label: 'country rank'),
      ],
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.value,
    required this.label,
    this.valueColor = Colors.white,
  });

  final String value;
  final String label;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w500,
            color: valueColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: Colors.white.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

// ─── Lesson Progress Card ─────────────────────────────────────────────────────

class _LessonProgressCard extends StatelessWidget {
  const _LessonProgressCard({
    required this.lesson,
    required this.isCompleted,
  });

  final Lesson lesson;
  final bool isCompleted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xfff8f7f4),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: isCompleted
                  ? const Color(0xff003e6d)
                  : const Color(0xffe0ddd6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isCompleted ? Icons.check : Icons.lock_outline,
              color: isCompleted ? const Color(0xfff9b625) : const Color(0xff888888),
              size: 16,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lesson.getTitle('en'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xff0f1923),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isCompleted
                      ? 'Completed · ${lesson.pointsForReading} pts earned'
                      : 'Not completed',
                  style: const TextStyle(
                      fontSize: 10, color: Color(0xff888888)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Account Section ──────────────────────────────────────────────────────────

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.language,
    required this.userService,
    required this.onEditProfile,
    required this.onLanguageTap,
  });

  final String language;
  final UserService userService;
  final void Function(AppUser) onEditProfile;
  final VoidCallback onLanguageTap;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppUser?>(
      stream: userService.getCurrentUser(),
      builder: (_, snap) {
        final user = snap.data;
        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xffeeeeee), width: 0.5),
          ),
          clipBehavior: Clip.hardEdge,
          child: Column(
            children: [
              // admins only; follows role changes while the app is open
              ListenableBuilder(
                listenable: appSession,
                builder: (context, _) => appSession.account?.isAdmin ?? false
                    ? const Column(children: [
                        _AdminRow(),
                        Divider(height: 0.5, thickness: 0.5, color: Color(0xffeeeeee)),
                      ])
                    : const SizedBox.shrink(),
              ),
              _AccountRow(
                icon: Icons.chat_bubble_outline,
                label: 'Messages',
                onTap: () => context.push('/conversations'),
              ),
              const Divider(height: 0.5, thickness: 0.5, color: Color(0xffeeeeee)),
              _AccountRow(
                icon: Icons.person_outline,
                label: 'Edit profile',
                onTap: user != null ? () => onEditProfile(user) : null,
              ),
              const Divider(height: 0.5, thickness: 0.5, color: Color(0xffeeeeee)),
              _AccountRow(
                icon: Icons.language,
                label: 'Language',
                trailing: language,
                onTap: onLanguageTap,
              ),
              const Divider(height: 0.5, thickness: 0.5, color: Color(0xffeeeeee)),
              _AccountRow(
                icon: Icons.logout,
                label: 'Sign out',
                iconColor: const Color(0xffE24B4A),
                labelColor: const Color(0xffE24B4A),
                onTap: () async {
                  await AuthService().signOut();
                  if (context.mounted) context.go('/sign-in');
                },
              ),
              const Divider(height: 0.5, thickness: 0.5, color: Color(0xffeeeeee)),
              _AccountRow(
                icon: Icons.delete_outline,
                label: 'Delete my account',
                iconColor: const Color(0xff888888),
                labelColor: const Color(0xff888888),
                onTap: () => context.push('/delete-account'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Profile → Admin, with the number of people waiting for approval.
class _AdminRow extends ConsumerWidget {
  const _AdminRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(pendingAccountsProvider).value?.length ?? 0;
    return _AccountRow(
      icon: Icons.admin_panel_settings_outlined,
      label: 'Admin',
      trailing: waiting > 0 ? '$waiting waiting' : null,
      iconColor: const Color(0xff003e6d),
      onTap: () => context.push('/admin'),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.icon,
    required this.label,
    this.trailing,
    this.iconColor = const Color(0xff888888),
    this.labelColor = const Color(0xff0f1923),
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String? trailing;
  final Color iconColor;
  final Color labelColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 13, color: labelColor),
              ),
            ),
            if (trailing != null)
              Text(
                trailing!,
                style: const TextStyle(
                    fontSize: 11, color: Color(0xff888888)),
              ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right,
              size: 16,
              color: const Color(0xffbbbbbb),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Edit Profile Bottom Sheet ────────────────────────────────────────────────

/// Name, country and city of the signed-in user.
@visibleForTesting
class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({super.key, required this.user});
  final AppUser user;

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late final TextEditingController _nameController;
  /// The chosen country; at first the user's own (pre-selected from the stored code, or
  /// the stored name through its aliases: "Czech Republic" is Czechia). Null when the
  /// stored country is unknown (shown as stored, kept unless another is chosen) or none.
  Country? _country;
  String? _cityId;
  bool _saving = false;
  bool _uploading = false;
  late String _photoUrl = widget.user.photoUrl;

  /// Choose a photo from the library; it is saved at once (not with Save changes).
  Future<void> _changePhoto() async {
    final image = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 600, maxHeight: 600, imageQuality: 80);
    if (image == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final url = await UserService().updatePhoto(image);
      if (mounted && url != null) setState(() => _photoUrl = url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('The photo could not be saved. Please try again.')));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Country? get _stored => storedCountry(
      storedName: widget.user.storedCountry, storedCode: widget.user.countryCode);

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.user.name);
    _country = _stored;
    _cityId = widget.user.cityId;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final save = profileCountryToSave(
      chosen: _country,
      storedName: widget.user.storedCountry,
      storedCode: widget.user.countryCode,
    );
    final code = save.countryCode;
    await UserService().updateProfile(
      name: _nameController.text.trim(),
      country: save.country,
      countryCode: code,
      cityId: _cityId,
    );
    final oldCode = widget.user.countryCode ?? countryCodeForName(widget.user.storedCountry);
    if (mapPlaceChanged(
      oldCountryCode: oldCode,
      oldCityId: widget.user.cityId,
      newCountryCode: code,
      newCityId: _cityId,
    )) {
      // the pin moves within seconds; not awaited (best effort, never fails the save)
      unawaited(MapRefreshService()
          .refresh(previousCountryCode: oldCode != code ? oldCode : null));
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xffe0ddd6),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Edit profile',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Color(0xff0f1923),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: GestureDetector(
                onTap: _uploading ? null : _changePhoto,
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 36,
                      backgroundColor: const Color(0xffe8f0f6),
                      backgroundImage: _photoUrl.isEmpty ? null : NetworkImage(_photoUrl),
                      child: _uploading
                          ? const CircularProgressIndicator(strokeWidth: 2)
                          : _photoUrl.isEmpty
                              ? const Icon(Icons.person, size: 36, color: Color(0xff003e6d))
                              : null,
                    ),
                    const SizedBox(height: 6),
                    Text(_photoUrl.isEmpty ? 'Add photo' : 'Change photo',
                        style: const TextStyle(fontSize: 13, color: Color(0xff007398))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 12),
            CountryPicker(
              value: _country,
              unlistedName: widget.user.storedCountry.isEmpty ? null : widget.user.storedCountry,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
              onChanged: (c) => setState(() {
                if (c.code != _country?.code) _cityId = null; // a new country resets the city
                _country = c;
              }),
            ),
            const SizedBox(height: 12),
            CityPicker(
              // an unknown stored country keeps its stored code (if any) for the city
              countryCode: _country?.code ?? widget.user.countryCode,
              value: _cityId,
              onChanged: (id) => setState(() => _cityId = id),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: GestureDetector(
                onTap: _saving ? null : _save,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: _saving
                        ? const Color(0xff003e6d).withValues(alpha: 0.6)
                        : const Color(0xff003e6d),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Save changes',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
