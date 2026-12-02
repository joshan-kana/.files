#version 300 es
precision highp float;

in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;
uniform vec2 screenSize;
uniform float time;

// Each parameter is supplied by the compositor from the declared effect model.
const float FX_INTENSITY = 0.60;
const float FX_SHAPE = 0.50;
const float FX_COLOR = 0.50;
const float FX_TEXTURE = 0.50;
const float FX_LINES = 0.50;
const float FX_SPEED = 1.00;
const float FX_ARTIFACTS = 0.20;

float crtLuma(vec3 rgb) {
    return dot(rgb, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
    vec2 uv = v_texcoord;
    vec2 p = uv * 2.0 - 1.0;
    float r2 = dot(p, p);

    // Keep the existing, deliberately restrained tube geometry.
    vec2 warped = 0.5 + p * (0.5 + FX_INTENSITY * FX_SHAPE * r2 * 0.055);
    vec2 safeUv = clamp(warped, vec2(0.0), vec2(1.0));
    vec2 pixel = 1.0 / max(screenSize, vec2(1.0));

    vec3 centerSample = texture(tex, safeUv).rgb;

    // Slight channel misconvergence grows towards the tube's outer glass.
    // The original image stays sharp: only the colour channels get displaced.
    float convergence = FX_INTENSITY * FX_COLOR * (0.35 + 0.65 * min(1.0, r2));
    vec2 colourOffset = vec2(pixel.x * convergence * 1.3, pixel.y * convergence * 0.12);
    vec3 displaced = vec3(
        texture(tex, clamp(safeUv + colourOffset, 0.0, 1.0)).r,
        centerSample.g,
        texture(tex, clamp(safeUv - colourOffset, 0.0, 1.0)).b
    );
    vec3 src = mix(centerSample, displaced, FX_INTENSITY * FX_COLOR);

    // Phosphor diffusion lifts bright edges without blurring dark UI text.
    // Neighbour samples are weighted symmetrically to avoid a directional halo.
    vec3 spread =
        (texture(tex, clamp(safeUv + vec2(pixel.x * 2.5, 0.0), 0.0, 1.0)).rgb
        + texture(tex, clamp(safeUv - vec2(pixel.x * 2.5, 0.0), 0.0, 1.0)).rgb
        + texture(tex, clamp(safeUv + vec2(0.0, pixel.y * 2.5), 0.0, 1.0)).rgb
        + texture(tex, clamp(safeUv - vec2(0.0, pixel.y * 2.5), 0.0, 1.0)).rgb) * 0.25;
    float highlight = smoothstep(0.30, 0.92, crtLuma(spread));
    src += max(spread - src, vec3(0.0)) * highlight * FX_INTENSITY * FX_TEXTURE * 0.52;

    // An aperture-grille triad and gently shaped scan lines are anchored to
    // output pixels, so their apparent pitch does not crawl with tube curvature.
    float triad = mod(floor(gl_FragCoord.x / 2.0), 3.0);
    vec3 phosphor = triad < 1.0 ? vec3(1.0, 0.75, 0.75)
                 : triad < 2.0 ? vec3(0.75, 1.0, 0.75)
                 : vec3(0.75, 0.75, 1.0);
    src *= mix(vec3(1.0), phosphor, FX_INTENSITY * FX_COLOR * 0.32);

    float beam = smoothstep(0.05, 0.85, crtLuma(src));
    float scan = 0.5 + 0.5 * cos(gl_FragCoord.y * 6.28318530718 / 3.0);
    float scanDepth = FX_INTENSITY * FX_LINES * (0.21 - beam * 0.08);
    src *= 1.0 - scan * scanDepth;

    // A barely perceptible luminance hum, not randomized full-screen noise.
    // The shadow mask and scanline gaps absorb light. Compensate exposure in
    // the phosphors, not the dark glass, to keep thin text and bright highlights
    // legible without flattening the CRT contrast.
    float phosphorExposure = FX_INTENSITY * FX_TEXTURE;
    src = pow(max(src, vec3(0.0)), vec3(1.0 - 0.22 * phosphorExposure))
        * (1.0 + 0.12 * phosphorExposure);

    float flicker = 1.0 - FX_INTENSITY * FX_ARTIFACTS * 0.018
        * (0.5 + 0.5 * sin(time * FX_SPEED * 12.0));
    float vignette = 1.0 - FX_INTENSITY * (0.10 + FX_SHAPE * 0.08) * smoothstep(0.24, 1.52, r2);
    float inside = smoothstep(0.004, 0.029,
        min(min(warped.x, warped.y), min(1.0 - warped.x, 1.0 - warped.y)));

    src *= vignette * flicker * inside;
    fragColor = vec4(clamp(src, 0.0, 1.0), texture(tex, safeUv).a);
}
