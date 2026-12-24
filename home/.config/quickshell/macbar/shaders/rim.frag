#version 440
// Liquid Glass rim (after MacShell's liquidglass.frag, without the live backdrop capture):
// a rounded-rect SDF gives the edge distance and direction; a convex bezel profile turns it into a
// surface normal, which catches a top-left key light (bright specular) and a weaker bottom-right
// bounce, plus a soft darker band just inside the bezel (the slab's thickness).
// Build: /usr/lib/qt6/bin/qsb --qt6 -o rim.frag.qsb rim.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float radius;
    float bezel;
    float strength;
    float inner;
};
float sdRound(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
    vec2 p = qt_TexCoord0 * size - size * 0.5;
    float r = min(radius, min(size.x, size.y) * 0.5);
    float d = sdRound(p, size * 0.5, r);
    float aa = 1.0 - smoothstep(-0.5, 0.5, d);              // inside mask
    // edge direction from the SDF gradient
    vec2 e = vec2(0.5, 0.0);
    vec2 n = normalize(vec2(sdRound(p + e.xy, size * 0.5, r) - sdRound(p - e.xy, size * 0.5, r),
                            sdRound(p + e.yx, size * 0.5, r) - sdRound(p - e.yx, size * 0.5, r)) + 1e-5);
    float t = clamp(-d / max(bezel, 0.5), 0.0, 1.0);          // 0 at the edge .. 1 at the inner end of the bezel
    float slope = pow(1.0 - t, 2.2);                           // convex bezel: steep at the edge
    vec2 L = normalize(vec2(-0.55, -0.85));                    // key light from the top left
    float key = pow(max(dot(n, L), 0.0), 1.6) * slope;
    float bounce = pow(max(dot(n, -L), 0.0), 2.0) * slope * 0.45;
    float line = (1.0 - smoothstep(0.0, 1.4, -d)) * 0.35;      // thin crisp outline
    float shade = smoothstep(0.0, 0.6, t) * (1.0 - smoothstep(0.6, 1.0, t)) * inner;
    float w = clamp((key + bounce + line) * strength, 0.0, 1.0);
    vec4 light = vec4(1.0, 1.0, 1.0, 1.0) * w;
    vec4 dark = vec4(0.0, 0.0, 0.0, 1.0) * shade * 0.18;
    fragColor = (light + dark * (1.0 - w)) * aa * qt_Opacity;
}
