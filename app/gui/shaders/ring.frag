#version 440
// Progress ring around the moon, with a bright head and spinning arcs
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float side;      // size of the item
    float radius;
    float line;      // thickness multiplier
    float progress;  // 0 to 1, clockwise from the top
    float head;
    float arcs;
    float spin;
    vec4 tint;
};
const float TAU = 6.2831853;

float band(float d, float w, float aa) { return 1. - smoothstep(w * .5 - aa, w * .5 + aa, abs(d)); }

float arc(float f, float d, float r, float dir, float len, float w, float aa, float offset)
{
    // Fades from the head towards the tail
    float u = fract((f - (spin * dir + offset) / TAU) * -sign(dir));
    float span = len / TAU;
    return u < span ? band(d - r, w, aa) * pow(1. - u / span, 2.) * .75 : 0.;
}

void main()
{
    vec2 p = (qt_TexCoord0 - .5) * side;
    float d = length(p), aa = fwidth(d);
    float f = fract(atan(p.x, -p.y) / TAU + 1.);
    float e = d - radius;

    // Distance to the lit arc, which has round ends
    float a = progress * TAU;
    float h = length(p - radius * vec2(sin(a), -cos(a)));
    float near = f <= progress ? abs(e) : min(h, length(p - vec2(0., -radius)));
    float lit = smoothstep(0., .004, progress);
    float glow = lit * (exp(-near / (9. * line)) * .42 + band(near, 5. * line, aa) * .75);
    float core = lit * band(near, 2.2 * line, aa);
    float guide = band(e, 2., aa) * .8;

    float halo = head * (exp(-h * h / (260. * line * line)) * .55);
    float dot_ = head * (1. - smoothstep(7. * line - aa, 7. * line + aa, h));

    float s = arcs * (arc(f, d, radius * 1.111, 1.5, .9, 3. * line, aa, 0.)
                    + arc(f, d, radius * 1.183, -1.1, .5, 2. * line, aa, 2.)
                    + arc(f, d, radius * 1.254, 2.3, .35, 2. * line, aa, 4.));

    vec3 c = vec3(.17, .23, .16) * guide * (1. - core);
    c += tint.rgb * (glow + halo + s);
    c = mix(c, mix(tint.rgb, vec3(1.), .88), clamp(core + dot_, 0., 1.));
    float alpha = clamp(max(max(c.r, c.g), c.b), 0., 1.);
    fragColor = vec4(min(c, vec3(alpha)), alpha) * qt_Opacity;
}
