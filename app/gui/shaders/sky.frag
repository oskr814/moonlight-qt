#version 440
// Streaks of light flying past the viewer, plus the wave sent out by each finished step
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float travel;  // distance flown
    float tail;    // length of the streaks
    float gain;
    float wave;    // 0 to 1, or more when there is none
    float footer;  // 1 darkens the corners that hold text, 0 the left side
    vec2 size;     // of the item, in design units
    vec2 center;
};
const float TAU = 6.2831853;

float hash(float n) { return fract(sin(n * 127.1 + 3.7) * 43758.5453); }

void main()
{
    vec2 px = qt_TexCoord0 * size, p = px - center;
    float d = length(p), aa = fwidth(d);
    float f = fract(atan(p.y, p.x) / TAU + 1.);
    vec3 c = vec3(0.);

    for (int i = 0; i < 4; i++) {
        float bins = 61. + 14. * float(i);
        float id = floor(f * bins), n = id + 200. * float(i);
        float r = 50. + hash(n + 500.) * 520., k = hash(n + 77.);
        float z = .1 + mod(hash(n + 900.) * 1.5 - travel, 1.5);
        float outer = r / z * .6, inner = r / (z + tail) * .6;
        float across = abs(f * bins - id - .5 - (hash(n) - .5) * .6) / bins * TAU * d;
        float w = min(3., .55 / z + .4) * .5;
        float s = (1. - smoothstep(w - aa * .5, w + aa * .5, across))
                * smoothstep(inner - aa, inner + aa, d) * (1. - smoothstep(outer - aa, outer + aa, d));
        c += s * min(1., (1.6 - z) * 1.1) * (.25 + .6 * k) * smoothstep(.1, .24, z) * (k > .55 ? vec3(.92, 1., .86) : vec3(.56, .89, .37));
    }
    c *= gain;

    if (wave < 1.) {
        float u = 1. - pow(1. - wave, 3.);
        float w = 1. + 9. * (1. - u);
        c += vec3(.73, 1., .56) * (1. - wave) * .8 * (1. - smoothstep(w * .5, w * .5 + 1.5, abs(d - 126. - u * 640.)));
    }

    vec2 l = (px - vec2(170., size.y - 54.)) / vec2(300., 95.), r2 = (px - vec2(size.x - 80., size.y - 54.)) / vec2(180., 60.);
    c *= 1. - footer * .92 * max(1. - smoothstep(.45, 1., length(l)), 1. - smoothstep(.45, 1., length(r2)));

    c *= mix(mix(.22, 1., smoothstep(430., 780., px.x - (size.x - 1280.) * .5)), 1., footer);

    float alpha = clamp(max(max(c.r, c.g), c.b), 0., 1.);
    fragColor = vec4(min(c, vec3(alpha)), alpha) * qt_Opacity;
}
