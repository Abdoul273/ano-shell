#version 440

// Liquid Glass optique façon iOS 27 / macOS 27 (profil Ultra, pleine précision).
// - Lentille convexe de Snell : centre parfaitement net pour la lisibilité,
//   couronne de bord (34 px + ménisque 16 px) qui courbe l'arrière-plan avec
//   dispersion chromatique prismatique R/G/B et protection anti-stries aux bords d'écran.
// - Transition douce entre le bureau (fond net) et les fenêtres (flou Hyprland vibrant),
//   sans débordement de cadre sur l'île ni coupure nette.
// - Tranche de cristal 3D : double arc spéculaire (haut-gauche + contre-reflet caustique
//   bas-droite), halo de Fresnel, ombre de ménisque interne et éclat réactif au pointeur.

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
    float unknownBg;  // 1 = fenêtre flottante sans fond d'écran connu
    float clearGlass; // 1 = lentille nette sur le bureau, 0 = flou Hyprland seul
    float clearVeil;  // voile de lisibilité posé sur le fond net
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D wallpaper;
layout(binding = 3) uniform sampler2D windows; // blanc là où une fenêtre est sous le verre

const float PI2 = 6.28318530718;

float ring(vec2 uv, float radius, int n, out vec2 grad) {
    float sum = 0.0;
    grad = vec2(0.0);
    for (int i = 0; i < n; i++) {
        float ang = PI2 * (float(i) + 0.5) / float(n);
        vec2 dir = vec2(cos(ang), sin(ang));
        float s = texture(source, uv + dir * radius * texel).a;
        sum += s;
        grad -= dir * s;
    }
    return sum / float(n);
}

// Repli symétrique dans [0, 1] + garde aux bords d'écran pour éviter toute strie
vec2 safeUv(vec2 u) {
    vec2 m = abs(u);
    m = 1.0 - abs(m - 1.0);
    return clamp(m, texel * 1.5, 1.0 - texel * 1.5);
}

