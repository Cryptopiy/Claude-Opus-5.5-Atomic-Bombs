// Range v2 vegetation (variants whose catalog entry has veg.cards): the body of range_v2.gdshader with
// RV2_VEG: role `leaves` = alpha-tested cards from the vegetation texture array (two-sided, volume
// normals kept on back faces), ambient wind sway and the blast-wind bend from UV2 (x bend weight,
// y flutter weight; tools/rangegen/families/vegetation/README.md), no rack crush.
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;

#define RV2_VEG
#include "res://shaders/range_v2_body.gdshaderinc"
