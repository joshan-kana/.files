// E-folding rates used by the spectrum renderer and the beat-pulse envelope.
// The higher-frequency rate is the displayed reference; bass bands settle
// faster. Keep the C++ renderer's matching rates covered by regression tests.
var spectrumBassAttackRate = 320;
var spectrumBassReleaseRate = 110;
var spectrumHighAttackRate = 120;
var spectrumHighReleaseRate = 45;
var beatAttackRate = 70;
var beatReleaseRate = -Math.log(0.52) * 15;

function milliseconds(rate, multiplier) {
  return 1000 / (rate * multiplier);
}

function multiplier(rate, milliseconds) {
  return 1000 / (rate * milliseconds);
}
