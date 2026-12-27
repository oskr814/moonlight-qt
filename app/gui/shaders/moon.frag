#version 440
// Lit sphere. moon.jpg stacks the albedo and the two slopes of the height map.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float spin;   // rotation, in radians
    float light;  // angle of the sun: 0 is full, pi is new
    float red;    // 1 tints it for errors
};
layout(binding = 1) uniform sampler2D map;

float strip(vec2 uv, vec2 dx, vec2 dy, float k)
{
    vec2 scale = vec2(1., 1. / 3.);
    return textureGrad(map, vec2(fract(uv.x), (clamp(uv.y, .006, .994) + k) / 3.), dx * scale, dy * scale).r;
}

void main()
{
    vec2 q = vec2(qt_TexCoord0.x * 2. - 1., 1. - qt_TexCoord0.y * 2.) * 1.01;
    float r = length(q);
    vec2 e = r > .999 ? q / r * .999 : q;
    vec3 p = vec3(e, sqrt(1. - dot(e, e)));
    vec3 t = normalize(vec3(p.z, 0., -p.x)), b = cross(p, t);
    // Continuous over the visible side, so that its derivatives have no seam
    vec2 uv = vec2((atan(p.x, p.z) + spin) / 6.2831853, .5 - asin(p.y) / 3.14159265);
    vec2 dx = dFdx(uv), dy = dFdy(uv);

    vec3 n = normalize(p - (strip(uv, dx, dy, 1.) - .5) * 1.5 * t - (strip(uv, dx, dy, 2.) - .5) * 1.5 * b);
    vec3 l = normalize(vec3(sin(light), .3, cos(light)));
    float albedo = strip(uv, dx, dy, 0.);
    float i = albedo * pow(max(dot(n, l), 0.), .8) * smoothstep(-.1, .3, dot(p, l))
            + .01 * albedo + .02 * pow(1. - p.z, 3.);
    vec3 c = pow(i * mix(vec3(.86, .95, .84), vec3(.78, .20, .11), red), vec3(.667));
    float a = 1. - smoothstep(.994, 1.004, r);
    fragColor = vec4(c * a, a) * qt_Opacity;
}
