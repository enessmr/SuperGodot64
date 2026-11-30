#[vertex]
#version 450
void main() {
    vec2 p = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
#[fragment]
#version 450
layout(location = 0) out vec4 result;
layout(set = 0, binding = 0) uniform sampler2D ao_texture;
layout(set = 0, binding = 1) uniform sampler2D ssil_texture;
layout(set = 0, binding = 2) uniform sampler2D ssr_texture;
layout(set = 0, binding = 3) uniform sampler2D scene_depth;
layout(push_constant, std430) uniform Settings {
    mat4 inverse_projection;
    vec4 projection_terms;
    vec4 enabled; // AO, SSIL, SSR
    vec4 viewport; // full width/height, effect width/height
} settings;
float view_depth(vec2 uv, float depth) {
    vec4 position = settings.inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
    return -position.z / position.w;
}
float distance_at(ivec2 pixel) {
    pixel = clamp(pixel, ivec2(0), ivec2(settings.viewport.xy) - 1);
    vec2 uv = (vec2(pixel) + 0.5) / settings.viewport.xy;
    float depth = texelFetch(scene_depth, pixel, 0).r;
    return depth <= 0.00001 ? 0.0 : view_depth(uv, depth);
}
float surface_slope(float behind, float center, float ahead, float edge_limit) {
    // Use the smoother side of the current pixel. A depth jump is an object
    // boundary, not a tilted surface to extrapolate across.
    float forward = ahead > 0.0 ? ahead - center : edge_limit;
    float backward = behind > 0.0 ? center - behind : edge_limit;
    float slope = abs(forward) < abs(backward) ? forward : backward;
    return abs(slope) < edge_limit ? slope : 0.0;
}
void main() {
    vec2 uv = gl_FragCoord.xy / settings.viewport.xy;
    float depth = texture(scene_depth, uv).r;
    if (depth <= 0.00001) {
        result = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    float center_distance = view_depth(uv, depth);
    // A fixed depth threshold rejects samples from the same surface at grazing
    // angles. Predict its depth at each low-resolution sample instead.
    float tolerance = max(0.03, center_distance * 0.01);
    float edge_limit = max(0.12, center_distance * 0.05);
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    float slope_x = surface_slope(distance_at(pixel - ivec2(1, 0)), center_distance,
        distance_at(pixel + ivec2(1, 0)), edge_limit);
    float slope_y = surface_slope(distance_at(pixel - ivec2(0, 1)), center_distance,
        distance_at(pixel + ivec2(0, 1)), edge_limit);
    vec2 grid = uv * settings.viewport.zw - 0.5;
    ivec2 base = ivec2(floor(grid));
    vec3 added_light = vec3(0.0);
    float visibility = 0.0;
    float total = 0.0;
    for (int y = 0; y < 2; y++) {
        for (int x = 0; x < 2; x++) {
            ivec2 cell = clamp(base + ivec2(x, y), ivec2(0), ivec2(settings.viewport.zw) - 1);
            vec2 cell_uv = (vec2(cell) + 0.5) / settings.viewport.zw;
            float neighbor_depth = texture(scene_depth, cell_uv).r;
            if (neighbor_depth <= 0.00001) continue;
            float neighbor_distance = view_depth(cell_uv, neighbor_depth);
            vec2 offset = cell_uv * settings.viewport.xy - gl_FragCoord.xy;
            float predicted_distance = center_distance + dot(vec2(slope_x, slope_y), offset);
            float weight = 1.0 - smoothstep(tolerance, tolerance * 2.0,
                abs(neighbor_distance - predicted_distance));
            vec2 relative = abs(vec2(cell) + 0.5 - grid);
            weight *= 1.0 / max(1.0, relative.x + relative.y);
            if (settings.enabled.x > 0.5) visibility += texelFetch(ao_texture, cell, 0).r * weight;
            if (settings.enabled.y > 0.5) added_light += texelFetch(ssil_texture, cell, 0).rgb * weight;
            if (settings.enabled.z > 0.5) added_light += texelFetch(ssr_texture, cell, 0).rgb * weight;
            total += weight;
        }
    }
    result = vec4(total > 0.001 ? added_light / total : vec3(0.0),
        settings.enabled.x > 0.5 && total > 0.001 ? visibility / total : 1.0);
}
