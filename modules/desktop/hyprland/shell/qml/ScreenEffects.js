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
function parameters(mode, bounds) {
  const description = descriptor(mode);
  if (!description) return [];
  return Object.entries(description.parameters).map(([key, metadata]) => {
    const limits = bounds[key];
    return {
      key: `screen.${mode}.${key}`,
      name: key,
      title: metadata.title,
      description: metadata.description,
      minimum: limits.min * (key === "speed" ? 1 : 100),
      maximum: limits.max * (key === "speed" ? 1 : 100),
      step: key === "speed" ? 0.05 : 5,
      scale: key === "speed" ? 1 : 100,
      suffix: key === "speed" ? "×" : "%",
    };
  });
}
