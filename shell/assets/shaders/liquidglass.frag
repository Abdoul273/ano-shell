#version 440

// Surface « Liquid Glass » façon iOS 27 / macOS 27 pour cartes autonomes
// (notifications hors île, toasts, HUD bureau, cartes de l'écran de verrouillage).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    vec3 tint;
    float tintAlpha;
    vec2 mouse;
    float hover;
    float light;
};

float sdRoundRect(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec2 rimNormal(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    vec2 n;
    if (q.x > 0.0 && q.y > 0.0)
        n = normalize(q);
    else
        n = q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    return n * sign(p);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    vec2 b = size * 0.5;
    float r = min(radius, min(b.x, b.y));

    float d = sdRoundRect(p, b, r);
    float mask = clamp(0.5 - d, 0.0, 1.0);
    if (mask <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float e = max(-d, 0.0);
    vec2 n = rimNormal(p, b, r);
    vec2 uv = qt_TexCoord0;

    vec3 col = tint;
    float a = tintAlpha;
    float sheen = mix(0.065, 0.0, smoothstep(0.0, 0.52, uv.y)) * light;
    col = mix(col, vec3(1.0), sheen);
    a += sheen * 0.34;

    float bevel = exp(-e / 7.0 * 2.0);
    float fresnel = exp(-e / 3.8 * 2.0);

    // Double arc spéculaire pincé iOS 27 : haut-gauche vif + caustique bas-droite
    vec2 L = normalize(vec2(-0.52, -0.85));
    float facing = dot(n, L);
    float key = pow(max(facing, 0.0), 1.95);
    float back = pow(max(-facing, 0.0), 2.35) * 0.80;
    float spec = (key * 0.48 + back * 0.36) * bevel;

    float line = smoothstep(1.48, 0.18, e);
    float lineLit = line * (0.07 + 0.93 * max(key * 1.18, back * 1.08));

    vec3 chroma = vec3(0.54 + 0.46 * n.x, 0.62 + 0.22 * (n.x + n.y), 0.58 - 0.44 * n.x);
    vec3 rimCol = mix(vec3(1.0), chroma, 0.16);

    col = mix(col, vec3(1.0), fresnel * 0.09 * light);
    a += fresnel * 0.045;

    float caustic = back * bevel * (1.0 - line * 0.62) * 0.34;
    col = mix(col, vec3(1.0), caustic * light);
    a += caustic * 0.13;

    col = mix(col, rimCol, clamp((spec + lineLit * 0.95) * light, 0.0, 1.0));
    a += spec * 0.24 * light + lineLit * 0.50;

    float inner = smoothstep(1.8, 5.2, e) * (1.0 - smoothstep(5.2, 16.5, e));
    col *= 1.0 - inner * 0.12;

    if (hover > 0.005) {
        vec2 mp = (mouse - 0.5) * size;
        float md = length(p - mp);
        float spot = exp(-(md * md) / (2.0 * 90.0 * 90.0)) * hover;
        float spotRim = exp(-(md * md) / (2.0 * 58.0 * 58.0)) * hover * (line + bevel * 0.72);
        col = mix(col, vec3(1.0), clamp(spot * 0.08 + spotRim * 0.72, 0.0, 1.0));
        a += spot * 0.04 + spotRim * 0.38;
    }

    a = clamp(a, 0.0, 1.0) * mask * qt_Opacity;
    fragColor = vec4(col * a, a);
}