vec2 edgeSafeDisp(vec2 u, vec2 disp) {
    float mx = smoothstep(0.0, 26.0 * texel.x, min(u.x, 1.0 - u.x));
    float my = smoothstep(0.0, 26.0 * texel.y, min(u.y, 1.0 - u.y));
    vec2 d = disp;
    if ((u.x < 26.0 * texel.x && d.x < 0.0) || (1.0 - u.x < 26.0 * texel.x && d.x > 0.0))
        d.x *= mx;
    if ((u.y < 26.0 * texel.y && d.y < 0.0) || (1.0 - u.y < 26.0 * texel.y && d.y > 0.0))
        d.y *= my;
    return safeUv(u + d);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float a0 = texture(source, uv).a;

    // ─── Extérieur de la forme : sortie rapide ou ombre portée cristalline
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
        float sh = ring(uv - vec2(0.0, 5.5) * texel, 13.0, 12, g) * shadowStrength;
        fragColor = vec4(0.0, 0.0, 0.0, sh) * qt_Opacity;
        return;
    }

    // ─── Pré-test rapide : 4 points à ±18 px pour savoir si on est près d'un bord
    float p0 = texture(source, uv + vec2(18.0, 0.0) * texel).a;
    float p1 = texture(source, uv - vec2(18.0, 0.0) * texel).a;
    float p2 = texture(source, uv + vec2(0.0, 18.0) * texel).a;
    float p3 = texture(source, uv - vec2(0.0, 18.0) * texel).a;
    float pMin = min(min(p0, p1), min(p2, p3));

    // Profil multi-échelle : biseau optique (16 px), ménisque (6 px), arête rasoir (1.35 px)
    vec2 gWide = vec2(0.0);
    vec2 gMid = vec2(0.0);
    float avgWide = 1.0;
    float avgMid = 1.0;
    float avgNarrow = 1.0;
    if (pMin < 0.996) {
        avgWide = ring(uv, 16.0, 16, gWide);
        avgMid = ring(uv, 6.0, 10, gMid);
        vec2 gNarrow;
        avgNarrow = ring(uv, 1.35, 8, gNarrow);
    }

    float bevel = clamp((1.0 - avgWide) * 2.0, 0.0, 1.0);    // 1 au bord, 0 à ~16 px
    float bevelIn = clamp((1.0 - avgMid) * 2.0, 0.0, 1.0);   // 1 au bord, 0 à ~6 px
    float line = smoothstep(0.06, 0.92, clamp((1.0 - avgNarrow) * 2.35, 0.0, 1.0));

    // Normale 2D lissée et fidèle aux coins serrés / épaules concaves
    vec2 gComb = gMid * 0.62 + gWide * 0.38;
    vec2 n = length(gComb) > 1e-4 ? normalize(gComb) : (length(gWide) > 1e-4 ? normalize(gWide) : vec2(0.0));

    // Normale 3D de la tranche convexe + Fresnel physique
    float edgeSlope = pow(bevelIn, 1.15) * 0.92;
    vec3 N3 = normalize(vec3(n * edgeSlope, sqrt(max(1.0 - edgeSlope * edgeSlope * 0.85, 0.08))));
    float fresnel = pow(clamp(1.0 - N3.z, 0.0, 1.0), 2.1);

    // Double éclairage directionnel iOS 27 : éclat principal haut-gauche + contre-reflet caustique bas-droite
    vec2 L = normalize(vec2(-0.52, -0.85));
    float facing = dot(n, L);
    float key = pow(max(facing, 0.0), 1.75);
    float back = pow(max(-facing, 0.0), 2.15) * 0.74;

    // ─── Masque strict du cadre d'écran + masque adouci des fenêtres dessous
    //     (ne déborde plus de 36 px dans l'île ou le Centre de contrôle)
    vec2 px = uv / texel;
    vec2 size = 1.0 / texel;
    float outside = min(min(px.x - zone.x, px.y - zone.y), min(size.x - zone.z - px.x, size.y - zone.w - px.y));
    float frameMask = 1.0 - smoothstep(-1.0, 3.0, outside);

    // Transition soyeuse sur le bord des fenêtres (évite toute coupure horizontale dure)
    float overWin = textureLod(windows, uv, 2.0).r;
    overWin = smoothstep(0.08, 0.92, overWin);

    // ─── Teinte adaptative : reste cristalline, ne s'épaissit qu'en cas de fort contraste
    float unknown = max(unknownBg, overWin * (1.0 - frameMask));
    float wpThick = 0.0;
    if (unknown < 0.99 && frameMask < 0.99) {
        float tintL = dot(tint, vec3(0.299, 0.587, 0.114));
        vec3 wp = textureLod(wallpaper, uv, 3.5).rgb;
        float wpLuma = dot(wp, vec3(0.299, 0.587, 0.114));
        float wpChroma = max(wp.r, max(wp.g, wp.b)) - min(wp.r, min(wp.g, wp.b));
        float wpContrast = max(abs(wpLuma - tintL) - 0.08, wpChroma * 0.36);
        wpThick = smoothstep(0.18, 0.62, wpContrast) * 0.68;
    }
    float thick = max(unknown, wpThick * (1.0 - frameMask));
    vec3 col = tint;
    float a = mix(tintAlpha, max(thickAlpha, tintAlpha), thick);

    // Légère clarté vitreuse de surface sur le verre au-dessus des fenêtres (flou Hyprland)
    float glassSheen = (0.032 + fresnel * 0.055) * light;
    col = mix(col, vec3(1.0), glassSheen * (1.0 - frameMask * 0.5));

    // ─── Optique de lentille Liquid Glass sur le bureau et le cadre
    float zoneMask = max(frameMask, 1.0 - overWin);
    float body = zoneMask * clearGlass * refraction;
    if (body > 0.002) {
        vec2 gBig = vec2(0.0);
        float avgBig = 1.0;
        float q0 = texture(source, uv + vec2(34.0, 0.0) * texel).a;
        float q1 = texture(source, uv - vec2(34.0, 0.0) * texel).a;
        float q2 = texture(source, uv + vec2(0.0, 34.0) * texel).a;
        float q3 = texture(source, uv - vec2(0.0, 34.0) * texel).a;
        if (min(min(q0, q1), min(q2, q3)) < 0.996)
            avgBig = ring(uv, 34.0, 12, gBig);
        float dome = clamp((1.0 - avgBig) * 2.0, 0.0, 1.0);
        vec2 nBig = length(gBig) > 1e-4 ? normalize(gBig) : n;

        // Profil Snell convexe unifié : centre 100 % net, courbure progressive vers l'arête
        float bendDome = pow(dome, 1.9);
        float bendRim = pow(bevel, 1.55);
        vec2 disp = -(nBig * bendDome * 22.0 + n * bendRim * 19.0) * texel;

        // Dispersion chromatique prismatique concentrée sur la tranche courbée (0 au centre)
        float chromaAmt = bendDome * 1.45 + bendRim * 2.95;
        vec2 cDir = -(n * 0.72 + nBig * 0.28) * chromaAmt * texel;

        vec2 uvR = edgeSafeDisp(uv, disp + cDir);
        vec2 uvG = edgeSafeDisp(uv, disp);
        vec2 uvB = edgeSafeDisp(uv, disp - cDir);

        vec3 bg = vec3(
            texture(wallpaper, uvR).r,
            texture(wallpaper, uvG).g,
            texture(wallpaper, uvB).b
        );

        // Micro-adoucissement optique uniquement sur le fort ménisque pour éviter le scintillement
        if (bendRim > 0.12) {
            vec2 o = 0.75 * texel;
            vec3 soft = (
                texture(wallpaper, safeUv(uvG + vec2(o.x, o.y))).rgb +
                texture(wallpaper, safeUv(uvG + vec2(-o.x, o.y))).rgb +
                texture(wallpaper, safeUv(uvG + vec2(o.x, -o.y))).rgb +
                texture(wallpaper, safeUv(uvG + vec2(-o.x, -o.y))).rgb
            ) * 0.25;
            bg = mix(bg, soft, bendRim * 0.28);
        }

        // Clarté optique + vibrance façon cristal Apple
        float bl = dot(bg, vec3(0.299, 0.587, 0.114));
        bg = mix(vec3(bl), bg, 1.22) * (1.0 + bendRim * 0.07);

        // Voile de lisibilité fin et cristallin (s'adapte si le fond contraste fortement)
        float veil = mix(clearVeil, max(thickAlpha + 0.05, clearVeil), thick);
        vec3 glassCol = mix(bg, tint, veil);
        glassCol = mix(glassCol, vec3(1.0), (0.032 + bendRim * 0.085) * light);
        col = mix(col, glassCol, body);
        a = mix(a, 1.0, body);
    } else if (refraction > 0.01 && zoneMask > 0.002) {
        // Mode hybride sans clearGlass (ex. sur batterie) : loupe prismatique sur le biseau seul
        float lens = pow(bevel, 1.55) * refraction * zoneMask;
        if (lens > 0.003) {
            vec2 disp = -n * lens * 24.0 * texel;
            vec2 cDir = -n * lens * 2.6 * texel;
            vec3 refr = vec3(
                texture(wallpaper, edgeSafeDisp(uv, disp + cDir)).r,
                texture(wallpaper, edgeSafeDisp(uv, disp)).g,
                texture(wallpaper, edgeSafeDisp(uv, disp - cDir)).b
            );
            float luma = dot(refr, vec3(0.299, 0.587, 0.114));
            refr = mix(vec3(luma), refr, 1.2) * 1.06;
            float w = clamp(lens * 1.25, 0.0, 0.9);
            col = mix(col, refr, w / max(a + w * (1.0 - a), 1e-3));
            a = a + w * (1.0 - a);
        }
    }

    // ─── Profondeur 3D : ombre de ménisque interne juste derrière le biseau brillant
    float innerShade = bevel * (1.0 - bevelIn) * 0.16;
    col *= 1.0 - innerShade;

    // ─── Caustique interne : lumière réfractée concentrée le long du rebord opposé
    float caustic = back * bevelIn * (1.0 - line * 0.55) * 0.34;
    col = mix(col, vec3(1.0), caustic * light);
    a += caustic * 0.14;

    // ─── Halo de Fresnel sur la courbure interne
    col = mix(col, vec3(1.0), fresnel * 0.12 * light);
    a += fresnel * 0.06;

    // ─── Tranche de cristal iOS 27 : arête rasoir + double arc spéculaire irisé
    vec3 prism = vec3(0.55 + 0.45 * n.x, 0.62 + 0.22 * (n.x + n.y), 0.58 - 0.42 * n.x);
    vec3 rimTint = mix(vec3(1.0), prism, 0.15);
    float specTight = (key * 0.44 + back * 0.32) * pow(bevelIn, 1.55);
    float lineLit = line * (0.24 + 0.76 * max(key * 1.15, back * 1.05));
    col = mix(col, rimTint, clamp((specTight + lineLit * 0.92) * light, 0.0, 1.0));
    a += specTight * 0.24 + lineLit * 0.48;

    // ─── Éclat liquide réactif au pointeur (calculé uniquement au survol)
    if (hover > 0.005) {
        vec2 md = (uv - mouse) / texel;
        float d2 = dot(md, md);
        float spot = exp(-d2 / (2.0 * 115.0 * 115.0)) * hover;
        float spotRim = exp(-d2 / (2.0 * 78.0 * 78.0)) * hover * (line + bevelIn * 0.85);
        col = mix(col, vec3(1.0), clamp(spot * 0.075 + spotRim * 0.72, 0.0, 1.0));
        a += spot * 0.04 + spotRim * 0.38;
    }

    a = clamp(a, 0.0, 1.0) * a0 * qt_Opacity;
    fragColor = vec4(col * a, a);
}
