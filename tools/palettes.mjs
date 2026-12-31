// Writes App/Sources/Look/PaletteTable.swift with Google's own colour library, so that the
// app needs no code for it. The library has to be bundled first:
//   npm install @material/material-color-utilities@0.4.0 esbuild
//   npx esbuild tools/palettes.mjs --bundle --platform=node --format=esm --outfile=build/palettes.mjs && node build/palettes.mjs
import {writeFileSync} from 'node:fs';
import {Hct, SchemeTonalSpot, MaterialDynamicColors} from '@material/material-color-utilities';

const colors = {lagoon: 0xff00838f, sky: 0xff3f7fe0, fern: 0xff3f8f52, iris: 0xff7a5fd0, rose: 0xffc7517a, ember: 0xffc4633f, honey: 0xffc98a1b};
const roles = [
  'primary', 'onPrimary', 'primaryContainer', 'onPrimaryContainer', 'secondaryContainer', 'onSecondaryContainer',
  'tertiary', 'tertiaryContainer', 'onTertiaryContainer', 'error', 'errorContainer', 'onErrorContainer',
  'surface', 'surfaceContainerLow', 'surfaceContainer', 'surfaceContainerHigh', 'surfaceContainerHighest',
  'onSurface', 'onSurfaceVariant', 'outline', 'outlineVariant',
];
const dynamic = new MaterialDynamicColors();
const hex = (n) => '0x' + (n & 0xffffff).toString(16).padStart(6, '0').toUpperCase();

function row(seed, dark, contrast) {
  const scheme = new SchemeTonalSpot(Hct.fromInt(seed), dark, contrast, '2025', 'phone');
  return roles.map((role) => {
    const color = MaterialDynamicColors[role] ?? dynamic[role]();
    return color.getArgb(scheme);
  });
}

// Catppuccin (MIT, https://github.com/catppuccin/catppuccin): Mocha in the dark, Latte in the light.
const mocha = {
  dark: ['cba6f7', '1e1e2e', '585074', 'f1e6ff', '443d5c', 'e6dcf8', '94e2d5', '2f4f52', 'c9f5ee', 'f38ba8', '5c3344', 'ffdbe4',
    '1e1e2e', '232334', '29293b', '313244', '45475a', 'cdd6f4', 'a6adc8', '7f849c', '45475a'],
  light: ['7c2fe3', 'ffffff', 'e3d3fb', '3b0f75', 'e6dcf5', '43345f', '179299', 'c4e6e8', '0b4a4e', 'd20f39', 'f8d3da', '6e0a20',
    'eff1f5', 'e9ecf1', 'e3e6ed', 'dce0e8', 'ccd0da', '4c4f69', '5c5f77', '7c7f93', 'bcc0cc'],
};
const strong = (row, dark) => row.map((color, i) =>
  ['onSurface', 'onSurfaceVariant', 'onSecondaryContainer', 'outline'].includes(roles[i]) ? (dark ? 0xf5f7ff : 0x1e1f2e) : color);

const lines = [];
const write = (name, dark, contrast, values) =>
  lines.push(`    "${name}-${dark ? 'dark' : 'light'}${contrast ? '-strong' : ''}": [${values.map(hex).join(', ')}],`);
for (const contrast of [0, 1]) for (const dark of [false, true]) {
  for (const [name, seed] of Object.entries(colors)) {
    const values = row(seed, dark, contrast);
    // Material's older, softer reds. The new ones shout.
    if (!contrast) {
      values[roles.indexOf('errorContainer')] = dark ? 0x8c1d18 : 0xffdad6;
      values[roles.indexOf('onErrorContainer')] = dark ? 0xffdad6 : 0x410002;
    }
    write(name, dark, contrast, values);
  }
  const values = mocha[dark ? 'dark' : 'light'].map((text) => parseInt(text, 16));
  write('mocha', dark, contrast, contrast ? strong(values, dark) : values);
}
writeFileSync(new URL('../App/Sources/Look/PaletteTable.swift', import.meta.url),
  `// Made by tools/palettes.mjs. Don't change it by hand.\n\n/// In the order of \`Tone\`.\nlet paletteTable: [String: [UInt32]] = [\n${lines.join('\n')}\n]\n`);

// Every pair of text and ground has to be readable: 4.5 to 1, or 7 to 1 with strong contrast.
const light = (n) => [16, 8, 0].map((s) => (n >> s & 255) / 255).map((c) => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
  .reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0);
let worst = 99;
for (const line of lines) {
  const [, name, list] = line.match(/"(.+)": \[(.+)\]/);
  const value = Object.fromEntries(list.split(', ').map((text, i) => [roles[i], Number(text)]));
  for (const [ink, paper] of [['onPrimary', 'primary'], ['onPrimaryContainer', 'primaryContainer'], ['onSecondaryContainer', 'secondaryContainer'],
    ['onTertiaryContainer', 'tertiaryContainer'], ['onErrorContainer', 'errorContainer'], ['onSurface', 'surfaceContainerHighest'], ['onSurfaceVariant', 'surface'],
    ['onSurfaceVariant', 'surfaceContainerHigh'], ['primary', 'surface'], ['primary', 'surfaceContainer']]) {
    const [a, b] = [light(value[ink]), light(value[paper])].sort((x, y) => y - x);
    const ratio = (a + 0.05) / (b + 0.05);
    worst = Math.min(worst, ratio);
    if (ratio < 4.5) console.log(`${name}: ${ink} on ${paper} is only ${ratio.toFixed(2)}`);
  }
}
console.log(lines.length, 'palettes, lowest contrast', worst.toFixed(2));
