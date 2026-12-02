const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "../modules/desktop/hyprland/shell");
const shader = fs.readFileSync(
  path.join(root, "shaders/atmosphere.frag"),
  "utf8",
);
const effect = fs.readFileSync(
  path.join(root, "qml/AtmosphereEffect.qml"),
  "utf8",
);
const state = fs.readFileSync(
  path.join(root, "qml/MusicReactiveState.qml"),
  "utf8",
);

function modeBody(name) {
  const start = shader.indexOf(`vec4 ${name}(`);
  assert.ok(start >= 0, `${name} shader exists`);
  const end = shader.indexOf("\nvec4 ", start + 1);
  return shader.slice(
    start,
    end < 0 ? shader.indexOf("\nvoid main()", start) : end,
  );
}

test("all atmosphere modes map audio onto their own geometry or motion", () => {
  const modes = [
    "aurora",
    "liquid",
    "nebula",
    "ripples",
    "geometry",
    "flow",
    "prism",
  ];
  for (const name of modes) {
    const body = modeBody(name);
    assert.match(body, /u\.audio\.x/, `${name} uses sustained energy`);
    assert.match(body, /u\.audio\.y/, `${name} uses the beat envelope`);
    assert.match(body, /u\.audio\.z/, `${name} uses treble`);
  }
});

test("Nebula warps cloud position and density in response to beats", () => {
  const body = modeBody("nebula");
  assert.match(body, /float energy = clamp\(u\.audio\.x/);
  assert.match(body, /drift \+= vec2\([\s\S]+?energy[\s\S]+?u\.audio\.y/);
  assert.match(body, /q \+= vec2\([\s\S]+?energy[\s\S]+?u\.audio\.y/);
  assert.match(body, /float gas = smoothstep\(0\.20 - energy/);
});

test("Prism bends refractive folds, not just their alpha, with bass and attacks", () => {
  const body = modeBody("prism");
  assert.match(body, /float energy = clamp\(u\.audio\.x/);
  assert.match(body, /float slope = [^;]+energy[^;]+u\.audio\.y/);
  assert.match(body, /float flex = [^;]+energy/);
  assert.match(body, /flex \+= [^;]+u\.audio\.y/);
  assert.match(body, /float fold = abs\(fract\(x \+ flex\)/);
});

test("audio switch zeroes the uniforms and keeps the existing event-driven demand", () => {
  assert.match(
    effect,
    /audioSync && animating \? Qt\.vector4d\(reactive\.sustain, reactive\.beatPulse, reactive\.treble, 0\) : Qt\.vector4d\(0, 0, 0, 0\)/,
  );
  assert.match(effect, /const needed = animating && audioSync/);
  assert.match(state, /function onSequenceChanged\(\): void/);
  assert.match(state, /reactive\.updateAudio\(\)/);
});
