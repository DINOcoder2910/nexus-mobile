// The iPad's copy of the laptop's renderers (Sources/Render/WebRender.swift loads it in a hidden web view, offline): KaTeX at the
// laptop's version for maths SwiftMath can't read, and the tutor's chemistry diagrams drawn by the laptop's own code (the Molecules tool's
// Lewis structure, the VSEPR chart's shape, the Born–Haber cycle), frozen to PNG as nexus renderer/src/app/tutorboard.js does.
// Built by tools/render/build.mjs from a nexus checkout; the chem part below follows tutorboard.js's chemSvg / freezeSvg / svgToPng.
import katex from 'katex';
import { diagram, cellAt } from 'nexus/studyvsepr.js';
import { cycle, cycleSvg, COMPOUNDS } from 'nexus/studyenthalpy.js';
import { createMolTool } from 'nexus/app/studymol.js';
import { MOL_CSS } from 'nexus/app/studymolpage.js';
import { h } from 'nexus/ui.js';
import { vectorsSvg, forcesSvg } from 'desktop/tutor/widgets.ts';
import { circuitSvg, econSvg, titrationSvg } from 'desktop/tutor/diagrams.ts';
import { beamSvg, shaftSvg, stressStrainSvg, mohrSvg, trussSvg, bodeSvg, bucklingSvg, wallSvg, vibrationSvg, pipeSvg, sectionSvg } from 'desktop/tutor/engineering.ts';
import { taylorSvg, riemannSvg, slopeFieldSvg, distributionSvg, vectorFieldSvg, phasePortraitSvg, contourSvg } from 'desktop/tutor/maths.ts';
import { kineticsSvg, moSvg, crystalFieldSvg, energySvg, boltzmannSvg, orbitalsSvg, galvanicSvg, spectrumSvg, phaseSvg, equilibriumSvg, bornHaberSvg } from 'desktop/tutor/chemistry.ts';
import { blackbodySvg, fieldSvg, waveSvg, projectileSvg, lensSvg, pvSvg, unitCircleSvg, fourierSvg, argandSvg, rcSvg, phasorSvg } from 'desktop/tutor/physics.ts';

// ---- maths: KaTeX into #out, its box measured for the app's snapshot
// maxW, maxH: the part of the page the app can photograph (on screen). A formula bigger than that is laid out smaller to fit, and `k` says
// by how much, so the app scales the photograph back up to the size asked for.
window.nexusMath = async (tex, display, size, color, maxW, maxH) => {
  const out = document.getElementById('out');
  out.style.color = color || '#000';
  const lay = async (px) => {
    out.style.fontSize = px + 'px';
    await facesIn(out);
    return out.getBoundingClientRect();
  };
  try { out.innerHTML = katex.renderToString(String(tex), { displayMode: !!display, throwOnError: true, strict: 'ignore' }); } catch (e) { out.innerHTML = ''; return { ok: false, error: String(e && e.message || e) }; }
  let r = await lay(size), k = 1;
  if (maxW > 0 && maxH > 0 && (r.width > maxW || r.height > maxH)) {
    k = Math.min(maxW / r.width, maxH / r.height) * 0.98;
    r = await lay(size * k);
  }
  return { ok: true, x: r.left, y: r.top, w: Math.ceil(r.width), h: Math.ceil(r.height), k };
};
window.nexusFontsReady = () => document.fonts.ready.then(() => true);

// Every KaTeX face the formula in `el` uses, loaded before it is measured. WebKit starts a face's download only when a layout needs it,
// and document.fonts.ready doesn't wait for a load that hasn't started, so awaiting it alone measured the first formula in the fallback
// font: the photograph, taken once KaTeX's font was in, was cut at the narrower width (the "4" of "2x + 6 = 14" lost its right half).
async function facesIn(el) {
  const seen = new Set(), loads = [];
  for (const e of [el, ...el.querySelectorAll('*')]) {
    const words = [...e.childNodes].filter((n) => n.nodeType === 3).map((n) => n.data).join('');
    if (!words.trim()) continue;
    const cs = getComputedStyle(e);
    const face = `${cs.fontStyle} ${cs.fontWeight} 16px ${cs.fontFamily.split(',')[0].trim()}`;
    if (seen.has(face)) continue;
    seen.add(face);
    loads.push(document.fonts.load(face, words).catch(() => []));
  }
  await Promise.all(loads);
  await document.fonts.ready;
}

