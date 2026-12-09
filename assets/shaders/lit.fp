#version 140

in highp vec3 var_world;
in highp vec3 var_view_pos;
in mediump vec3 var_normal;
in mediump vec3 var_normal_view;
in mediump vec2 var_uv;
in highp vec4 var_light_pos;
in highp vec3 var_origin;

out vec4 out_fragColor;

uniform mediump sampler2D tex0;
uniform highp sampler2D shadow_map;

uniform fs_uniforms
{
    mediump vec4 tint;
    mediump vec4 flash;
};

#include "/assets/shaders/common.glsl"

void main()
{
    // palette cells: left half fixed colours, right half is multiplied by tint
    vec3 albedo = texture(tex0, var_uv).rgb;
    if (var_uv.x > 0.5) {
        albedo *= tint.rgb;
    }
    vec3 n = normalize(var_normal);
    // grime on floors: two octaves of world-space noise, only on upward faces
    if (n.y > 0.7 && var_uv.x < 0.5) {
        float g = rr_noise(var_world.xz * 0.9) * 0.6 + rr_noise(var_world.xz * 3.7) * 0.4;
        albedo *= 0.9 + 0.2 * g;
    }
    float ndl = dot(n, SUN_DIR);
    float sh = rr_shadow(shadow_map, var_light_pos, ndl);
    vec3 col = albedo * rr_light(n, normalize(var_normal_view), var_view_pos, sh);
    col = mix(col, flash.rgb, flash.w);
    col = mix(col, rr_fog_color(var_world.y), rr_fog(length(var_view_pos), var_world.y));
    out_fragColor = vec4(col, 1.0);
}
