import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../services/password_rules.dart';

/// Shared look of the sign-in, sign-up and account-state screens (same style as the
/// app's first screens: logo, Royal Blue title, rounded fields, a 52-pt button).
class AuthColors {
  static const royalBlue = Color(0xff003e6d);
  static const teal = Color(0xff007398);
  static const border = Color(0xffe0ddd6);
  static const grey = Color(0xff888888);
  static const error = Color(0xffE24B4A);
  static const ok = Color(0xff2E7D4F);
}

InputDecoration authInputDecoration(String label, {Widget? suffixIcon, String? errorText}) =>
    InputDecoration(
      labelText: label,
      errorText: errorText,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AuthColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AuthColors.teal),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xffeeeeee)),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AuthColors.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AuthColors.error),
      ),
    );

/// A scrolling page with the logo, a title and a subtitle, then [children].
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.onBack,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final VoidCallback? onBack;

  /// Shown instead of the logo on the account-state screens (waiting, suspended…).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: onBack == null ? 60 : 16),
              if (onBack != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Back',
                    onPressed: onBack,
                  ),
                ),
              const SizedBox(height: 8),
              Center(
                child: icon == null
                    ? Image.asset('assets/images/logo.png', width: 140)
                    : Icon(icon, size: 64, color: AuthColors.royalBlue),
              ),
              const SizedBox(height: 24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold, color: AuthColors.royalBlue),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                Text(subtitle!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, height: 1.4, color: Color(0xff555555))),
              ],
              const SizedBox(height: 28),
              ...children,
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.loading = false});

  final String label;

  /// null = disabled.
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AuthColors.royalBlue,
          disabledBackgroundColor: Colors.grey.shade300,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 0,
        ),
        child: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Text(label, style: const TextStyle(fontSize: 16)),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(foregroundColor: AuthColors.teal, minimumSize: const Size(44, 44)),
      child: Text(label, style: const TextStyle(fontSize: 15)),
    );
  }
}

/// A message in a box: an error (red) or information (blue).
class AuthMessage extends StatelessWidget {
  const AuthMessage(this.text, {super.key, this.isError = true});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError ? AuthColors.error : AuthColors.teal;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isError ? Icons.error_outline : Icons.info_outline, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 14, height: 1.35, color: color),
                // read out by screen readers when it appears
                semanticsLabel: text),
          ),
        ],
      ),
    );
  }
}

/// Password field with a show/hide button. With [showRules], the rules are listed
/// under it and tick green as they are met while typing.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.showRules = false,
    this.onChanged,
    this.onSubmitted,
    this.autofillHints = const [AutofillHints.password],
  });

  final TextEditingController controller;
  final String label;
  final bool showRules;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String> autofillHints;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: widget.controller,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: widget.autofillHints,
          textInputAction: TextInputAction.done,
          onChanged: (v) {
            setState(() {}); // the rules below follow the typing
            widget.onChanged?.call(v);
          },
          onSubmitted: widget.onSubmitted,
          decoration: authInputDecoration(
            widget.label,
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              tooltip: _obscure ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        if (widget.showRules) ...[
          const SizedBox(height: 8),
          for (final rule in passwordRules) _RuleLine(rule.label, rule.test(text)),
        ],
      ],
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine(this.label, this.met);

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final color = met ? AuthColors.ok : AuthColors.grey;
    return Semantics(
      label: '$label: ${met ? 'done' : 'not yet'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 4, top: 2, bottom: 2),
        child: Row(
          children: [
            Icon(met ? Icons.check_circle : Icons.radio_button_unchecked, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 13, color: color)),
          ],
        ),
      ),
    );
  }
}

/// Firebase error code of an exception from Auth or a callable ('' if none).
String errorCodeOf(Object e) => e is FirebaseException ? e.code : '';
