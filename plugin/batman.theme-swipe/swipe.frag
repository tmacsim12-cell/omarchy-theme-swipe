#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 res;
    float reach;
    float cursorY;
    float side;
    vec4 c1;
    vec4 c2;
    vec4 c3;
};
layout(binding = 1) uniform sampler2D source;

// Elastic rubber highlight emerging from the active screen edge.
// The candidate theme's wallpaper sits inside a bell-shaped bulge whose
// height (reach) is driven by the drag; a thin palette rim runs along the
// whole edge, and a soft glow spills outward into the screen.
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv * res;
    float H = max(res.y, 1.0);
    float sigma = H * 0.24;
    float yc = clamp(cursorY, 0.0, 1.0) * H;
    float dy = (p.y - yc) / sigma;
    float g = exp(-0.5 * dy * dy);
    float d = side < 0.5 ? p.x : (res.x - p.x);

    float reachPx = max(reach, 0.0);
    float live = clamp(reachPx / 2.5, 0.0, 1.0);
    float rim = min(reachPx * 0.22, 10.0);
    float bulge = max(0.0, reachPx - rim);

    // Boundary: a constant thin rim along the full edge plus a bell-shaped
    // bulge centred on the cursor (sums to reachPx at the peak).
    float b = bulge * g + rim * (0.35 + 0.65 * g);

    // Palette gradient: accent (c1) at the cursor, secondary colours
    // (c2 top, c3 bottom) along the rest of the edge.
    float ty = clamp(uv.y, 0.0, 1.0);
    vec3 grad = mix(c2.rgb, c3.rgb, ty);
    grad = mix(grad, c1.rgb, g);

    // The wallpaper stretches gently around the cursor like rubber.
    float amt = clamp(bulge / max(H * 0.35, 1.0), 0.0, 1.0);
    float zoom = 0.10 * g * amt;
    vec2 suv = uv;
    suv.y = clamp(cursorY, 0.0, 1.0) + (uv.y - clamp(cursorY, 0.0, 1.0)) * (1.0 - zoom);
    suv.x = side < 0.5
        ? suv.x * (1.0 - 0.04 * g * amt)
        : 1.0 - (1.0 - suv.x) * (1.0 - 0.04 * g * amt);
    vec4 tex = texture(source, clamp(suv, 0.0, 1.0));
    // Themes without a wallpaper (or a still-loading image) fall back to a
    // soft palette-coloured surface so the bulge still reads as rubber.
    vec3 img = tex.a > 0.01 ? tex.rgb : mix(grad * 0.72, c1.rgb, 0.22);

    // Soft anti-aliased inside mask of the bulge.
    float inside = smoothstep(b + 0.8, b - 0.8, d);
    float rimInside = exp(-max(b - d, 0.0) / 6.0);

    vec3 insideCol = mix(img * (0.86 + 0.14 * g), grad, rimInside * 0.72);
    insideCol += c3.rgb * rimInside * g * g * 0.22;

    // Halo outside the bulge plus a faint luminous line along the whole edge.
    float outDist = max(d - b, 0.0);
    float halo = exp(-outDist / 26.0) * (0.30 + 0.70 * g) * 0.62;
    float baseLine = exp(-d / max(rim * 1.2 + 2.0, 2.5)) * 0.42 * (0.30 + 0.70 * g);
    float glowA = clamp(max(halo, baseLine), 0.0, 1.0) * live;

    float alpha = inside + glowA * (1.0 - inside);
    if (alpha < 0.0005) {
        fragColor = vec4(0.0);
        return;
    }
    vec3 rgb = (insideCol * inside + grad * glowA * (1.0 - inside)) / max(alpha, 1e-4);
    // Qt Quick blends ShaderEffect output as premultiplied alpha.
    fragColor = vec4(rgb * alpha, alpha) * qt_Opacity;
}
