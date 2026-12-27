#version 440
// Soft round light. "core" turns it into the white flash that opens the stream.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float core;
    vec4 tint;
};

void main()
{
    float d = length(qt_TexCoord0 - .5) * 2.;
    float soft = pow(max(0., 1. - d), 2.2);
    vec4 halo = vec4(tint.rgb, 1.) * soft;
    float body = 1. - smoothstep(.5, 1., d);
    vec4 flash = vec4(mix(tint.rgb, vec3(.96, 1., .93), 1. - smoothstep(.45, .8, d)), 1.) * body;
    // Hides the bands that a dark gradient shows on a TV
    float noise = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - .5;
    vec4 o = mix(halo, flash, core);
    fragColor = max(vec4(0.), o + noise / 255. * step(.002, o.a)) * qt_Opacity;
}
