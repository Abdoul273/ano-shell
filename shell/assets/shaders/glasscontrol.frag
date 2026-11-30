#version 440

// Verre bombé optique façon iOS 27 pour contrôles et cartes (boutons, interrupteurs,
// curseurs, tuiles internes). SDF exacte → plateau central ultra-clair (laisse transparaître
// la scène réfractée du panneau), arête cristal rasoir pincée à double arc spéculaire,
// halo de Fresnel irisé, caustique inférieure et lumière liquide qui suit le pointeur.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 tint;
    float radius;
    float lens;
    float hover;
    float light;
    vec2 mouse;
    float bevel; // largeur du biseau en px (0 = automatique, pour les petits contrôles)
};

float sdRound(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 half_ = size * 0.5;
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float r = min(radius, min(half_.x, half_.y));
    float d = sdRound(p, half_, r);
    float aa = clamp(0.5 - d, 0.0, 1.0);
    if (aa <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float eIn = max(-d, 0.0);

    // Direction vers l'extérieur (gradient analytique par différence finie fine)
    const float e = 0.45;
    vec2 g = vec2(sdRound(p + vec2(e, 0.0), half_, r) - sdRound(p - vec2(e, 0.0), half_, r),
                  sdRound(p + vec2(0.0, e), half_, r) - sdRound(p - vec2(0.0, e), half_, r));
    vec2 dir = length(g) > 1e-5 ? normalize(g) : vec2(0.0);

    // Biseau convexe net : 0 au bord, 1 sur le plateau
    float bw = bevel > 0.0 ? bevel : clamp(min(size.x, size.y) * 0.32, 2.5, 13.0);
    float t = clamp(eIn / bw, 0.0, 1.0);
    float s = 1.0 - t;
    float slope = min(s / max(sqrt(max(1.0 - s * s, 0.0)), 0.14), 4.8);
    vec3 n = normalize(vec3(dir * slope, 1.0));

    vec3 V = vec3(0.0, 0.0, 1.0);
    vec3 L1 = normalize(vec3(-0.48, -0.78, 0.50)); // lumière principale haut-gauche
    vec3 L2 = normalize(vec3(0.50, 0.80, 0.44));   // contre-reflet bas-droite
    float spec1 = pow(max(dot(reflect(-L1, n), V), 0.0), 24.0) * 0.84;
    float spec2 = pow(max(dot(reflect(-L2, n), V), 0.0), 15.0) * 0.44;
    float fres = pow(1.0 - n.z, 2.45);

    // Double arc directionnel pincé sur l'arête rasoir de 1.2 px (signature iOS 27)
    vec2 L2d = normalize(vec2(-0.52, -0.85));
    float facing = dot(dir, L2d);
    float key2d = pow(max(facing, 0.0), 1.95);
    float back2d = pow(max(-facing, 0.0), 2.35) * 0.80;
    float rimLine = smoothstep(1.45, 0.18, eIn);
    float rimLit = rimLine * (0.07 + 0.93 * max(key2d * 1.18, back2d * 1.08));

    float cy = p.y / max(half_.y, 1.0); // -1 en haut, 1 en bas
    // Glaçure supérieure discrète (plateau central pur) + caustique inférieure + creux de ménisque
    float topSheen = smoothstep(0.15, -1.0, cy) * 0.032 * light;
    float caustic = smoothstep(0.08, 1.0, cy) * exp(-pow((t - 0.25) / 0.18, 2.0));
    float shade = smoothstep(0.1, -1.0, cy) * exp(-pow((t - 0.44) / 0.25, 2.0)) * 0.13;

    vec3 col = tint.rgb * (1.0 - shade);
    col = mix(col, vec3(1.0), topSheen);
    float a = tint.a * mix(1.0, 0.14, lens) + topSheen * 0.28;

    // Tranche irisée subtile + Fresnel concentré sur le bord
    vec3 fringe = vec3(0.54 + 0.46 * dir.x, 0.62 + 0.22 * (dir.x + dir.y), 0.58 - 0.44 * dir.x);
    vec3 rimCol = mix(vec3(1.0), fringe, 0.20);

    float rim = fres * (0.42 + 0.60 * lens);
    col = mix(col, rimCol, clamp((rim * 0.50 + rimLit * 0.94) * light, 0.0, 1.0));
    a += rim * 0.20 + rimLit * 0.46;

    float spec = (spec1 + spec2) * (0.84 + 0.46 * lens);
    col = mix(col, vec3(1.0), clamp(spec * light, 0.0, 1.0));
    a += spec * 0.50;

    col = mix(col, vec3(1.0), clamp(caustic * (0.26 + 0.34 * lens), 0.0, 1.0));
    a += caustic * (0.11 + 0.14 * lens);

    col = mix(col, vec3(1.0), hover * 0.055);
    a += hover * 0.035;

    // Lumière liquide qui suit le pointeur sur la capsule et allume l'arête la plus proche
    if (mouse.x >= 0.0 && hover > 0.001) {
        vec2 mp = (mouse - 0.5) * size;
        float md = length(p - mp);
        float rad = max(min(size.x, size.y) * 0.85, 18.0);
        float spot = exp(-(md * md) / (2.0 * rad * rad)) * hover;
        vec2 toM = normalize(mp - p + vec2(1e-4));
        float edgeLit = max(dot(dir, toM), 0.0) * (fres * 0.68 + rimLine * 0.95) * exp(-(md * md) / (2.0 * (rad * 1.7) * (rad * 1.7))) * hover;
        col = mix(col, vec3(1.0), clamp(spot * 0.10 + edgeLit * 0.94, 0.0, 1.0));
        a += spot * 0.045 + edgeLit * 0.44;
    }

    a = clamp(a, 0.0, 1.0) * aa * qt_Opacity;
    fragColor = vec4(col * a, a);
}
