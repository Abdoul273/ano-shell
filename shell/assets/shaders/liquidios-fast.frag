#version 440

// Liquid Glass optique pur façon iOS 27 / macOS 27 (profil Fluide & Autonomie / iGPU).
// Même optique exacte que liquidios.frag (réfraction nette des fenêtres et du bureau,
// lentille convexe de Snell 40 px sans couture centrale, dispersion de Cauchy R/G/B,
// compression douce des hautes lumières et tranche cristal pincée à double arc),
// avec anneaux optimisés (~2× moins de lectures texture) pour 60 FPS constants sur iGPU.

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
    vec4 zone;        // largeur du cadre à gauche, en haut, à droite, en bas (px)
    float refraction; // 0 = pas de réfraction
    float thickAlpha; // opacité du verre « épais » quand le fond contraste fortement
    float unknownBg;  // 1 = fenêtre flottante sans scène capturée
    float clearGlass; // 1 = lentille nette iOS 27 partout, 0 = flou Hyprland seul
    float clearVeil;  // voile cristallin posé sur la scène réfractée
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D wallpaper;
layout(binding = 3) uniform sampler2D windows; // R = fenêtre présente, G = fenêtre non capturée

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

vec2 safeUv(vec2 u) {
    vec2 m = abs(u);
    m = 1.0 - abs(m - 1.0);
    return clamp(m, texel * 1.5, 1.0 - texel * 1.5);
}

