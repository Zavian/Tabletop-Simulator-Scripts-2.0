// Builds every theme below into themes/<id>.tts-theme.json from the default Dark theme,
// then checks text contrast. Run: node themes/build.mjs   (exits 1 if any pair fails)
import fs from 'node:fs';

const here = new URL('.', import.meta.url);
const dark = JSON.parse(fs.readFileSync(new URL('dark.tts-theme.json', here), 'utf8'));

// Each theme names its surfaces darkest -> lightest, its text, one accent and a line colour.
// `menu` tunes the right-click menu: opaque fill, a hover row you can find, visible separators.
const THEMES = {
  candlelight: {
    name: 'Candlelight', description: 'Warm ink, parchment text, one gold accent.',
    C: {
      chrome: '110E0B', window: '1A1612', control: '221D17', input: '15120F', raised: '241F19',
      hover: '2E261C', select: '3D3020', tooltip: '0F0C0A',
      text: 'EDE4D3', text2: 'B8AC95', textSoft: 'E3D9C6', disabled: '7F7566', handle: '5A4E3E', muted: '9A8F7C',
      accent: 'D8A64B', accentHover: 'E4B661', accentPress: 'EFC678', onAccent: '1A1208',
      line: 'E8D5B0', tint: 'A89270', icon: 'CDBF9F',
    },
    lines: { border: '26', divider: '1A' },
  },
  lantern: {
    name: 'Lantern', description: 'Candlelight tuned for reading menus: solid panels, clear rows.',
    C: {
      chrome: '0F0C0A', window: '181410', control: '231D17', input: '120F0C', raised: '262019',
      hover: '3A2E1E', select: '4A3920', tooltip: '0C0A08',
      text: 'F2EADB', text2: 'C2B69E', textSoft: 'E8DFCC', disabled: '857A69', handle: '625544', muted: 'A3977F',
      accent: 'E0AE52', accentHover: 'EBBE6A', accentPress: 'F3CC82', onAccent: '1A1208',
      line: 'EAD8B4', tint: 'B09A74', icon: 'D6C8A6',
    },
    lines: { border: '33', divider: '2E' },
    menu: { background: 'FF', blur: false },
    controls: { density: 1.1 },
  },
  slate: {
    name: 'Slate', description: 'Cool, neutral and high-clarity. Blue marks what you can act on.',
    C: {
      chrome: '0D1015', window: '151A21', control: '1D232C', input: '11151B', raised: '222934',
      hover: '263244', select: '2C3D58', tooltip: '0A0D11',
      text: 'E9EDF3', text2: 'AAB4C2', textSoft: 'DCE2EA', disabled: '6F7988', handle: '4B5667', muted: '8C97A7',
      accent: '7AB0FF', accentHover: '94C0FF', accentPress: 'ADCFFF', onAccent: '0A1322',
      line: 'C9D5E6', tint: '8FA3BF', icon: 'B9C4D3',
    },
    lines: { border: '2E', divider: '29' },
    menu: { background: 'FF', blur: false },
    controls: { density: 1.1 },
  },
  nightwatch: {
    name: 'Nightwatch', description: 'Maximum contrast: near-black panels, bright text, amber focus, bigger text.',
    C: {
      chrome: '050505', window: '0D0D0E', control: '18181A', input: '0A0A0B', raised: '1E1E21',
      hover: '3A321C', select: '4A3F1E', tooltip: '000000',
      text: 'FAF8F2', text2: 'D0CEC6', textSoft: 'EFEDE6', disabled: '8C8A83', handle: '66645E', muted: 'A8A69E',
      accent: 'F2C14E', accentHover: 'F6CE6C', accentPress: 'FADB8A', onAccent: '141008',
      line: 'FFFFFF', tint: 'B8AE90', icon: 'E6E3DA',
    },
    lines: { border: '3D', divider: '38' },
    menu: { background: 'FF', blur: false },
    controls: { textScale: 1.1, density: 1.15 },
  },
};

// Dark's RGB -> token. Each role keeps its own alpha.
const REMAP = {
  C86E1E: 'accent', DC7921: 'accentHover', F08424: 'accentPress', DC8232: 'accent',
  '43301E': 'select', '36291E': 'hover',
  '1E1E1E': 'window', '191919': 'chrome', '181818': 'control', '141414': 'input', '151515': 'tooltip',
  '222222': 'control', '272727': 'raised',
  F0F0F0: 'text', B1B1B1: 'text2', DCDCDC: 'textSoft', '8E8E8E': 'disabled', '686868': 'handle', '808080': 'muted',
  '000000': 'onAccent', '7F9BC1': 'tint',
};
// Table, sky, player colours, semantics and measurement stay as they are.
const KEEP = /^(pure|player|measurement|icon(Success|Info|Action|Add|Remove|Setting)$|warning$|caution$|notification$|bevelHighlight$|broadcastBackground$)/;

