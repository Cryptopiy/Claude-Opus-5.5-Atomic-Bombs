// Range v2: ONE shader for every pre-fractured range asset (tools/rangegen, R4 section 5).
// Every motion is a pure function of the global g_blast_age plus static inputs (R7 section 5), so
// the destruction scrubs, pauses and runs backwards exactly, and L0 / L1 / L2 show the same pose.
//
// INSTANCE_CUSTOM: x = shock arrival (s) at the object's centre, y = peak overpressure (psi; >= 999
//                  obliterated), z = ignition time (s, < 0 never), w = floor(fluence cal/cm2) + seed.
// Vertex data (tools/rangegen/README.md): CUSTOM0 = chunk pivot + (chunk id + rest half-height),
//   CUSTOM1 = part id, threshold multiplier, beta (m2/kg), material layer, CUSTOM2 = rest axis
//   (octahedral), rest angle, release delay; COLOR = paint tint, a = role; UV = metres; UV2 = facade 0..1.
// Per variant (material): the part table texture `parts` (6 texels per part, see mesh.py).
//
// Failure modes: GLASS breaks first (shards ride the wind and vanish), FLY releases debris on the
// drag trajectory LUT (traj_lut.py: the blast wind decays over the positive phase; drag in the
// shocked air), HINGE walls fall about their sill (top downwind; outward walls high above the
// ground are thrown instead), ROOF sections are crushed about the windward eave and thrown at
// p_hi while leeward sections lift off, TOPPLE stacks rotate downwind and drop, STATIC stays until
// p_hi. DISH bows facing panels in below their threshold; RACK leans the whole frame downwind.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/range_v2_body.gdshaderinc"
