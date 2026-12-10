import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/policy.dart';
import '../../data/languages.dart';
import '../../providers/account_providers.dart';
import '../../services/auth_service.dart';
import '../../services/country_codes.dart';
import '../../services/password_rules.dart';
import '../../services/session.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/city_picker.dart';
import '../../widgets/country_picker.dart';

/// The consent the person gives at sign-up (stored as consentAt + policyVersion by
/// the server). It names the faith-related data plainly. Wording to be checked by ISP.
const consentText =
    'I understand that ISP is a Christian organisation, so being a member may show my '
    'religious beliefs or my interest in faith-based education. I agree that ISP stores '
    'and uses my name, email, country, city and language as described in the privacy '
    'policy.';

/// Sign-up: name, email, password, country, city, language and consent.
///
/// Two steps behind one button: the sign-in is created in Firebase Auth, then the
/// rest goes to the server (completeSignUp). If the app stopped in between, the person
/// comes back here signed in, and only the second part is shown ("finish").
class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  Country? _country;
  String? _cityId;
  String _language = 'English';
  bool _consent = false;
  bool _loading = false;
  String? _error;

  late final Session _session = ref.read(sessionProvider);

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _session.addListener(_rebuild); // signed in half-way: switch to "finish"
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getString(selectedLanguageKey);
      if (mounted && saved != null && appLanguages.any((l) => l.$1 == saved)) {
        setState(() => _language = saved);
      }
    });
  }

  @override
  void dispose() {
    _session.removeListener(_rebuild);
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Signed in without an account: only the profile part is left to do.
  bool get _finishing => _session.user != null && !_creating;

  /// This screen just created the sign-in and is saving the rest: keep the full form
  /// on screen (if saving fails, it becomes "finish", without email and password).
  bool _creating = false;

  bool get _canSubmit =>
      _name.text.trim().isNotEmpty &&
      (_finishing || (_email.text.trim().isNotEmpty && passwordMeetsRules(_password.text))) &&
      _country != null &&
      _consent;

  Future<void> _submit() async {
    if (!_canSubmit || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    final auth = ref.read(authServiceProvider);
    try {
      if (!_finishing) {
        try {
          _creating = true;
          await auth.createLogin(_email.text, _password.text);
        } catch (e) {
          _creating = false;
          _fail(AuthMessages.signUp(errorCodeOf(e)));
          return;
        }
      }
      await auth.completeSignUp(
        name: _name.text.trim(),
        country: _country!.name,
        countryCode: _country!.code,
        cityId: _cityId,
        language: _language,
        consent: _consent,
      );
      // best effort: the next screen can send it again
      await auth.sendConfirmationEmail().catchError((Object e) => debugPrint('verify email: $e'));
      // the router moves on to "Confirm your email"
    } on FirebaseException catch (e) {
      // the server's own words for a refused answer; otherwise something general
      final serverSaid = e.code == 'invalid-argument' || e.code == 'failed-precondition';
      _fail(serverSaid && e.message != null ? e.message! : AuthMessages.signUp(e.code));
    } catch (e) {
      _fail(AuthMessages.generic);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _fail(String message) {
    if (mounted) {
      setState(() {
        _creating = false;
        _error = message;
        _loading = false;
      });
    }
  }

  Future<void> _openPolicy() async {
    final ok = await launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("Couldn't open the privacy policy.")));
    }
  }

  Future<void> _startOver() async {
    await ref.read(authServiceProvider).signOut();
    if (mounted) context.go('/sign-in');
  }

  @override
  Widget build(BuildContext context) {
    final finishing = _finishing;
    final gap = const SizedBox(height: 16);
    return AuthPage(
      title: finishing ? 'Finish signing up' : 'Create your account',
      subtitle: finishing
          ? 'A few details are still missing.'
          : 'An ISP admin approves every new account.',
      onBack: finishing ? null : () => context.go('/sign-in'),
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          textInputAction: TextInputAction.next,
          maxLength: 80,
          onChanged: (_) => setState(() {}),
          decoration: authInputDecoration('Display name').copyWith(counterText: ''),
        ),
        if (!finishing) ...[
          gap,
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  decoration: authInputDecoration('Email'),
                ),
                gap,
                PasswordField(
                  controller: _password,
                  showRules: true,
                  autofillHints: const [AutofillHints.newPassword],
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
        ],
        gap,
        CountryPicker(
          value: _country,
          decoration: authInputDecoration('Country'),
          onChanged: (c) => setState(() {
            if (c.code != _country?.code) _cityId = null; // a new country resets the city
            _country = c;
          }),
        ),
        gap,
        CityPicker(
          countryCode: _country?.code,
          value: _cityId,
          onChanged: (id) => setState(() => _cityId = id),
          decoration: authInputDecoration('City'),
        ),
        gap,
        DropdownButtonFormField<String>(
          initialValue: _language,
          key: ValueKey(_language), // follows the saved language once it is loaded
          decoration: authInputDecoration('Language'),
          items: [
            for (final (name, flag) in appLanguages)
              DropdownMenuItem(value: name, child: Text('$flag  $name')),
          ],
          onChanged: (v) => setState(() => _language = v ?? _language),
        ),
        const SizedBox(height: 20),
        _ConsentBox(
          value: _consent,
          onChanged: (v) => setState(() => _consent = v),
          onOpenPolicy: _openPolicy,
        ),
        const SizedBox(height: 20),
        if (_error != null) ...[AuthMessage(_error!), gap],
        PrimaryButton(
          label: finishing ? 'Finish' : 'Create account',
          loading: _loading,
          onPressed: _canSubmit ? _submit : null,
        ),
        const SizedBox(height: 16),
        if (finishing)
          Center(child: SecondaryButton(label: 'Sign out and start again', onPressed: _startOver))
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Already have an account?', style: TextStyle(color: AuthColors.grey)),
              SecondaryButton(label: 'Sign in', onPressed: () => context.go('/sign-in')),
            ],
          ),
      ],
    );
  }
}

class _ConsentBox extends StatelessWidget {
  const _ConsentBox({required this.value, required this.onChanged, required this.onOpenPolicy});

  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpenPolicy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
      decoration: BoxDecoration(
        border: Border.all(color: AuthColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: value,
                  activeColor: AuthColors.royalBlue,
                  onChanged: (v) => onChanged(v ?? false),
                ),
                Expanded(
                  child: GestureDetector(
                    onTap: () => onChanged(!value),
                    child: const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(consentText,
                          style: TextStyle(fontSize: 13, height: 1.4, color: Color(0xff333333))),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: SecondaryButton(label: 'Read the privacy policy', onPressed: onOpenPolicy),
          ),
        ],
      ),
    );
  }
}
