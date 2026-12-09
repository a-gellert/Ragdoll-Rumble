// Shared look of the scene: sunset light, haze and shadow lookup.
// Keep FOG_COL equal to the sky horizon, otherwise distant buildings show a seam.
#ifndef RR_COMMON_GLSL
#define RR_COMMON_GLSL

const vec3 SUN_DIR = vec3(-0.4963, 0.5459, -0.6750);
const vec3 SUN_COL = vec3(1.30, 0.94, 0.70);
const vec3 SKY_AMB = vec3(0.47, 0.49, 0.68);
const vec3 GND_AMB = vec3(0.32, 0.23, 0.25);
const vec3 RIM_COL = vec3(1.00, 0.66, 0.46);
const vec3 FOG_COL = vec3(0.95, 0.64, 0.52);
const vec3 FOG_LOW = vec3(0.33, 0.28, 0.42);

float rr_fog(float dist, float y)
{
    float d = 1.0 - exp(-max(dist - 24.0, 0.0) * 0.018);
    float h = clamp(-y / 40.0, 0.0, 1.0);
    return clamp(d + h * 0.55, 0.0, 0.96);
}

vec3 rr_fog_color(float y)
{
    return mix(FOG_COL, FOG_LOW, clamp(-y / 30.0, 0.0, 1.0));
}

float rr_unpack(vec4 c)
{
    return dot(c, vec4(1.0, 1.0 / 255.0, 1.0 / 65025.0, 1.0 / 16581375.0));
}

// 3x3 PCF over an RGBA-packed depth map. Outside the map counts as lit.
float rr_shadow(sampler2D map, vec4 light_pos, float ndl)
{
    vec3 p = light_pos.xyz / light_pos.w * 0.5 + 0.5;
    if (p.x <= 0.0 || p.x >= 1.0 || p.y <= 0.0 || p.y >= 1.0 || p.z >= 1.0) {
        return 1.0;
    }
    float bias = 0.0006 + 0.0012 * (1.0 - clamp(ndl, 0.0, 1.0));
    float texel = 1.0 / 2048.0;
    float lit = 0.0;
    for (int x = -1; x <= 1; x++) {
        for (int y = -1; y <= 1; y++) {
            float d = rr_unpack(texture(map, p.xy + vec2(float(x), float(y)) * texel));
            lit += (p.z - bias > d) ? 0.0 : 1.0;
        }
    }
    return lit / 9.0;
}

// Two-tone sun term with a soft terminator; reads as cartoon, not plastic.
vec3 rr_light(vec3 n, vec3 n_view, vec3 view_pos, float shadow)
{
    float ndl = dot(n, SUN_DIR);
    float sun = smoothstep(-0.02, 0.22, ndl) * 0.85 + max(ndl, 0.0) * 0.15;
    vec3 hemi = mix(GND_AMB, SKY_AMB, n.y * 0.5 + 0.5);
    float rim = 1.0 - clamp(dot(normalize(-view_pos), n_view), 0.0, 1.0);
    rim = smoothstep(0.55, 0.95, rim) * 0.35;
    return hemi + SUN_COL * sun * shadow + RIM_COL * rim;
}

// Smooth value noise for subtle grime on large flat surfaces.
float rr_hash(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float rr_noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(rr_hash(i), rr_hash(i + vec2(1.0, 0.0)), f.x),
               mix(rr_hash(i + vec2(0.0, 1.0)), rr_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

#endif
