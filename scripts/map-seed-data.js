// The test teachers for the local emulators (scripts/seed-map-emulators.js), kept apart so
// that functions/test/seed_data.test.js can check them without touching any emulator.
'use strict';

const BUCHAREST = '1159151263';
const CLUJ = '1159147889';
const IASI = '1159149403';
const TIMISOARA = '1159135835';
const SOFIA = '1159151147';
const TIRANA = '1159151117';
const WARSAW = '1159151299';
const BUDAPEST = '1159151257';
const BELGRADE = '1159151079';
const SKOPJE = '1159150073';
const CHISINAU = '1159150677';
const ULAANBAATAR = '1159150781';

// [login, name, country, code, city]
// Every city with a teacher is published (minCityCount 1) and gets a push pin: Bucharest,
// Cluj-Napoca, Iași (3 each), Timișoara (2), Sofia (3), Warsaw (3), Budapest (2),
// Chișinău (2), Tirana, Belgrade, Skopje (1 each). One Romanian teacher chose "Other /
// prefer not to say": the "Other cities" row. Mongolia (sensitive): never cities.
const USERS = [
  ['ana', 'Test Ana', 'Romania', 'RO', BUCHAREST], // account A
  ['ben', 'Test Ben', 'Romania', 'RO', CLUJ], //      account B
  ['ro3', 'Test Three', 'Romania', 'RO', BUCHAREST],
  ['ro4', 'Test Four', 'Romania', 'RO', BUCHAREST],
  ['ro5', 'Test Five', 'Romania', 'RO', CLUJ],
  ['ro6', 'Test Nineteen', 'Romania', 'RO', CLUJ],
  ['ro7', 'Test Twenty', 'Romania', 'RO', IASI],
  ['ro8', 'Test Twenty-One', 'Romania', 'RO', IASI],
  ['ro9', 'Test Twenty-Two', 'Romania', 'RO', IASI],
  ['ro10', 'Test Twenty-Three', 'Romania', 'RO', TIMISOARA], // Timișoara: 2, still a pin
  ['ro11', 'Test Twenty-Four', 'Romania', 'RO', TIMISOARA],
  ['ro12', 'Test Twenty-Five', 'Romania', 'RO', null], // "Other / prefer not to say"
  ['bg1', 'Test Six', 'Bulgaria', 'BG', SOFIA],
  ['bg2', 'Test Seven', 'Bulgaria', 'BG', SOFIA],
  ['bg3', 'Test Eight', 'Bulgaria', 'BG', SOFIA],
  ['al1', 'Test Nine', 'Albania', 'AL', TIRANA],
  ['pl1', 'Test Ten', 'Poland', 'PL', WARSAW],
  ['pl2', 'Test Twenty-Six', 'Poland', 'PL', WARSAW],
  ['pl3', 'Test Twenty-Seven', 'Poland', 'PL', WARSAW],
  // neighbours, so that bubbles collide and merge into clusters
  ['md1', 'Test Thirteen', 'Moldova', 'MD', CHISINAU],
  ['md2', 'Test Fourteen', 'Moldova', 'MD', CHISINAU],
  ['rs1', 'Test Fifteen', 'Serbia', 'RS', BELGRADE],
  ['hu1', 'Test Sixteen', 'Hungary', 'HU', BUDAPEST],
  ['hu2', 'Test Seventeen', 'Hungary', 'HU', BUDAPEST],
  ['mk1', 'Test Eighteen', 'North Macedonia', 'MK', SKOPJE],
  // ⚠ TEST ONLY: Mongolia stands in for a sensitive country; it is not a real one. Its
  // teachers chose a city, and the server must still never publish it
  ['mn1', 'Test Eleven', 'Mongolia', 'MN', ULAANBAATAR],
  ['mn2', 'Test Twelve', 'Mongolia', 'MN', ULAANBAATAR],
];
const PRIVACY = { sensitiveCountries: ['MN'], minCityCount: 1 };

module.exports = { USERS, PRIVACY };
