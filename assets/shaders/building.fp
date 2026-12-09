#version 140

// Procedural facade: window grid from world position, colour and lit windows
// from a hash of the object's origin. No textures, any box size works.

in highp vec3 var_world;
in highp vec3 var_view_pos;
in mediump vec3 var_normal;
in mediump vec3 var_normal_view;
in mediump vec2 var_uv;
in highp vec4 var_light_pos;
in highp vec3 var_origin;

out vec4 out_fragColor;

uniform highp sampler2D shadow_map;

uniform fs_uniforms
{
    mediump vec4 tint;
};

#include "/assets/shaders/common.glsl"

// sin-free hash: stable on mobile GPUs and for large world coordinates
float hash2(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main()
{
    vec3 n = normalize(var_normal);
    float seed = hash2(floor(var_origin.xz) * 0.173 + vec2(3.1, 7.7));
    vec3 albedo = vec3(0.62, 0.36, 0.30);
    albedo = mix(albedo, vec3(0.70, 0.66, 0.60), step(0.25, seed));
    albedo = mix(albedo, vec3(0.42, 0.46, 0.55), step(0.5, seed));
    albedo = mix(albedo, vec3(0.78, 0.60, 0.45), step(0.75, seed));
    albedo *= tint.rgb;
    vec3 emissive = vec3(0.0);

    if (abs(n.y) < 0.5) {
        vec2 t = normalize(vec2(-n.z, n.x));
        float u = dot(var_world.xz, t);
        vec2 cell = vec2(u / 1.7, (var_world.y + 0.4) / 2.6);
        vec2 f = fract(cell);
        vec2 id = floor(cell);
        // fade the grid out where it would alias (far away or at grazing angles)
        vec2 fw = fwidth(cell);
        float detail = 1.0 - smoothstep(0.18, 0.45, max(fw.x, fw.y));
        vec3 glass = vec3(0.16, 0.20, 0.30);
        vec3 avg = mix(albedo, glass, 0.3);
        bool win = f.x > 0.22 && f.x < 0.78 && f.y > 0.3 && f.y < 0.78;
        if (win) {
            float h = hash2(id + floor(var_origin.xz));
            vec3 lit = vec3(0.0);
            if (h > 0.58) {
                lit = mix(vec3(1.0, 0.78, 0.42), vec3(0.75, 0.85, 1.0), step(0.9, h)) * 0.9;
            }
            albedo = mix(avg, glass, detail);
            emissive = lit * detail;
        } else {
            albedo = mix(avg, albedo * (f.y < 0.08 ? 0.82 : 1.0), detail);
        }
    } else {
        albedo = vec3(0.30, 0.30, 0.34);
    }

    float ndl = dot(n, SUN_DIR);
    float sh = rr_shadow(shadow_map, var_light_pos, ndl);
    vec3 col = albedo * rr_light(n, normalize(var_normal_view), var_view_pos, sh) + emissive;
    col = mix(col, rr_fog_color(var_world.y), rr_fog(length(var_view_pos), var_world.y) * 0.9);
    out_fragColor = vec4(col, 1.0);
}