// ---- chemistry diagrams
const SUB = { 0: '₀', 1: '₁', 2: '₂', 3: '₃', 4: '₄', 5: '₅', 6: '₆', 7: '₇', 8: '₈', 9: '₉' };
let MOL = null;
const molTool = () => MOL || (MOL = createMolTool(h('div'), {}));
function chemSvg(s) {
  if (s.kind === 'lewis') { const svg = molTool().lewisFor(s.molecule); return svg ? { svg, vars: molVars() } : null; }
  if (s.kind === 'vsepr') {
    const cell = s.bp != null ? cellAt(s.bp, s.lp) : molTool().vseprCellOf(s.molecule);
    return cell ? { svg: diagram(cell, { size: 220, mode: 'mg' }) } : null;
  }
  if (s.kind === 'cycle') {
    const f = String(s.compound || '').replace(/\d/g, (d) => SUB[d]);
    const c = COMPOUNDS.find((x) => x.f.toLowerCase() === f.toLowerCase());
    return c ? { svg: cycleSvg(cycle(c.f)) } : null;
  }
  return null;
}
let LIGHT = null, MOLV = null;
function lightVars() {
  if (LIGHT) return LIGHT; LIGHT = [];
  for (const sh of document.styleSheets) { let rules; try { rules = sh.cssRules; } catch { continue; } for (const r of rules) if (r.selectorText === ':root' && r.style) for (const p of r.style) if (p.startsWith('--')) LIGHT.push([p, r.style.getPropertyValue(p)]); }
  return LIGHT;
}
function molVars() {
  if (MOLV) return MOLV;
  const m = /:host\{([^}]*)\}/.exec(MOL_CSS); MOLV = [];
  if (m) for (const d of m[1].split(';')) { const k = d.indexOf(':'); const p = d.slice(0, k).trim(); if (p.startsWith('--')) MOLV.push([p, d.slice(k + 1).trim()]); }
  return MOLV;
}
const PAINT = ['fill', 'fill-opacity', 'stroke', 'stroke-width', 'stroke-opacity', 'stroke-dasharray', 'stroke-linecap', 'stroke-linejoin', 'opacity', 'font-family', 'font-size', 'font-weight', 'font-style', 'font-variant-numeric', 'text-anchor', 'dominant-baseline', 'paint-order'];
// crop >= 0: the picture cut to what is drawn in it, with that margin (a small molecule in a big drawing area is not lost in white);
// full: the drawing area's width before the cut, so the caller keeps the picture's scale
function freezeSvg(svgText, vars = [], crop = -1) {
  const host = h('div', { 'aria-hidden': 'true', style: 'position:fixed;left:-12000px;top:0;pointer-events:none' });
  for (const [p, v] of [...lightVars(), ...vars]) host.style.setProperty(p, v);
  host.innerHTML = svgText; document.body.append(host);
  try {
    const svg = host.querySelector('svg'); if (!svg) return null;
    const vb = svg.viewBox && svg.viewBox.baseVal, full = (vb && vb.width) || +svg.getAttribute('width') || 300;
    let W = full, H = (vb && vb.height) || +svg.getAttribute('height') || 300, view = null;
    if (crop >= 0) { try { const b = svg.getBBox(); if (b.width > 4 && b.height > 4) { view = [b.x - crop, b.y - crop, b.width + 2 * crop, b.height + 2 * crop].map((v) => Math.round(v * 10) / 10); W = view[2]; H = view[3]; } } catch {} }
    const clone = svg.cloneNode(true), src = [svg, ...svg.querySelectorAll('*')], dst = [clone, ...clone.querySelectorAll('*')];
    src.forEach((e, i) => {
      const cs = getComputedStyle(e), d = dst[i];
      for (const a of [...d.attributes]) if (/var\(/.test(a.value)) d.removeAttribute(a.name);
      for (const p of PAINT) { const v = cs.getPropertyValue(p); if (v) d.style.setProperty(p, v); }
    });
    clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg'); clone.setAttribute('width', W); clone.setAttribute('height', H); clone.removeAttribute('class');
    if (view) clone.setAttribute('viewBox', view.join(' '));
    return { svg: new XMLSerializer().serializeToString(clone), w: W, h: H, full };
  } finally { host.remove(); }
}
// pad > 0: on a white card that much bigger on every side (a printed figure, readable on a dark board too)
async function svgToPng(svg, w, hh, scale = 3, pad = 0) {
  const img = new Image(); img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg); await img.decode();
  const cv = document.createElement('canvas'); cv.width = Math.round((w + 2 * pad) * scale); cv.height = Math.round((hh + 2 * pad) * scale);
  const g = cv.getContext('2d');
  if (pad > 0) { g.fillStyle = '#FFFFFF'; g.beginPath(); if (g.roundRect) g.roundRect(0, 0, cv.width, cv.height, 10 * scale); else g.rect(0, 0, cv.width, cv.height); g.fill(); }
  g.drawImage(img, pad * scale, pad * scale, w * scale, hh * scale);
  return cv.toDataURL('image/png').replace(/^data:image\/png;base64,/, '');
}
const CHEM_PAD = 12; // the white card round a chem diagram
// the picture of a tutor chem step ({kind, molecule | compound | bp, lp}): { png (base64), w, h, full } in board units (cropped to the
// drawing, on a white card; full: the uncropped width, for its scale), or { error }
window.nexusChem = async (s) => {
  let c = null; try { c = chemSvg(s || {}); } catch (e) { return { error: String(e && e.message || e) }; }
  if (!c || !c.svg) return { error: 'Nexus has no ' + (s && s.kind) + ' diagram for ' + ((s && (s.molecule || s.compound)) || (s && s.bp + '/' + s.lp)) };
  const f = freezeSvg(c.svg, c.vars || [], 6); if (!f) return { error: 'no picture' };
  try { return { png: await svgToPng(f.svg, f.w, f.h, 3, CHEM_PAD), w: f.w + 2 * CHEM_PAD, h: f.h + 2 * CHEM_PAD, full: f.full + 2 * CHEM_PAD }; } catch (e) { return { error: String(e && e.message || e) }; }
};
// ---- the tutor's picture widgets (the laptop's desktop/src/tutor widgets.ts and diagrams.ts): vectors, forces, a circuit, an economics
// diagram, a titration curve, the engineering and chemistry pictures (engineering.ts, chemistry.ts), drawn from the step's numbers. { png (base64), w, h (board units, card included), plot? (where the
// diagram's own coordinates are, card included, so a step can point at {"in": id, "at": [x, y]}) } or { error }
const WIDGETS = { vectors: vectorsSvg, forces: forcesSvg, circuit: circuitSvg, econ: econSvg, titration: titrationSvg,
  taylor: taylorSvg, riemann: riemannSvg, buckling: bucklingSvg, wall: wallSvg, vibration: vibrationSvg, kinetics: kineticsSvg, slopefield: slopeFieldSvg, distribution: distributionSvg, rc: rcSvg, phasor: phasorSvg, vectorfield: vectorFieldSvg, pipe: pipeSvg, section: sectionSvg, mo: moSvg,
  phaseportrait: phasePortraitSvg, contour: contourSvg, crystalfield: crystalFieldSvg, blackbody: blackbodySvg,
  beam: beamSvg, shaft: shaftSvg, stress: stressStrainSvg, mohr: mohrSvg, energy: energySvg, boltzmann: boltzmannSvg, orbitals: orbitalsSvg, galvanic: galvanicSvg, spectrum: spectrumSvg, phase: phaseSvg, equilibrium: equilibriumSvg, field: fieldSvg, wave: waveSvg, projectile: projectileSvg, bornhaber: bornHaberSvg, lens: lensSvg, pv: pvSvg, unitcircle: unitCircleSvg, truss: trussSvg, fourier: fourierSvg, argand: argandSvg, bode: bodeSvg };
window.nexusWidget = async (s) => {
  const make = WIDGETS[s && s.kind];
  if (!make) return { error: 'no ' + (s && s.kind) + ' widget here' };
  try {
    const m = make(s), P = CHEM_PAD;
    const plot = m.plot ? { X0: m.plot.X0 + P, X1: m.plot.X1 + P, Y0: m.plot.Y0 + P, Y1: m.plot.Y1 + P, x: m.plot.x, y: m.plot.y } : null;
    return { png: await svgToPng(m.svg, m.w, m.h, 3, P), w: m.w + 2 * P, h: m.h + 2 * P, plot };
  } catch (e) { return { error: String(e && e.message || e) }; }
};
window.nexusRenderReady = true;
