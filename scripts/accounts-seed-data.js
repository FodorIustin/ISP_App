// Test accounts for the local emulators, one in each state (scripts/seed-map-emulators.js
// adds them after the map's test teachers). Sign in with EMAIL and the password below.
// Emails use example.com, a domain reserved for examples, so no real person has them.
'use strict';

const PASSWORD = 'emulator1';
const BUCHAREST = '1159151263';
const CLUJ = '1159147889';

// [login, name, status, role, emailVerified, country, code, city]
const ACCOUNTS = [
  ['admin', 'Ada Admin', 'approved', 'admin', true, 'Romania', 'RO', BUCHAREST],
  ['teacher', 'Tom Teacher', 'approved', 'teacher', true, 'Romania', 'RO', CLUJ],
  ['pending', 'Paula Pending', 'pending', 'teacher', true, 'Moldova', 'MD', null],
  ['unverified', 'Uma Unverified', 'unverified', 'teacher', false, 'Hungary', 'HU', null],
];

module.exports = { PASSWORD, ACCOUNTS };
