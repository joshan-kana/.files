// The native compositor owns one screen-wide pass. These semantic parameter
// descriptions are consumed by the shared detail view, not by a second renderer.
const definitions = {
  crt: {
    title: "CRT",
    glyph: "󰍹",
    description: "Phosphor display, curvature and persistence",
    parameters: {
      intensity: { title: "Strength", description: "Overall processing" },
      shape: { title: "Tube curvature", description: "Screen-edge distortion" },
      color: { title: "Phosphor mask", description: "RGB subpixel pattern" },
      texture: { title: "Bloom", description: "Phosphor halo" },
      lines: { title: "Scanlines", description: "Horizontal tube lines" },
      speed: {
        title: "Pulse speed",
        description: "Rate of subtle luminance modulation",
      },
      artifacts: { title: "Flicker", description: "Luminance instability" },
    },
  },
  glitch: {
    title: "Digital glitch",
    glyph: "󰜊",
    description: "Pixel breakup, chroma displacement and data faults",
    parameters: {
      intensity: { title: "Strength", description: "Overall processing" },
      shape: {
        title: "Block size",
        description: "Coarseness of the distortion",
      },
      color: { title: "Chroma split", description: "RGB offset" },
      texture: { title: "Pixelation", description: "Sampling resolution" },
      lines: {
        title: "Dropout strips",
        description: "Corrupted horizontal sections",
      },
      speed: { title: "Glitch rate", description: "Temporal glitch rate" },
      artifacts: { title: "Data faults", description: "Random signal breaks" },
    },
  },
  shake: {
    title: "Screen shake",
    glyph: "\u{F0566}",
    description: "Shake the screen on bass hits",
    parameters: {
      strength: {
        title: "Shake strength",
        description: "How far the screen moves with each hit",
      },
      sensitivity: {
        title: "Beat sensitivity",
        description: "How distinctly a bass attack must rise to trigger",
      },
      minimumBass: {
        title: "Minimum bass level",
        description: "Ignore bass that is too quiet to move the screen",
      },
      decay: {
        title: "Shake decay",
        description: "How quickly the camera settles after a hit",
      },
    },
  },
  motionBlur: {
    title: "Motion blur",
    glyph: "\u{F00B5}",
    description: "Camera-style exposure of moving screen content",
    parameters: {
      exposure: {
        title: "Shutter exposure",
        description: "How far movement is integrated during the exposure",
      },
    },
  },
  comfort: {
    title: "Screen comfort",
    glyph: "󰌵",
    description:
      "Manual brightness ceiling · SDR compositing, not HDR calibration",
    parameters: {
      intensity: {
        title: "Strength",
        description: "Reduction applied to excessively bright pixels",
      },
      shape: {
        title: "White level",
        description: "Lower ceiling makes white highlights less intense",
      },
    },
  },
  monochrome: {
    title: "Monochrome",
    glyph: "󰟏",
    description: "Static grayscale and tinted phosphor",
    parameters: {
      intensity: { title: "Strength", description: "Overall processing" },
      shape: { title: "Contrast", description: "Tonal separation" },
      color: {
        title: "Phosphor tint",
        description: "Grayscale to green monochrome",
      },
      texture: { title: "Dither", description: "Static fine texture" },
      lines: { title: "Scanlines", description: "Horizontal shading" },
      artifacts: { title: "Vignette", description: "Darkened edges" },
    },
  },
};
const modes = Object.keys(definitions);

function descriptor(mode) {
  return definitions[mode] || null;
}
function parameters(mode, bounds, fxBounds) {
  const description = descriptor(mode);
  if (!description) return [];
  return Object.entries(description.parameters).map(([key, metadata]) => {
    const limits = (fxBounds?.[mode] || bounds)[key];
    const fx = mode === "shake" || mode === "motionBlur";
    const percent = key === "exposure" || key === "minimumBass";
    const duration = key === "decay";
    const scale = percent
      ? 100
      : duration
        ? 1000
        : fx || key === "speed"
          ? 1
          : 100;
    const step = percent ? 5 : duration ? 10 : fx || key === "speed" ? 0.05 : 5;
    const suffix = percent
      ? "%"
      : duration
        ? " ms"
        : fx || key === "speed"
          ? "×"
          : "%";
    return {
      key: `screen.${mode}.${key}`,
      name: key,
      title: metadata.title,
      description: metadata.description,
      minimum: limits.min * scale,
      maximum: limits.max * scale,
      step,
      scale,
      suffix,
    };
  });
}
