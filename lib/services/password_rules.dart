/// The password rules, shown under the password field while typing.
///
/// Firebase Auth's password policy enforces the length and the number on the server
/// (Authentication → Settings → Password policy). It cannot express "at least one
/// letter" (only lower- or upper-case), so that rule is checked here only.
class PasswordRule {
  const PasswordRule(this.label, this.test);

  final String label;
  final bool Function(String password) test;
}

const int passwordMinLength = 8;

final List<PasswordRule> passwordRules = [
  PasswordRule('At least $passwordMinLength characters', (p) => p.length >= passwordMinLength),
  // any alphabet's letters count (á, ș, ж…)
  PasswordRule('At least one letter', (p) => RegExp(r'\p{L}', unicode: true).hasMatch(p)),
  // 0–9, the same digits Firebase's "numeric character" rule accepts
  PasswordRule('At least one number', (p) => RegExp(r'[0-9]').hasMatch(p)),
];

bool passwordMeetsRules(String password) => passwordRules.every((r) => r.test(password));
