#version 140

in highp vec3 var_dir;

out vec4 out_fragColor;

#include "/assets/shaders/common.glsl"

float hash2(vec2 p)
{
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise2(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
               mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main()
{
    vec3 d = normalize(var_dir);
    float h = d.y;
    vec3 zenith = vec3(0.17, 0.19, 0.42);
    vec3 mid = vec3(0.78, 0.42, 0.48);
    vec3 col;
    if (h > 0.0) {
        col = mix(FOG_COL, mid, smoothstep(0.0, 0.16, h));
        col = mix(col, zenith, smoothstep(0.12, 0.65, h));
        // streaky clouds lit from below by the sun
        vec2 uv = d.xz / (h + 0.18) * 1.6;
        float c = noise2(uv * vec2(0.6, 2.2)) * 0.6 + noise2(uv * vec2(1.3, 4.1)) * 0.4;
        c = smoothstep(0.55, 0.85, c) * smoothstep(0.02, 0.12, h) * (1.0 - smoothstep(0.35, 0.7, h));
        col = mix(col, vec3(1.0, 0.70, 0.62), c * 0.55);
    } else {
        col = mix(FOG_COL, FOG_LOW, smoothstep(0.0, -0.35, h));
    }
    float s = max(dot(d, SUN_DIR), 0.0);
    col += vec3(1.0, 0.62, 0.36) * pow(s, 6.0) * 0.35;
    col += vec3(1.0, 0.85, 0.6) * pow(s, 90.0) * 0.6;
    col = mix(col, vec3(1.0, 0.96, 0.85), smoothstep(0.9985, 0.9992, s));
    out_fragColor = vec4(col, 1.0);
}
