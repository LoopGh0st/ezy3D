#ifndef EZY_MANIFOLD_H
#define EZY_MANIFOLD_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct EzyManifold EzyManifold;

typedef struct EzyRenderMesh {
    float* positions;       // vert_count * 3
    float* normals;         // vert_count * 3
    uint32_t* indices;      // tri_count * 3
    uint32_t vert_count;
    uint32_t tri_count;

    float* edge_positions;  // edge_vert_count * 3 (pairs of endpoints for line segments)
    uint32_t edge_vert_count;
} EzyRenderMesh;

typedef struct EzyExportMesh {
    float* positions;       // vert_count * 3
    uint32_t* indices;      // tri_count * 3
    uint32_t vert_count;
    uint32_t tri_count;
} EzyExportMesh;

typedef struct EzyRayHit {
    bool hit;
    double distance;
    double point[3];
    double normal[3];
} EzyRayHit;

// Lifecycle
EzyManifold* ezy_manifold_empty(void);
EzyManifold* ezy_manifold_clone(const EzyManifold* m);
void ezy_manifold_free(EzyManifold* m);

// Primitives (all centered at origin (0,0,0), Z-up, units in millimeters)
EzyManifold* ezy_manifold_box(double width, double depth, double height);
EzyManifold* ezy_manifold_rounded_box(double width, double depth, double height,
                                      double corner_radius, int corner_segments);
EzyManifold* ezy_manifold_cylinder(double bottom_diameter, double top_diameter,
                                   double height, int segments);
EzyManifold* ezy_manifold_sphere(double diameter, int segments);
EzyManifold* ezy_manifold_tube(double outer_diameter, double inner_diameter,
                               double height, int segments);
EzyManifold* ezy_manifold_slot_prism(double width, double length,
                                     double height, int segments);
EzyManifold* ezy_manifold_hex_prism(double across_flats, double height);
EzyManifold* ezy_manifold_wedge(double width, double depth, double height);
EzyManifold* ezy_manifold_extrude_polygon(const double* xy_points, uint32_t point_count, double height);
EzyManifold* ezy_manifold_extrude_polygons(const double* xy_points,
                                           const uint32_t* contour_counts,
                                           uint32_t contour_count,
                                           double height,
                                           bool use_non_zero);
EzyManifold* ezy_manifold_honeycomb_cutter(const EzyManifold* host_in_face_frame,
                                           double sample_top_z,
                                           double sample_bot_z,
                                           double extrude_min_z,
                                           double extrude_max_z,
                                           double cell_size,
                                           double wall_thickness,
                                           double outer_border,
                                           double rotation_deg);
EzyManifold* ezy_manifold_shell(const EzyManifold* host_in_face_frame,
                                double wall_thickness,
                                double floor_thickness,
                                bool is_closed);
EzyManifold* ezy_manifold_matching_lid(const EzyManifold* host_in_face_frame,
                                       double wall_thickness,
                                       double lid_thickness,
                                       double lip_depth,
                                       double clearance);
EzyManifold* ezy_manifold_bevel_z(const EzyManifold* host,
                                  double chamfer_size,
                                  bool apply_top,
                                  bool apply_bottom);
EzyManifold* ezy_manifold_threaded_cylinder(double major_diameter,
                                            double pitch,
                                            double thread_depth,
                                            double height,
                                            int segments_per_turn,
                                            bool left_handed,
                                            bool lead_in_chamfer);

// Precision 3D-printable Involute Gears (style: 0=Spur, 1=Helical, 2=Herringbone; bore_style: 0=None, 1=Round, 2=D-Shaft, 3=Hex)
EzyManifold* ezy_manifold_gear(int teeth,
                               double module_mm,
                               double thickness,
                               double pressure_angle_deg,
                               double backlash_mm,
                               int style,
                               double helix_angle_deg,
                               int bore_style,
                               double bore_diameter,
                               bool lighten_holes);

// Morpho organic shape deformation & clay sculpt strokes (sculpt_data = 8 doubles per stroke: cx,cy,cz, dx,dy,dz, radius, strength)
EzyManifold* ezy_manifold_morpho(const EzyManifold* host,
                                 double twist_deg,
                                 double taper_ratio,
                                 double bulge_ratio,
                                 double bend_deg,
                                 double wave_amp,
                                 double wave_freq,
                                 int wave_mode,
                                 const double* sculpt_data,
                                 uint32_t sculpt_count);

// Exact 2D bed-footprint Print Brim or Corner Mouse Ears sitting flat on Z = 0
EzyManifold* ezy_manifold_brim(const EzyManifold* solid,
                               double brim_width,
                               double brim_height,
                               double peel_gap,
                               bool mouse_ears_only,
                               double ear_diameter,
                               bool include_inner_holes);

// Raw mesh import (e.g., from STL)
EzyManifold* ezy_manifold_from_mesh(const float* positions, uint32_t vert_count,
                                    const uint32_t* indices, uint32_t tri_count);

// Transform: column-major 3x4 affine matrix [c0x, c0y, c0z, c1x, c1y, c1z, c2x, c2y, c2z, tx, ty, tz]
EzyManifold* ezy_manifold_transform(const EzyManifold* m, const double mat3x4_col_major[12]);
EzyManifold* ezy_manifold_mirror(const EzyManifold* m, const double normal[3]);

// Booleans
EzyManifold* ezy_manifold_union(const EzyManifold* a, const EzyManifold* b);
EzyManifold* ezy_manifold_union_batch(const EzyManifold* const* items, uint32_t count);
EzyManifold* ezy_manifold_difference(const EzyManifold* a, const EzyManifold* b);
EzyManifold* ezy_manifold_intersect(const EzyManifold* a, const EzyManifold* b);
EzyManifold* ezy_manifold_trim_by_plane(const EzyManifold* m, const double normal[3], double origin_offset);

// Queries & Validation
bool ezy_manifold_is_valid(const EzyManifold* m);
bool ezy_manifold_is_empty(const EzyManifold* m);
double ezy_manifold_volume(const EzyManifold* m);
double ezy_manifold_surface_area(const EzyManifold* m);
uint32_t ezy_manifold_num_tri(const EzyManifold* m);
void ezy_manifold_bbox(const EzyManifold* m, double out_min[3], double out_max[3]);

// Exact Raycast against the manifold solid
EzyRayHit ezy_manifold_raycast(const EzyManifold* m,
                               const double origin[3],
                               const double direction[3],
                               double max_distance);

// Mesh Extraction
EzyRenderMesh ezy_manifold_extract_render_mesh(const EzyManifold* m,
                                               double sharp_angle_deg,
                                               double crease_angle_deg);
void ezy_render_mesh_free(EzyRenderMesh* mesh);

EzyExportMesh ezy_manifold_extract_export_mesh(const EzyManifold* m);
void ezy_export_mesh_free(EzyExportMesh* mesh);

#ifdef __cplusplus
}
#endif

#endif // EZY_MANIFOLD_H