function build({ C, lines, menu, controls }) {
  const exact = {
    border: C.line + lines.border, divider: C.line + lines.divider,
    sliderTrack: C.line + '30', scrollbarTrack: C.line + '14',
    textSelection: C.accent + '66', textCursor: C.text + 'FF',
    contextMenuChip: C.accent + '24', contextMenuChipBorder: C.accent + '59',
    tooltipBorder: C.accent + '55', tooltipText: C.text + 'FF',
    inlineCodeBackground: C.line + '1F', previewBackground: C.line + '0F',
    primaryButtonDisabledText: C.onAccent + '99',
    // Icons in the text family; only active/selected things wear the accent.
    icons: C.icon + 'FF', buttonIcons: C.icon + 'FF', quietButtonIcons: C.icon + 'FF', listItemIcons: C.icon + 'FF',
    libraryIcons: C.icon + 'FF', closeButton: C.icon + 'FF',
    shadow: '00000066', bevelShadow: '000000FF',
  };
  if (menu) {
    Object.assign(exact, {
      contextMenuBackground: C.window + menu.background,
      contextMenuText: C.text + 'FF',
      contextMenuHover: C.hover + 'FF',
    });
  }
  const palette = {};
  for (const [role, value] of Object.entries(dark.appearance.palette)) {
    const rgb = value.slice(1, 7).toUpperCase(), a = value.slice(7) || 'FF';
    if (exact[role]) palette[role] = '#' + exact[role];
    else if (KEEP.test(role) || !REMAP[rgb]) palette[role] = value;
    else palette[role] = '#' + C[REMAP[rgb]] + a;
  }
  const blur = { ...dark.appearance.blur };
  if (menu && menu.blur === false) blur.contextMenu = false;
  return { palette, blur, ...(controls ? { controls } : {}) };
}

// --- contrast: WCAG ratio, translucent backgrounds composited over the theme's darkest chrome ---
const rgbOf = h => [0, 2, 4].map(i => parseInt(h.slice(1 + i, 3 + i), 16));
const alphaOf = h => (h.length > 7 ? parseInt(h.slice(7, 9), 16) / 255 : 1);
const over = (fg, bg) => rgbOf(fg).map((c, i) => c * alphaOf(fg) + bg[i] * (1 - alphaOf(fg)));
const lum = rgb => { const [r, g, b] = rgb.map(v => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const ratio = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
const PAIRS = [
  ['text', 'windowBackground'], ['secondaryText', 'windowBackground'], ['headingText', 'windowBackground'],
  ['buttonText', 'buttonBackground'], ['buttonHoveredText', 'buttonHover'], ['buttonSelectedText', 'buttonSelected'],
  ['primaryButtonText', 'primaryButton'], ['tooltipText', 'tooltipBackground'], ['inputTextActive', 'inputBackground'],
  ['chatInputText', 'chatInputControls'], ['listItemText', 'listItemSelected'], ['selectedTabText', 'selectedTab'],
  ['contextMenuText', 'contextMenuBackground'], ['contextMenuText', 'contextMenuHover'],
  ['contextMenuText', 'contextMenuChip', 'contextMenuBackground'],
  ['icons', 'contextMenuBackground', null, 3], ['buttonDisabledText', 'buttonBackground', null, 3],
];

let fail = 0;
for (const [id, t] of Object.entries(THEMES)) {
  const appearance = build(t);
  const theme = { format: 'tts-theme', version: 1, name: t.name, description: t.description, base: 'dark', appearance };
  fs.writeFileSync(new URL(`${id}.tts-theme.json`, here), JSON.stringify(theme, null, 2) + '\n');
  const p = appearance.palette, backdrop = rgbOf('#' + t.C.chrome);
  const rows = PAIRS.map(([fg, bg, under, min = 4.5]) => {
    const base = under ? over(p[under], backdrop) : backdrop;
    const b = over(p[bg], base), r = ratio(over(p[fg], b), b);
    if (r < min) fail++;
    return `${r < min ? 'FAIL' : 'ok  '} ${r.toFixed(2).padStart(5)}  ${fg} on ${bg}`;
  });
  console.log(`\n${t.name}\n` + rows.join('\n'));
}
process.exit(fail ? 1 : 0);
