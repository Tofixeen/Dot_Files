#version 440
// Soft drop shadow around a rounded rectangle, empty inside: the glass itself is clear and must not get darker.
// Build: /usr/lib/qt6/bin/qsb --qt6 -o shadow.frag.qsb shadow.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;      // whole item
    float spread;   // room around the box
    float drop;     // the shadow falls this far below the box
    float radius;
    float strength;
};
float sdRound(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    vec2 b = size * 0.5 - vec2(spread);
    float hole = smoothstep(-0.5, 0.5, sdRound(p, b, radius));
    float t = clamp(1.0 - max(sdRound(p - vec2(0.0, drop), b, radius), 0.0) / (spread - drop), 0.0, 1.0);
    fragColor = vec4(0.0, 0.0, 0.0, t * t * t * strength * hole * qt_Opacity);
}
