#version 300 es
precision highp float;
in vec2 v_texcoord;
layout(location = 0) out vec4 fragColor;
uniform sampler2D tex;
uniform vec2 screenSize;
uniform float time;

const float FX_INTENSITY = 0.60;
const float FX_SHAPE = 0.50;
const float FX_COLOR = 0.50;
const float FX_TEXTURE = 0.50;
const float FX_LINES = 0.50;
const float FX_SPEED = 1.00;
const float FX_ARTIFACTS = 0.20;

void main() {
    vec4 src = texture(tex, v_texcoord);
    float peak = max(max(src.r, src.g), src.b);
    float ceiling = mix(0.85, 0.35, clamp(FX_SHAPE, 0.0, 1.0));
    float limitedPeak = peak - max(0.0, peak - ceiling) * clamp(FX_INTENSITY, 0.0, 1.0);
    // Preserve source hue and dim regions; no animation or flash prediction.
    vec3 limited = src.rgb * (limitedPeak / max(0.00001, peak));
    fragColor = vec4(limited, src.a);
}
