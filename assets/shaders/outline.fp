#version 140

in highp float var_dist;
in highp float var_y;

out vec4 out_fragColor;

#include "/assets/shaders/common.glsl"

void main()
{
    vec3 col = vec3(0.10, 0.07, 0.12);
    col = mix(col, rr_fog_color(var_y), rr_fog(var_dist, var_y));
    out_fragColor = vec4(col, 1.0);
}
