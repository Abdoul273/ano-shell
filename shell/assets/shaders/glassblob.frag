#version 440

// Liquid glass (style classique) pour une forme quelconque (cadre, barre, panneaux).
// Aligné sur l'arête cristal pincée à double arc iOS 27 / macOS 27 ; le flou vient de Hyprland.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 texel;
    vec3 tint;
    float tintAlpha;
    float light;
    float shadowStrength;
    vec2 mouse;
    float hover;
};

layout(binding = 1) uniform sampler2D source;

const float PI = 3.14159265359;
const float PI2 = 6.28318530718;

float ring(vec2 uv, float radius, int n, out vec2 grad) {
    float sum = 0.0;
    vec2 g = vec2(0.0);
    float invN = 1.0 / float(n);
    for (int i = 0; i < n; i++) {
        float ang = PI2 * (float(i) + 0.5) * invN;
        vec2 dir = vec2(cos(ang), sin(ang));
        float s = texture(source, uv + dir * radius * texel).a;
        sum += s;
        g -= dir * s;
    }
    grad = g * invN;
    return sum * invN;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float a0 = texture(source, uv).a;

    if (a0 < 0.004) {
        if (shadowStrength <= 0.0) {
            fragColor = vec4(0.0);
            return;
        }
        float s0 = texture(source, uv + vec2(14.0, 0.0) * texel).a;
        float s1 = texture(source, uv - vec2(14.0, 0.0) * texel).a;
        float s2 = texture(source, uv + vec2(0.0, 14.0) * texel).a;
        float s3 = texture(source, uv - vec2(0.0, 14.0) * texel).a;
        if (max(max(s0, s1), max(s2, s3)) < 0.004) {
            fragColor = vec4(0.0);
            return;
        }
        vec2 g;
        float sh = ring(uv - vec2(0.0, 5.0) * texel, 12.0, 10, g) * shadowStrength;
        fragColor = vec4(0.0, 0.0, 0.0, sh) * qt_Opacity;
        return;
    }

    float p0 = texture(source, uv + vec2(14.0, 0.0) * texel).a;
    float p1 = texture(source, uv - vec2(14.0, 0.0) * texel).a;
    float p2 = texture(source, uv + vec2(0.0, 14.0) * texel).a;
    float p3 = texture(source, uv - vec2(0.0, 14.0) * texel).a;
    float pMin = min(min(p0, p1), min(p2, p3));

    vec2 gWide = vec2(0.0);
    vec2 gMid = vec2(0.0);
    float avgWide = 1.0;
    float avgMid = 1.0;
    float avgNarrow = 1.0;
    if (pMin < 0.996) {
        avgWide = ring(uv, 13.0, 12, gWide);
        avgMid = ring(uv, 5.5, 8, gMid);
        vec2 gNarrow;
        avgNarrow = ring(uv, 1.25, 8, gNarrow);
    }

    float bevel = clamp((1.0 - avgWide) * 2.0, 0.0, 1.0);
    float bevelIn = clamp((1.0 - avgMid) * 2.0, 0.0, 1.0);
    float line = smoothstep(0.08, 0.90, clamp((1.0 - avgNarrow) * 2.45, 0.0, 1.0));
    float slopeWide = clamp(length(gWide) * PI, 0.0, 1.0);
    float slopeMid = clamp(length(gMid) * PI, 0.0, 1.0);

    vec2 gComb = gMid * 0.62 + gWide * 0.38;
    vec2 n = length(gComb) > 1e-5 ? normalize(gComb) : vec2(0.0);

    vec2 L = normalize(vec2(-0.52, -0.85));
    float facing = dot(n, L);
    float key = pow(max(facing, 0.0), 1.95);
    float back = pow(max(-facing, 0.0), 2.35) * 0.78;
    float spec = (key * 0.44 + back * 0.32) * pow(bevelIn * slopeMid, 1.55);

    vec3 chroma = vec3(0.54 + 0.46 * n.x, 0.62 + 0.22 * (n.x + n.y), 0.58 - 0.44 * n.x);
    vec3 rimCol = mix(vec3(1.0), chroma, 0.16);

    float lineLit = line * (0.07 + 0.93 * max(key * 1.18, back * 1.08));

    vec3 col = tint;
    float a = tintAlpha;
    col = mix(col, vec3(1.0), 0.025 * light);
    col = mix(col, rimCol, clamp((spec + lineLit * 0.94) * light, 0.0, 1.0));
    a += spec * 0.22 * light + lineLit * 0.48;

    col *= 1.0 - bevel * (1.0 - bevelIn) * 0.14 * slopeWide;

    if (hover > 0.005) {
        vec2 md = (uv - mouse) / texel;
        float d2 = dot(md, md);
        float spot = exp(-d2 / (2.0 * 110.0 * 110.0)) * hover;
        float spotRim = exp(-d2 / (2.0 * 75.0 * 75.0)) * hover * (line + bevelIn * 0.8);
        col = mix(col, vec3(1.0), clamp(spot * 0.07 + spotRim * 0.70, 0.0, 1.0));
        a += spot * 0.04 + spotRim * 0.38;
    }

    a = clamp(a, 0.0, 1.0) * a0 * qt_Opacity;
    fragColor = vec4(col * a, a);
}
