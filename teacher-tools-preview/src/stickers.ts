export interface ClassroomSticker {
  id: string;
  label: string;
  keywords: string;
  width: number;
  height: number;
  svg: string;
}

export const CLASSROOM_STICKERS: ClassroomSticker[] = [
  {
    id: 'coord-grid',
    label: 'Coordinate Grid',
    keywords: 'math graph axes coordinate cartesian',
    width: 240,
    height: 240,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="240" viewBox="0 0 240 240"><rect width="240" height="240" fill="#ffffff" stroke="#d7e1e6"/><g stroke="#dbe5ea" stroke-width="1"><path d="M40 0v240M80 0v240M160 0v240M200 0v240M0 40h240M0 80h240M0 160h240M0 200h240"/></g><path d="M120 8v224M8 120h224" stroke="#173348" stroke-width="2.5"/><path d="M120 4l-6 12h12zM236 120l-12-6v12z" fill="#173348"/><text x="220" y="110" font-family="Arial" font-size="14" fill="#173348">x</text><text x="128" y="20" font-family="Arial" font-size="14" fill="#173348">y</text></svg>',
  },
  {
    id: 'right-triangle',
    label: 'Right Triangle',
    keywords: 'geometry triangle pythagoras angle',
    width: 220,
    height: 180,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="220" height="180" viewBox="0 0 220 180"><polygon points="30,150 30,30 190,150" fill="#e8f5f3" stroke="#137b76" stroke-width="3"/><polyline points="30,130 50,130 50,150" fill="none" stroke="#137b76" stroke-width="2"/><text x="14" y="95" font-family="Arial" font-size="14" fill="#173348">a</text><text x="106" y="168" font-family="Arial" font-size="14" fill="#173348">b</text><text x="116" y="80" font-family="Arial" font-size="14" fill="#173348">c</text></svg>',
  },
  {
    id: 'fraction-circle',
    label: 'Fraction Quarters',
    keywords: 'math fraction pie circle quarters',
    width: 180,
    height: 180,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="180" height="180" viewBox="0 0 180 180"><circle cx="90" cy="90" r="72" fill="#fff" stroke="#173348" stroke-width="3"/><path d="M90,90 L90,18 A72,72 0 0,1 162,90 Z" fill="#137b76" opacity="0.75"/><line x1="90" y1="18" x2="90" y2="162" stroke="#173348" stroke-width="2"/><line x1="18" y1="90" x2="162" y2="90" stroke="#173348" stroke-width="2"/></svg>',
  },
  {
    id: 'venn-diagram',
    label: 'Venn Diagram',
    keywords: 'compare contrast sets venn circles',
    width: 240,
    height: 160,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="240" height="160" viewBox="0 0 240 160"><circle cx="88" cy="80" r="62" fill="#137b76" fill-opacity="0.18" stroke="#137b76" stroke-width="2.5"/><circle cx="152" cy="80" r="62" fill="#3b82f6" fill-opacity="0.18" stroke="#2563eb" stroke-width="2.5"/></svg>',
  },
  {
    id: 'bar-chart',
    label: 'Bar Chart',
    keywords: 'data statistics graph bar chart',
    width: 220,
    height: 160,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="220" height="160" viewBox="0 0 220 160"><path d="M26 20v116h174" fill="none" stroke="#173348" stroke-width="2.5"/><rect x="44" y="76" width="26" height="60" fill="#137b76"/><rect x="86" y="44" width="26" height="92" fill="#2563eb"/><rect x="128" y="60" width="26" height="76" fill="#d97706"/><rect x="170" y="32" width="24" height="104" fill="#137b76"/></svg>',
  },
  {
    id: 'clock-face',
    label: 'Clock Face',
    keywords: 'time clock analog activity',
    width: 160,
    height: 160,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160" viewBox="0 0 160 160"><circle cx="80" cy="80" r="68" fill="#fffef8" stroke="#173348" stroke-width="3"/><circle cx="80" cy="80" r="4" fill="#173348"/><path d="M80 22v8M80 130v8M22 80h8M130 80h8" stroke="#5a7281" stroke-width="2.5"/><line x1="80" y1="80" x2="80" y2="38" stroke="#173348" stroke-width="3" stroke-linecap="round"/><line x1="80" y1="80" x2="112" y2="80" stroke="#137b76" stroke-width="3" stroke-linecap="round"/></svg>',
  },
  {
    id: 'star-stamp',
    label: 'Star Sticker',
    keywords: 'reward star great work praise',
    width: 140,
    height: 140,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="140" height="140" viewBox="0 0 140 140"><polygon points="70,12 87,48 127,54 98,82 105,122 70,103 35,122 42,82 13,54 53,48" fill="#facc15" stroke="#b45309" stroke-width="3" stroke-linejoin="round"/></svg>',
  },
  {
    id: 'check-stamp',
    label: 'Check Badge',
    keywords: 'done check complete correct stamp',
    width: 140,
    height: 140,
    svg: '<svg xmlns="http://www.w3.org/2000/svg" width="140" height="140" viewBox="0 0 140 140"><circle cx="70" cy="70" r="56" fill="#dcfce7" stroke="#16a34a" stroke-width="4"/><polyline points="42,72 62,92 100,48" fill="none" stroke="#15803d" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  },
];

export function stickerToDataUrl(svg: string): string {
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
}
