#version 440
// Liquid glass in the shape of the clock: blurred wallpaper, brightened, with light caught by the edges.
// `mask` holds the digits (alpha). Build: /usr/lib/qt6/bin/qsb --qt6 -o digits.frag.qsb digits.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 px;        // one pixel
    float body;     // white in the glass
    float rim;
};
layout(binding = 1) uniform sampler2D wall;
layout(binding = 2) uniform sampler2D mask;
float m(vec2 o) { return texture(mask, qt_TexCoord0 + o * px).a; }
void main() {
    float a = m(vec2(0.0));
    if (a < 0.004) { fragColor = vec4(0.0); return; }
    // the slope of the mask is the direction of the edge: a hairline of light, stronger towards the top left
    vec2 g = vec2(m(vec2(1.1, 0.0)) - m(vec2(-1.1, 0.0)), m(vec2(0.0, 1.1)) - m(vec2(0.0, -1.1)));
    vec2 L = normalize(vec2(0.5, 0.85));
    float lit = max(dot(g, L), 0.0) + 0.6 * max(dot(g, -L), 0.0);
    vec3 c = texture(wall, qt_TexCoord0).rgb;
    c = mix(c * 1.35 + 0.08, vec3(1.0), body - 0.10 * qt_TexCoord0.y);   // a little clearer towards the bottom
    c = mix(c, vec3(1.0), clamp(lit * rim, 0.0, 1.0));
    fragColor = vec4(clamp(c, 0.0, 1.0), 1.0) * a * qt_Opacity;
}
