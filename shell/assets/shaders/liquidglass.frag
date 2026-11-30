#version 440

// Surface « Liquid Glass » façon iOS 27 / macOS 27 pour cartes autonomes
// (notifications, toasts, HUD bureau, verrouillage).
// Le flou de l'arrière-plan est fourni par Hyprland (layer rule blur).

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

    float e = max(-d, 0.0); // distance au bord, vers l'intérieur
    vec2 n = rimNormal(p, b, r);
    vec2 uv = qt_TexCoord0;

    // Teinte légère + clarté vitreuse douce (plus lumineuse en haut)
    vec3 col = tint;
    float a = tintAlpha;
    float sheen = mix(0.085, 0.0, smoothstep(0.0, 0.55, uv.y)) * light;
    col = mix(col, vec3(1.0), sheen);
    a += sheen * 0.42;

    // Biseau concentré + Fresnel proche de la tranche
    float bevel = exp(-e / 7.5 * 2.0);
    float fresnel = exp(-e / 4.2 * 2.0);

    // Double arc spéculaire iOS 27 : haut-gauche vif + contre-reflet caustique bas-droite
    vec2 L = normalize(vec2(-0.52, -0.85));
    float facing = dot(n, L);
    float key = pow(max(facing, 0.0), 1.75);
    float back = pow(max(-facing, 0.0), 2.15) * 0.72;
    float spec = (key * 0.46 + back * 0.34) * bevel;

    // Arête rasoir continue (~1.35 px) modulée par les deux arcs
    float line = smoothstep(1.55, 0.22, e);
    float lineLit = line * (0.24 + 0.76 * max(key * 1.15, back * 1.05));

    // Irisation prismatique subtile sur la tranche
    vec3 chroma = vec3(0.55 + 0.45 * n.x, 0.62 + 0.22 * (n.x + n.y), 0.58 - 0.42 * n.x);
    vec3 rimCol = mix(vec3(1.0), chroma, 0.16);

    col = mix(col, vec3(1.0), fresnel * 0.10 * light);
    a += fresnel * 0.05;

    // Caustique interne du bord opposé
    float caustic = back * bevel * (1.0 - line * 0.55) * 0.30;
    col = mix(col, vec3(1.0), caustic * light);
    a += caustic * 0.12;

    col = mix(col, rimCol, clamp((spec + lineLit * 0.90) * light, 0.0, 1.0));
    a += spec * 0.24 * light + lineLit * 0.46;

    // Épaisseur 3D : léger creux d'ombre interne juste derrière le biseau
    float inner = smoothstep(2.0, 5.5, e) * (1.0 - smoothstep(5.5, 18.0, e));
    col *= 1.0 - inner * 0.10;

    // Éclat liquide réactif au pointeur
    if (hover > 0.005) {
        vec2 mp = (mouse - 0.5) * size;
        float md = length(p - mp);
        float spot = exp(-(md * md) / (2.0 * 90.0 * 90.0)) * hover;
        float spotRim = exp(-(md * md) / (2.0 * 60.0 * 60.0)) * hover * (line + bevel * 0.7);
        col = mix(col, vec3(1.0), clamp(spot * 0.09 + spotRim * 0.68, 0.0, 1.0));
        a += spot * 0.05 + spotRim * 0.36;
    }

    a = clamp(a, 0.0, 1.0) * mask * qt_Opacity;
    fragColor = vec4(col * a, a);
}