vec2 edgeSafeDisp(vec2 u, vec2 disp) {
    float mx = smoothstep(0.0, 28.0 * texel.x, min(u.x, 1.0 - u.x));
    float my = smoothstep(0.0, 28.0 * texel.y, min(u.y, 1.0 - u.y));
    vec2 d = disp;
    if ((u.x < 28.0 * texel.x && d.x < 0.0) || (1.0 - u.x < 28.0 * texel.x && d.x > 0.0))
        d.x *= mx;
    if ((u.y < 28.0 * texel.y && d.y < 0.0) || (1.0 - u.y < 28.0 * texel.y && d.y > 0.0))
        d.y *= my;
    return safeUv(u + d);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float a0 = texture(source, uv).a;

    if (a0 < 0.004) {
        if (shadowStrength <= 0.0) {
            fragColor = vec4(0.0);
            return;
        }
        float s0 = texture(source, uv + vec2(18.0, 0.0) * texel).a;
        float s1 = texture(source, uv - vec2(18.0, 0.0) * texel).a;
        float s2 = texture(source, uv + vec2(0.0, 18.0) * texel).a;
        float s3 = texture(source, uv - vec2(0.0, 18.0) * texel).a;
        if (max(max(s0, s1), max(s2, s3)) < 0.004) {
            fragColor = vec4(0.0);
            return;
        }
        vec2 g;
        float sh = ring(uv - vec2(0.0, 5.5) * texel, 13.0, 6, g) * shadowStrength;
        fragColor = vec4(0.0, 0.0, 0.0, sh) * qt_Opacity;
        return;
    }

    float p0 = texture(source, uv + vec2(17.0, 0.0) * texel).a;
    float p1 = texture(source, uv - vec2(17.0, 0.0) * texel).a;
    float p2 = texture(source, uv + vec2(0.0, 17.0) * texel).a;
    float p3 = texture(source, uv - vec2(0.0, 17.0) * texel).a;
    float pMin = min(min(p0, p1), min(p2, p3));

    vec2 gWide = vec2(0.0);
    vec2 gMid = vec2(0.0);
    float avgWide = 1.0;
    float avgMid = 1.0;
    float avgNarrow = 1.0;
    if (pMin < 0.996) {
        avgWide = ring(uv, 15.5, 10, gWide);
        avgMid = ring(uv, 5.5, 6, gMid);
        vec2 gNarrow;
        avgNarrow = ring(uv, 1.25, 6, gNarrow);
    }

    float bevel = clamp((1.0 - avgWide) * 2.0, 0.0, 1.0);
    float bevelIn = clamp((1.0 - avgMid) * 2.0, 0.0, 1.0);
    float line = smoothstep(0.08, 0.90, clamp((1.0 - avgNarrow) * 2.45, 0.0, 1.0));

    float slopeWide = clamp(length(gWide) * PI, 0.0, 1.0);
    float slopeMid = clamp(length(gMid) * PI, 0.0, 1.0);

    vec2 gComb = gMid * 0.64 + gWide * 0.36;
    vec2 n = length(gComb) > 1e-5 ? normalize(gComb) : (length(gWide) > 1e-5 ? normalize(gWide) : vec2(0.0));

    float edgeSlope = pow(bevelIn * slopeMid, 1.12) * 0.94;
    vec3 N3 = normalize(vec3(n * edgeSlope, sqrt(max(1.0 - edgeSlope * edgeSlope * 0.86, 0.07))));
    float fresnel = pow(clamp(1.0 - N3.z, 0.0, 1.0), 2.25);

    vec2 L = normalize(vec2(-0.52, -0.85));
    float facing = dot(n, L);
    float key = pow(max(facing, 0.0), 1.95);
    float back = pow(max(-facing, 0.0), 2.35) * 0.82;

    vec2 px = uv / texel;
    vec2 size = 1.0 / texel;
    float outside = min(min(px.x - zone.x, px.y - zone.y), min(size.x - zone.z - px.x, size.y - zone.w - px.y));
    float frameMask = 1.0 - smoothstep(-1.0, 3.0, outside);

    vec2 winSample = textureLod(windows, uv, 1.5).rg;
    float overWin = smoothstep(0.06, 0.94, winSample.r) * (1.0 - frameMask);
    float unready = max(unknownBg, smoothstep(0.08, 0.92, winSample.g) * (1.0 - frameMask));

    float wpThick = 0.0;
    if (unready < 0.99 && frameMask < 0.99) {
        float tintL = dot(tint, vec3(0.299, 0.587, 0.114));
        vec3 wp = textureLod(wallpaper, uv, 3.5).rgb;
        float wpLuma = dot(wp, vec3(0.299, 0.587, 0.114));
        float wpChroma = max(wp.r, max(wp.g, wp.b)) - min(wp.r, min(wp.g, wp.b));
        float wpContrast = max(abs(wpLuma - tintL) - 0.12, wpChroma * 0.28);
        wpThick = smoothstep(0.22, 0.72, wpContrast) * 0.52;
    }
    float thick = max(unready, wpThick * (1.0 - frameMask));
    vec3 col = tint;
    float a = mix(tintAlpha, max(thickAlpha, tintAlpha), thick);

    float glassSheen = (0.028 + fresnel * 0.05) * light;
    col = mix(col, vec3(1.0), glassSheen * (1.0 - frameMask * 0.5));

    float zoneMask = max(frameMask, 1.0 - unready);
    float body = zoneMask * clearGlass * refraction;
    if (body > 0.002) {
        vec2 gBig = vec2(0.0);
        float avgBig = 1.0;
        float q0 = texture(source, uv + vec2(40.0, 0.0) * texel).a;
        float q1 = texture(source, uv - vec2(40.0, 0.0) * texel).a;
        float q2 = texture(source, uv + vec2(0.0, 40.0) * texel).a;
        float q3 = texture(source, uv - vec2(0.0, 40.0) * texel).a;
        if (min(min(q0, q1), min(q2, q3)) < 0.996)
            avgBig = ring(uv, 40.0, 10, gBig);

        float dome = clamp((1.0 - avgBig) * 2.0, 0.0, 1.0);
        float slopeBig = clamp(length(gBig) * PI, 0.0, 1.0);
        vec2 nBig = length(gBig) > 1e-5 ? normalize(gBig) : n;

        float bendCrown = pow(dome * slopeBig, 1.42);
        float bendWall = pow(bevel * slopeWide, 1.52);
        float bendMeniscus = pow(bevelIn * slopeMid, 1.85);
        vec2 disp = -(nBig * bendCrown * 28.0 + n * (bendWall * 20.0 + bendMeniscus * 11.0)) * texel;

        float chromaAmt = bendCrown * 1.65 + bendWall * 3.35 + bendMeniscus * 1.80;
        vec2 cDir = -(n * 0.72 + nBig * 0.28) * chromaAmt * texel;

        float rimFocus = clamp(bendCrown * 2.2 + bendWall * 2.5, 0.0, 1.0);
        float lod = overWin * (1.0 - rimFocus) * 1.05;

        vec3 bg = vec3(
            textureLod(wallpaper, edgeSafeDisp(uv, disp + cDir), lod).r,
            textureLod(wallpaper, edgeSafeDisp(uv, disp), lod).g,
            textureLod(wallpaper, edgeSafeDisp(uv, disp - cDir), lod).b
        );

        float bl = dot(bg, vec3(0.299, 0.587, 0.114));
        bg = max(mix(vec3(bl), bg, 1.28), vec3(0.0));

        if (light < 1.12) {
            float glare = max(bl - 0.34, 0.0) * (0.52 + 0.36 * overWin);
            bg /= (1.0 + glare);
        } else {
            bg = mix(bg, vec3(1.0), 0.08 * overWin);
        }
        bg *= 1.0 + bendWall * 0.085;

        float veil = mix(clearVeil, max(thickAlpha, clearVeil), wpThick * 0.65 + overWin * 0.18);
        vec3 glassCol = mix(bg, tint, veil);
        float skyGlaze = (0.036 * (1.0 - uv.y * 0.45) + bendWall * 0.095 + bendCrown * 0.032) * light;
        glassCol = mix(glassCol, vec3(1.0), skyGlaze);

        col = mix(col, glassCol, body);
        a = mix(a, 1.0, body);
    } else if (refraction > 0.01 && zoneMask > 0.002) {
        float lens = pow(bevel * slopeWide, 1.55) * refraction * zoneMask;
        if (lens > 0.003) {
            vec2 disp = -n * lens * 26.0 * texel;
            vec2 cDir = -n * lens * 2.9 * texel;
            vec3 refr = vec3(
                textureLod(wallpaper, edgeSafeDisp(uv, disp + cDir), 0.0).r,
                textureLod(wallpaper, edgeSafeDisp(uv, disp), 0.0).g,
                textureLod(wallpaper, edgeSafeDisp(uv, disp - cDir), 0.0).b
            );
            float luma = dot(refr, vec3(0.299, 0.587, 0.114));
            refr = max(mix(vec3(luma), refr, 1.25), vec3(0.0)) * 1.07;
            float w = clamp(lens * 1.28, 0.0, 0.92);
            col = mix(col, refr, w / max(a + w * (1.0 - a), 1e-3));
            a = a + w * (1.0 - a);
        }
    }

    float innerShade = bevel * (1.0 - bevelIn) * 0.175 * slopeWide;
    col *= 1.0 - innerShade;

    float caustic = back * bevelIn * (1.0 - line * 0.62) * 0.38 * slopeMid;
    col = mix(col, vec3(1.0), caustic * light);
    a += caustic * 0.15;

    col = mix(col, vec3(1.0), fresnel * 0.105 * light);
    a += fresnel * 0.05;

    vec3 prism = vec3(0.54 + 0.46 * n.x, 0.62 + 0.22 * (n.x + n.y), 0.58 - 0.44 * n.x);
    vec3 rimTint = mix(vec3(1.0), prism, 0.16);
    float specTight = (key * 0.46 + back * 0.34) * pow(bevelIn * slopeMid, 1.55);
    float lineLit = line * (0.07 + 0.93 * max(key * 1.18, back * 1.08));
    col = mix(col, rimTint, clamp((specTight + lineLit * 0.96) * light, 0.0, 1.0));
    a += specTight * 0.24 + lineLit * 0.52;

    if (hover > 0.005) {
        vec2 md = (uv - mouse) / texel;
        float d2 = dot(md, md);
        float spot = exp(-d2 / (2.0 * 115.0 * 115.0)) * hover;
        float spotRim = exp(-d2 / (2.0 * 76.0 * 76.0)) * hover * (line + bevelIn * 0.85);
        col = mix(col, vec3(1.0), clamp(spot * 0.07 + spotRim * 0.76, 0.0, 1.0));
        a += spot * 0.04 + spotRim * 0.40;
    }

    a = clamp(a, 0.0, 1.0) * a0 * qt_Opacity;
    fragColor = vec4(col * a, a);
}
