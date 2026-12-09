#include "ezy_manifold.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <unordered_map>
#include <vector>

#include "manifold/cross_section.h"
#include "manifold/manifold.h"

struct EzyManifold {
    manifold::Manifold impl;
};

namespace {

constexpr double kMinDim = 0.01;
constexpr double kPi = 3.14159265358979323846;

inline EzyManifold* wrap(manifold::Manifold&& m) {
    auto* out = new EzyManifold();
    out->impl = std::move(m);
    return out;
}

manifold::SimplePolygon makeRoundedRect(double width, double depth, double radius, int cornerSegs) {
    const double hw = std::max(width, kMinDim) * 0.5;
    const double hd = std::max(depth, kMinDim) * 0.5;
    const double maxR = std::min(hw, hd) * 0.999;
    const double r = std::clamp(radius, 0.0, maxR);
    manifold::SimplePolygon poly;

    if (r < 1e-4) {
        poly.push_back({-hw, -hd});
        poly.push_back({hw, -hd});
        poly.push_back({hw, hd});
        poly.push_back({-hw, hd});
        return poly;
    }

    const int segs = std::max(2, cornerSegs);
    const double cx[4] = {hw - r, -hw + r, -hw + r, hw - r};
    const double cy[4] = {hd - r, hd - r, -hd + r, -hd + r};
    const double startAngle[4] = {0.0, kPi * 0.5, kPi, kPi * 1.5};

    poly.reserve(4 * (segs + 1));
    for (int corner = 0; corner < 4; ++corner) {
        for (int i = 0; i <= segs; ++i) {
            const double a = startAngle[corner] + (kPi * 0.5) * (static_cast<double>(i) / segs);
            poly.push_back({cx[corner] + r * std::cos(a), cy[corner] + r * std::sin(a)});
        }
    }
    return poly;
}

manifold::SimplePolygon makeCirclePoly(double radius, int segs, bool ccw) {
    const int n = std::max(3, segs);
    manifold::SimplePolygon poly;
    poly.reserve(n);
    for (int i = 0; i < n; ++i) {
        const double t = static_cast<double>(i) / static_cast<double>(n);
        const double a = (ccw ? 1.0 : -1.0) * 2.0 * kPi * t;
        poly.push_back({radius * std::cos(a), radius * std::sin(a)});
    }
    return poly;
}

uint64_t packEdgeKey(uint32_t a, uint32_t b) {
    const uint32_t lo = std::min(a, b);
    const uint32_t hi = std::max(a, b);
    return (static_cast<uint64_t>(lo) << 32) | static_cast<uint64_t>(hi);
}

struct Vec3f {
    float x, y, z;
};

inline Vec3f sub3(Vec3f a, Vec3f b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline Vec3f cross3(Vec3f a, Vec3f b) {
    return {
        a.y * b.z - a.z * b.y,
        a.z * b.x - a.x * b.z,
        a.x * b.y - a.y * b.x
    };
}
inline float dot3(Vec3f a, Vec3f b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec3f normalize3(Vec3f v) {
    const float len = std::sqrt(v.x * v.x + v.y * v.y + v.z * v.z);
    if (len < 1e-8f) return {0.f, 0.f, 1.f};
    return {v.x / len, v.y / len, v.z / len};
}

}  // namespace

extern "C" {

EzyManifold* ezy_manifold_empty(void) {
    return wrap(manifold::Manifold());
}

EzyManifold* ezy_manifold_clone(const EzyManifold* m) {
    if (!m) return ezy_manifold_empty();
    return wrap(manifold::Manifold(m->impl));
}

void ezy_manifold_free(EzyManifold* m) {
    delete m;
}

EzyManifold* ezy_manifold_box(double width, double depth, double height) {
    const double w = std::max(width, kMinDim);
    const double d = std::max(depth, kMinDim);
    const double h = std::max(height, kMinDim);
    return wrap(manifold::Manifold::Cube(manifold::vec3(w, d, h), true));
}

EzyManifold* ezy_manifold_rounded_box(double width, double depth, double height,
                                      double corner_radius, int corner_segments) {
    const double w = std::max(width, kMinDim);
    const double d = std::max(depth, kMinDim);
    const double h = std::max(height, kMinDim);
    manifold::Polygons polys;
    polys.push_back(makeRoundedRect(w, d, corner_radius, corner_segments));
    auto m = manifold::Manifold::Extrude(polys, h).Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_cylinder(double bottom_diameter, double top_diameter,
                                   double height, int segments) {
    const double h = std::max(height, kMinDim);
    const double rLow = std::max(bottom_diameter * 0.5, 0.0);
    const double rHigh = std::max(top_diameter * 0.5, 0.0);
    const double safeLow = (rLow < 1e-4 && rHigh < 1e-4) ? kMinDim * 0.5 : rLow;
    manifold::CircularQuality q;
    q.segments = std::max(3, segments);
    return wrap(manifold::Manifold::Cylinder(h, safeLow, rHigh, q, true));
}

EzyManifold* ezy_manifold_sphere(double diameter, int segments) {
    const double r = std::max(diameter, kMinDim) * 0.5;
    manifold::CircularQuality q;
    q.segments = std::max(8, segments);
    return wrap(manifold::Manifold::Sphere(r, q));
}

EzyManifold* ezy_manifold_tube(double outer_diameter, double inner_diameter,
                               double height, int segments) {
    const double h = std::max(height, kMinDim);
    const double rOut = std::max(outer_diameter, kMinDim * 2.0) * 0.5;
    const double rIn = std::clamp(inner_diameter * 0.5, 0.0, rOut - 0.05);
    const int segs = std::max(6, segments);

    if (rIn < 0.01) {
        manifold::CircularQuality q;
        q.segments = segs;
        return wrap(manifold::Manifold::Cylinder(h, rOut, rOut, q, true));
    }

    manifold::Polygons polys;
    polys.push_back(makeCirclePoly(rOut, segs, true));
    polys.push_back(makeCirclePoly(rIn, segs, false));
    auto m = manifold::Manifold::Extrude(polys, h).Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_slot_prism(double width, double length,
                                     double height, int segments) {
    const double w = std::max(width, kMinDim);
    const double l = std::max(length, w);
    const double h = std::max(height, kMinDim);
    const double radius = w * 0.5;
    const int halfSegs = std::max(6, segments / 2);

    manifold::SimplePolygon poly;
    if (l <= w + 1e-4) {
        poly = makeCirclePoly(radius, std::max(12, segments), true);
    } else {
        const double straightHalf = (l - w) * 0.5;
        poly.reserve(2 * (halfSegs + 1));
        // Right semicircle (+X)
        for (int i = 0; i <= halfSegs; ++i) {
            const double a = -kPi * 0.5 + kPi * (static_cast<double>(i) / halfSegs);
            poly.push_back({straightHalf + radius * std::cos(a), radius * std::sin(a)});
        }
        // Left semicircle (-X)
        for (int i = 0; i <= halfSegs; ++i) {
            const double a = kPi * 0.5 + kPi * (static_cast<double>(i) / halfSegs);
            poly.push_back({-straightHalf + radius * std::cos(a), radius * std::sin(a)});
        }
    }

    manifold::Polygons polys;
    polys.push_back(std::move(poly));
    auto m = manifold::Manifold::Extrude(polys, h).Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_hex_prism(double across_flats, double height) {
    const double af = std::max(across_flats, kMinDim);
    const double h = std::max(height, kMinDim);
    // Circumradius R from across-flats AF: AF = R * sqrt(3) => R = AF / sqrt(3)
    const double r = af / std::sqrt(3.0);
    manifold::SimplePolygon poly;
    poly.reserve(6);
    for (int i = 0; i < 6; ++i) {
        const double a = (kPi / 3.0) * static_cast<double>(i);
        poly.push_back({r * std::cos(a), r * std::sin(a)});
    }
    manifold::Polygons polys;
    polys.push_back(std::move(poly));
    auto m = manifold::Manifold::Extrude(polys, h).Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_wedge(double width, double depth, double height) {
    const double w = std::max(width, kMinDim);
    const double d = std::max(depth, kMinDim);
    const double h = std::max(height, kMinDim);
    // Right-triangle profile in XZ, extruded along Y, centered at origin
    manifold::SimplePolygon poly;
    poly.push_back({-w * 0.5, -h * 0.5});
    poly.push_back({w * 0.5, -h * 0.5});
    poly.push_back({-w * 0.5, h * 0.5});
    manifold::Polygons polys;
    polys.push_back(std::move(poly));
    // Extrude along +Z (depth), center Z, then rotate +90 deg around X so profile becomes XZ
    auto m = manifold::Manifold::Extrude(polys, d)
                 .Translate(manifold::vec3(0.0, 0.0, -d * 0.5))
                 .Rotate(90.0, 0.0, 0.0);
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_extrude_polygon(const double* xy_points, uint32_t point_count, double height) {
    if (!xy_points || point_count < 3) return ezy_manifold_empty();
    const double h = std::max(height, kMinDim);
    manifold::SimplePolygon poly;
    poly.reserve(point_count);
    for (uint32_t i = 0; i < point_count; ++i) {
        poly.push_back({xy_points[i * 2], xy_points[i * 2 + 1]});
    }
    manifold::Polygons polys;
    polys.push_back(std::move(poly));
    auto m = manifold::Manifold::Extrude(polys, h).Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_extrude_polygons(const double* xy_points,
                                           const uint32_t* contour_counts,
                                           uint32_t contour_count,
                                           double height,
                                           bool use_non_zero) {
    if (!xy_points || !contour_counts || contour_count == 0) return ezy_manifold_empty();
    const double h = std::max(height, kMinDim);

    manifold::Polygons rawPolys;
    rawPolys.reserve(contour_count);
    size_t offset = 0;
    for (uint32_t c = 0; c < contour_count; ++c) {
        const uint32_t cnt = contour_counts[c];
        if (cnt >= 3) {
            manifold::SimplePolygon poly;
            poly.reserve(cnt);
            for (uint32_t i = 0; i < cnt; ++i) {
                poly.push_back({xy_points[(offset + i) * 2], xy_points[(offset + i) * 2 + 1]});
            }
            rawPolys.push_back(std::move(poly));
        }
        offset += cnt;
    }
    if (rawPolys.empty()) return ezy_manifold_empty();

    // Clean overlapping font strokes, self-intersections, and inner glyph holes (O, A, B, 8, etc.)
    manifold::CrossSection cs = use_non_zero
        ? manifold::CrossSection::NonZero(rawPolys)
        : manifold::CrossSection::EvenOdd(rawPolys);
    if (cs.IsEmpty()) return ezy_manifold_empty();

    auto clean = cs.Simplify(0.008);
    if (clean.IsEmpty()) clean = cs;
    auto m = manifold::Manifold::Extrude(clean.ToPolygons(), h)
                 .Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    return wrap(std::move(m));
}

EzyManifold* ezy_manifold_honeycomb_cutter(const EzyManifold* host_in_face_frame,
                                           double sample_top_z,
                                           double sample_bot_z,
                                           double extrude_min_z,
                                           double extrude_max_z,
                                           double cell_size,
                                           double wall_thickness,
                                           double outer_border,
                                           double rotation_deg) {
    if (!host_in_face_frame || host_in_face_frame->impl.IsEmpty()) return ezy_manifold_empty();
    const double extrudeH = extrude_max_z - extrude_min_z;
    if (extrudeH < kMinDim) return ezy_manifold_empty();

    const double zHi = std::max(sample_top_z, sample_bot_z);
    const double zLo = std::min(sample_top_z, sample_bot_z);
    const double span = std::max(0.0, zHi - zLo);
    const double eps = std::min(0.15, span * 0.12);

    // Intersect slices across the full cut depth so angled/stepped walls AND existing screw holes
    // stay 100% protected by a solid structural border!
    manifold::CrossSection sTop(host_in_face_frame->impl.Slice(zHi - eps));
    if (sTop.IsEmpty()) return ezy_manifold_empty();

    manifold::CrossSection safeRegion = sTop;
    if (span > 0.3) {
        manifold::CrossSection sMid(host_in_face_frame->impl.Slice((zHi + zLo) * 0.5));
        manifold::CrossSection sBot(host_in_face_frame->impl.Slice(zLo + eps));
        manifold::CrossSection combined = safeRegion ^ sMid ^ sBot;
        if (!combined.IsEmpty()) {
            safeRegion = std::move(combined);
        }
    }

    const double border = std::max(0.4, outer_border);
    manifold::CircularQuality q;
    q.segments = 16;
    manifold::CrossSection insetRegion = safeRegion.Offset(-border, manifold::CrossSection::JoinType::Round, 2.0, q);
    if (insetRegion.IsEmpty()) return ezy_manifold_empty();

    const auto bounds = insetRegion.Bounds();
    const manifold::vec2 bSize = bounds.Size();
    if (bSize.x < 1.0 || bSize.y < 1.0) return ezy_manifold_empty();

    const manifold::vec2 center = (bounds.min + bounds.max) * 0.5;
    const double cellAF = std::max(1.8, cell_size);       // across flats
    const double wall = std::max(0.6, wall_thickness);    // solid web between neighboring cells
    const double pitch = cellAF + wall;                   // exact center-to-center spacing
    const double radius = cellAF / std::sqrt(3.0);        // center-to-vertex circumradius
    const double dx = pitch * std::sqrt(3.0) * 0.5;
    const double dy = pitch;

    const double rotRad = rotation_deg * kPi / 180.0;
    const double cRot = std::cos(rotRad);
    const double sRot = std::sin(rotRad);

    const double halfDiag = 0.5 * std::hypot(bSize.x, bSize.y) + radius + pitch;
    const int maxCol = std::min(60, static_cast<int>(std::ceil(halfDiag / dx)) + 1);
    const int maxRow = std::min(60, static_cast<int>(std::ceil(halfDiag / dy)) + 1);

    // Precompute unrotated flat-top hex vertex offsets (CCW)
    double vx[6], vy[6];
    for (int k = 0; k < 6; ++k) {
        const double a = (kPi / 3.0) * static_cast<double>(k);
        const double lx = radius * std::cos(a);
        const double ly = radius * std::sin(a);
        vx[k] = lx * cRot - ly * sRot;
        vy[k] = lx * sRot + ly * cRot;
    }

    manifold::Polygons hexPolys;
    const int maxCells = 1800;
    for (int col = -maxCol; col <= maxCol && static_cast<int>(hexPolys.size()) < maxCells; ++col) {
        const double localX = static_cast<double>(col) * dx;
        const double staggerY = (col & 1) ? (dy * 0.5) : 0.0;
        for (int row = -maxRow; row <= maxRow && static_cast<int>(hexPolys.size()) < maxCells; ++row) {
            const double localY = static_cast<double>(row) * dy + staggerY;
            const double cx = center.x + localX * cRot - localY * sRot;
            const double cy = center.y + localX * sRot + localY * cRot;

            // Fast bounding-rect reject
            if (cx + radius < bounds.min.x || cx - radius > bounds.max.x ||
                cy + radius < bounds.min.y || cy - radius > bounds.max.y) {
                continue;
            }

            manifold::SimplePolygon hex;
            hex.reserve(6);
            for (int k = 0; k < 6; ++k) {
                hex.push_back({cx + vx[k], cy + vy[k]});
            }
            hexPolys.push_back(std::move(hex));
        }
    }
    if (hexPolys.empty()) return ezy_manifold_empty();

    manifold::CrossSection hexGrid(hexPolys);
    manifold::CrossSection clipped = hexGrid ^ insetRegion;
    if (clipped.IsEmpty()) return ezy_manifold_empty();

    // Filter out tiny fragile sliver cells near curved/angled borders (< 14% of a full hex area)
    const double fullHexArea = (std::sqrt(3.0) * 0.5) * cellAF * cellAF;
    const double minCellArea = fullHexArea * 0.14;
    auto parts = clipped.Decompose();

    manifold::Polygons finalPolys;
    finalPolys.reserve(parts.size());
    for (const auto& cell : parts) {
        if (cell.Area() >= minCellArea) {
            auto cp = cell.ToPolygons();
            for (auto& poly : cp) {
                finalPolys.push_back(std::move(poly));
            }
        }
    }
    if (finalPolys.empty()) return ezy_manifold_empty();

    auto cutter = manifold::Manifold::Extrude(finalPolys, extrudeH)
                      .Translate(manifold::vec3(0.0, 0.0, extrude_min_z));
    return wrap(std::move(cutter));
}

}  // extern "C"

namespace {

bool isSingleConvexCrossSection(const manifold::CrossSection& cs) {
    const auto polys = cs.ToPolygons();
    if (polys.size() != 1 || polys[0].size() < 3) return false;
    const auto& p = polys[0];
    const size_t n = p.size();
    for (size_t i = 0; i < n; ++i) {
        const auto& a = p[i];
        const auto& b = p[(i + 1) % n];
        const auto& c = p[(i + 2) % n];
        const double cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
        if (cross < -1e-4) return false;
    }
    return true;
}

manifold::Manifold buildBevelCapEnvelope(const manifold::CrossSection& faceCS,
                                         double zBase,
                                         double zTip,
                                         double chamferSize) {
    manifold::CircularQuality q;
    q.segments = 18;
    const manifold::CrossSection inset =
        faceCS.Offset(-chamferSize, manifold::CrossSection::JoinType::Miter, 2.2, q);
    if (inset.IsEmpty()) return manifold::Manifold();

    // Fast, mathematically exact 1-facet 45° chamfer via Convex Hull for any convex cross-section
    // (Boxes, Rounded Boxes, Cylinders, Hex Prisms, Wedges)!
    if (isSingleConvexCrossSection(faceCS) && isSingleConvexCrossSection(inset)) {
        const double eps = 0.002;
        const double baseZ = (zTip > zBase) ? zBase : (zBase - eps);
        const double tipZ = (zTip > zBase) ? (zTip - eps) : zTip;
        auto baseThin = manifold::Manifold::Extrude(faceCS.ToPolygons(), eps)
                            .Translate(manifold::vec3(0.0, 0.0, baseZ));
        auto tipThin = manifold::Manifold::Extrude(inset.ToPolygons(), eps)
                           .Translate(manifold::vec3(0.0, 0.0, tipZ));
        return manifold::Manifold::Hull({baseThin, tipThin});
    }

    // Concave / multi-contour fallback: smooth 8-layer stepped offset envelope (zero inner-corner damage!)
    const int steps = 8;
    const double zLo = std::min(zBase, zTip);
    const double zHi = std::max(zBase, zTip);
    const double span = std::max(kMinDim, zHi - zLo);
    const double dz = span / static_cast<double>(steps);
    std::vector<manifold::Manifold> slabs;
    slabs.reserve(steps);
    for (int i = 0; i < steps; ++i) {
        const double tMid = (static_cast<double>(i) + 0.5) / static_cast<double>(steps);
        const double z0 = zLo + static_cast<double>(i) * dz;
        const double hSlab = dz + (i + 1 < steps ? 0.01 : 0.0);
        // Fraction from base (0) toward tip (1)
        const double frac = (zTip > zBase) ? tMid : (1.0 - tMid);
        const double offsetAmt = -frac * chamferSize;
        manifold::CrossSection layerCS =
            (std::abs(offsetAmt) < 1e-4)
                ? faceCS
                : faceCS.Offset(offsetAmt, manifold::CrossSection::JoinType::Miter, 2.2, q);
        if (!layerCS.IsEmpty()) {
            slabs.push_back(manifold::Manifold::Extrude(layerCS.ToPolygons(), hSlab)
                                .Translate(manifold::vec3(0.0, 0.0, z0)));
        }
    }
    if (slabs.empty()) return manifold::Manifold();
    if (slabs.size() == 1) return slabs[0];
    return manifold::Manifold::BatchBoolean(slabs, manifold::OpType::Add);
}

}  // namespace

extern "C" {

EzyManifold* ezy_manifold_shell(const EzyManifold* host_in_face_frame,
                                double wall_thickness,
                                double floor_thickness,
                                bool is_closed) {
    if (!host_in_face_frame || host_in_face_frame->impl.IsEmpty()) return ezy_manifold_empty();
    const auto& host = host_in_face_frame->impl;
    const auto b = host.BoundingBox();
    const double H = b.max.z - b.min.z;
    const double wall = std::max(0.4, wall_thickness);
    const double flr = std::max(0.4, floor_thickness);

    const double cavityBotZ = b.min.z + flr;
    const double cavityTopZ = is_closed ? (b.max.z - flr) : b.max.z;
    const double cavityH = cavityTopZ - cavityBotZ;
    if (cavityH <= 0.35 || H <= 0.8) {
        return ezy_manifold_clone(host_in_face_frame);
    }

    const double eps = std::min(0.12, cavityH * 0.1);
    manifold::CrossSection sBot(host.Slice(cavityBotZ + eps));
    manifold::CrossSection sMid(host.Slice((cavityBotZ + cavityTopZ) * 0.5));
    manifold::CrossSection sTop(host.Slice(cavityTopZ - eps));

    manifold::CircularQuality q;
    q.segments = 20;

    // Constant-profile fast path (Boxes, Rounded Boxes, Cylinders, Hexes, Brackets, Cut Halves!)
    const double aBot = sBot.Area();
    const double aMid = sMid.Area();
    const double aTop = sTop.Area();
    const double aMax = std::max({aBot, aMid, aTop, 1.0});
    const bool isConstantPrism =
        !sBot.IsEmpty() && !sMid.IsEmpty() && !sTop.IsEmpty() &&
        (std::abs(aTop - aBot) / aMax < 0.015) &&
        (std::abs(aMid - aBot) / aMax < 0.015);

    if (isConstantPrism) {
        manifold::CrossSection safeCS = sBot ^ sMid ^ sTop;
        if (safeCS.IsEmpty()) safeCS = sMid;
        manifold::CrossSection innerCS = safeCS.Offset(-wall, manifold::CrossSection::JoinType::Round, 2.0, q);
        if (innerCS.IsEmpty()) {
            return ezy_manifold_clone(host_in_face_frame);
        }
        const double extrudeTop = is_closed ? cavityTopZ : (b.max.z + 1.5);
        auto cavity = manifold::Manifold::Extrude(innerCS.ToPolygons(), extrudeTop - cavityBotZ)
                          .Translate(manifold::vec3(0.0, 0.0, cavityBotZ));
        return wrap(host - cavity);
    }

    // General varying-profile path (Cones, Spheres, Wedges, Organic STLs): multi-slice inset cavity
    const int numSlices = std::clamp(static_cast<int>(std::ceil(cavityH / 0.85)), 12, 26);
    const double dz = cavityH / static_cast<double>(numSlices);
    std::vector<manifold::Manifold> slabs;
    slabs.reserve(numSlices);

    for (int i = 0; i < numSlices; ++i) {
        const double z0 = cavityBotZ + static_cast<double>(i) * dz;
        const double zMid = z0 + dz * 0.5;
        manifold::CrossSection s(host.Slice(zMid));
        if (s.IsEmpty()) continue;
        manifold::CrossSection inset = s.Offset(-wall * 1.12, manifold::CrossSection::JoinType::Round, 2.0, q);
        if (inset.IsEmpty()) continue;
        const bool isLast = (i == numSlices - 1);
        const double hSlab = (isLast && !is_closed) ? (dz + 1.5) : (dz + 0.04);
        slabs.push_back(manifold::Manifold::Extrude(inset.ToPolygons(), hSlab)
                            .Translate(manifold::vec3(0.0, 0.0, z0)));
    }
    if (slabs.empty()) {
        return ezy_manifold_clone(host_in_face_frame);
    }
    auto cavity = (slabs.size() == 1)
                      ? slabs[0]
                      : manifold::Manifold::BatchBoolean(slabs, manifold::OpType::Add);
    return wrap(host - cavity);
}

EzyManifold* ezy_manifold_matching_lid(const EzyManifold* host_in_face_frame,
                                       double wall_thickness,
                                       double lid_thickness,
                                       double lip_depth,
                                       double clearance) {
    if (!host_in_face_frame || host_in_face_frame->impl.IsEmpty()) return ezy_manifold_empty();
    const auto& host = host_in_face_frame->impl;
    const auto b = host.BoundingBox();
    const double H = b.max.z - b.min.z;
    if (H < 0.8) return ezy_manifold_empty();

    const double wall = std::max(0.6, wall_thickness);
    const double capH = std::max(1.0, lid_thickness);
    const double lipH = std::max(0.0, lip_depth);
    const double clr  = std::clamp(clearance, 0.05, 1.5);

    // Sample just inside the open rim (+Z face of host_in_face_frame)
    const double eps = std::min(0.25, H * 0.08);
    manifold::CrossSection rimSlice(host.Slice(b.max.z - eps));
    if (rimSlice.IsEmpty()) return ezy_manifold_empty();

    // Separate outer perimeter polygons (CCW, area > 0) from inner cavity hole polygons (CW, area < 0)
    const auto polys = rimSlice.ToPolygons();
    manifold::Polygons outerPolys;
    manifold::Polygons cavityPolys;
    for (const auto& poly : polys) {
        if (poly.size() < 3) continue;
        double area2 = 0.0;
        for (size_t i = 0; i < poly.size(); ++i) {
            const auto& p0 = poly[i];
            const auto& p1 = poly[(i + 1) % poly.size()];
            area2 += (p0.x * p1.y - p1.x * p0.y);
        }
        if (area2 > 1e-4) {
            outerPolys.push_back(poly);
        } else if (area2 < -1e-4) {
            manifold::SimplePolygon rev(poly.rbegin(), poly.rend());
            cavityPolys.push_back(std::move(rev));
        }
    }
    if (outerPolys.empty()) return ezy_manifold_empty();

    manifold::CircularQuality q;
    q.segments = 24;

    manifold::CrossSection outerCS = manifold::CrossSection::NonZero(outerPolys);
    if (outerCS.IsEmpty()) return ezy_manifold_empty();

    // Exact cavity cross-section: prefer the actual sliced cavity hole so complex shells fit with 0 collision!
    manifold::CrossSection cavityCS =
        !cavityPolys.empty()
            ? manifold::CrossSection::NonZero(cavityPolys)
            : outerCS.Offset(-wall, manifold::CrossSection::JoinType::Round, 2.0, q);

    // Outer cap rests flat on Z = 0..capH (printed upside-down for zero overhangs!)
    auto lidSolid = manifold::Manifold::Extrude(outerCS.ToPolygons(), capH);

    if (lipH >= 0.4 && !cavityCS.IsEmpty()) {
        manifold::CrossSection lipOuter =
            cavityCS.Offset(-clr, manifold::CrossSection::JoinType::Round, 2.0, q);
        if (!lipOuter.IsEmpty()) {
            const double lipWall = std::max(1.4, std::min(wall * 0.85, 2.6));
            manifold::CrossSection lipInner =
                lipOuter.Offset(-lipWall, manifold::CrossSection::JoinType::Round, 2.0, q);
            manifold::CrossSection lipProfile = lipInner.IsEmpty() ? lipOuter : (lipOuter - lipInner);
            if (!lipProfile.IsEmpty()) {
                const double weld = std::min(0.25, capH * 0.25);
                auto lipSolid = manifold::Manifold::Extrude(lipProfile.ToPolygons(), lipH + weld)
                                    .Translate(manifold::vec3(0.0, 0.0, capH - weld));
                lidSolid = lidSolid + lipSolid;
            }
        }
    }

    if (lidSolid.IsEmpty()) return ezy_manifold_empty();
    // Recenter cleanly around local origin (0,0,0) so transform.position.z = height/2 grounds it at Z = 0
    const auto lb = lidSolid.BoundingBox();
    const double cx = (lb.min.x + lb.max.x) * 0.5;
    const double cy = (lb.min.y + lb.max.y) * 0.5;
    const double cz = (lb.min.z + lb.max.z) * 0.5;
    return wrap(lidSolid.Translate(manifold::vec3(-cx, -cy, -cz)));
}

EzyManifold* ezy_manifold_bevel_z(const EzyManifold* host,
                                  double chamfer_size,
                                  bool apply_top,
                                  bool apply_bottom) {
    if (!host || host->impl.IsEmpty()) return ezy_manifold_empty();
    if (!apply_top && !apply_bottom) return ezy_manifold_clone(host);

    const auto& m = host->impl;
    const auto b = m.BoundingBox();
    const double H = b.max.z - b.min.z;
    const double minXY = std::min(b.max.x - b.min.x, b.max.y - b.min.y);
    if (H < 0.8 || minXY < 0.8) return ezy_manifold_clone(host);

    const double maxAllowed = std::min(minXY * 0.42, (apply_top && apply_bottom) ? (H * 0.42) : (H * 0.82));
    const double c = std::clamp(chamfer_size, 0.15, std::max(0.15, maxAllowed));
    const double eps = std::min(0.08, c * 0.15);

    std::vector<manifold::Manifold> parts;
    parts.reserve(3);

    const double midMinZ = apply_bottom ? (b.min.z + c - 0.02) : (b.min.z - 1.0);
    const double midMaxZ = apply_top ? (b.max.z - c + 0.02) : (b.max.z + 1.0);
    if (midMaxZ > midMinZ + 0.01) {
        const double pad = 4.0;
        const double w = (b.max.x - b.min.x) + pad * 2.0;
        const double d = (b.max.y - b.min.y) + pad * 2.0;
        const double cx = (b.min.x + b.max.x) * 0.5;
        const double cy = (b.min.y + b.max.y) * 0.5;
        const double mh = midMaxZ - midMinZ;
        parts.push_back(manifold::Manifold::Cube(manifold::vec3(w, d, mh), true)
                            .Translate(manifold::vec3(cx, cy, (midMinZ + midMaxZ) * 0.5)));
    }

    if (apply_top) {
        manifold::CrossSection topCS(m.Slice(b.max.z - eps));
        if (!topCS.IsEmpty()) {
            auto cap = buildBevelCapEnvelope(topCS, b.max.z - c, b.max.z, c);
            if (!cap.IsEmpty()) parts.push_back(std::move(cap));
        }
    }

    if (apply_bottom) {
        manifold::CrossSection botCS(m.Slice(b.min.z + eps));
        if (!botCS.IsEmpty()) {
            auto cap = buildBevelCapEnvelope(botCS, b.min.z + c, b.min.z, c);
            if (!cap.IsEmpty()) parts.push_back(std::move(cap));
        }
    }

    if (parts.empty()) return ezy_manifold_clone(host);
    auto envelope = (parts.size() == 1)
                        ? parts[0]
                        : manifold::Manifold::BatchBoolean(parts, manifold::OpType::Add);
    if (envelope.IsEmpty()) return ezy_manifold_clone(host);

    auto result = m ^ envelope;
    if (result.IsEmpty()) return ezy_manifold_clone(host);
    return wrap(std::move(result));
}

EzyManifold* ezy_manifold_gear(int teeth,
                               double module_mm,
                               double thickness,
                               double pressure_angle_deg,
                               double backlash_mm,
                               int style,
                               double helix_angle_deg,
                               int bore_style,
                               double bore_diameter,
                               bool lighten_holes) {
    const int N = std::clamp(teeth, 6, 120);
    const double m = std::clamp(module_mm, 0.5, 8.0);
    const double h = std::clamp(thickness, 1.0, 120.0);
    const double alpha = std::clamp(pressure_angle_deg, 14.5, 28.0) * (kPi / 180.0);
    const double backlash = std::clamp(backlash_mm, 0.0, 0.8);

    const double rp = 0.5 * m * static_cast<double>(N);
    const double rb = rp * std::cos(alpha);
    const double raRaw = rp + m;
    const double rf = std::max(rp - 1.25 * m, rp * 0.35);

    const double pitchAngle = (2.0 * kPi) / static_cast<double>(N);
    const double invAlpha = std::tan(alpha) - alpha;
    const double halfToothPitch = (kPi / (2.0 * static_cast<double>(N))) - (backlash * 0.5) / std::max(rp, 0.5);
    const double halfToothBase = std::max(0.008, halfToothPitch + invAlpha);

    // Clamp outer addendum radius if teeth would sharpen to a point so polygon never self-intersects
    double ra = raRaw;
    if (ra > rb + 1e-5) {
        const double phiA = std::acos(std::clamp(rb / ra, -1.0, 1.0));
        const double invA = std::tan(phiA) - phiA;
        if (invA >= halfToothBase - 0.004) {
            // Binary search safe tip radius
            double lo = std::max(rb, rf);
            double hi = raRaw;
            for (int it = 0; it < 18; ++it) {
                const double mid = 0.5 * (lo + hi);
                const double phiM = std::acos(std::clamp(rb / mid, -1.0, 1.0));
                const double invM = std::tan(phiM) - phiM;
                if (invM < halfToothBase - 0.006) lo = mid;
                else hi = mid;
            }
            ra = lo;
        }
    }

    const double rStart = std::max(rb, rf);
    const int flankSteps = 6;
    manifold::SimplePolygon poly;
    poly.reserve(static_cast<size_t>(N) * (2 * flankSteps + 8));

    auto pushUnique = [&](double x, double y) {
        if (!poly.empty()) {
            const double dx = x - poly.back().x;
            const double dy = y - poly.back().y;
            if (dx * dx + dy * dy < 1e-9) return;
        }
        poly.push_back({x, y});
    };

    for (int i = 0; i < N; ++i) {
        const double tc = static_cast<double>(i) * pitchAngle;
        const double rootRightAngle = tc - halfToothBase;
        const double rootLeftAngle = tc + halfToothBase;

        // Root transition on right side (if dedendum < base circle)
        if (rf < rb - 1e-4) {
            const double rAngle = rootRightAngle - 0.012 * pitchAngle;
            pushUnique(rf * std::cos(rAngle), rf * std::sin(rAngle));
        }

        // Right involute flank (from rStart up to ra)
        for (int s = 0; s <= flankSteps; ++s) {
            const double t = static_cast<double>(s) / static_cast<double>(flankSteps);
            const double r = rStart + (ra - rStart) * t;
            const double phi = (r > rb) ? std::acos(std::clamp(rb / r, -1.0, 1.0)) : 0.0;
            const double invR = std::tan(phi) - phi;
            const double a = tc - halfToothBase + invR;
            pushUnique(r * std::cos(a), r * std::sin(a));
        }

        // Tip midpoint on outer addendum circle
        pushUnique(ra * std::cos(tc), ra * std::sin(tc));

        // Left involute flank (from ra down to rStart)
        for (int s = flankSteps; s >= 0; --s) {
            const double t = static_cast<double>(s) / static_cast<double>(flankSteps);
            const double r = rStart + (ra - rStart) * t;
            const double phi = (r > rb) ? std::acos(std::clamp(rb / r, -1.0, 1.0)) : 0.0;
            const double invR = std::tan(phi) - phi;
            const double a = tc + halfToothBase - invR;
            pushUnique(r * std::cos(a), r * std::sin(a));
        }

        // Root transition on left side
        if (rf < rb - 1e-4) {
            const double lAngle = rootLeftAngle + 0.012 * pitchAngle;
            pushUnique(rf * std::cos(lAngle), rf * std::sin(lAngle));
        }

        // Mid-valley point on root circle between tooth i and tooth i+1
        const double valleyAngle = tc + 0.5 * pitchAngle;
        pushUnique(rf * std::cos(valleyAngle), rf * std::sin(valleyAngle));
    }

    manifold::Polygons rawPolys;
    rawPolys.push_back(std::move(poly));
    manifold::CrossSection gearCS = manifold::CrossSection::NonZero(rawPolys);
    if (gearCS.IsEmpty()) return ezy_manifold_empty();

    const auto cleanPolys = gearCS.ToPolygons();
    manifold::Manifold solid;

    const double clampedHelixDeg = std::clamp(helix_angle_deg, -45.0, 45.0);
    const double helixRad = clampedHelixDeg * (kPi / 180.0);

    if (style == 1 && std::abs(clampedHelixDeg) > 0.5) {
        // Helical gear: exact helix angle along pitch cylinder
        const double twistDeg = (h * std::tan(helixRad) / std::max(rp, 0.5)) * (180.0 / kPi);
        const int nDiv = std::clamp(static_cast<int>(std::ceil(std::abs(twistDeg) / 2.2)) + 4, 8, 44);
        solid = manifold::Manifold::Extrude(cleanPolys, h, nDiv, twistDeg)
                    .Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    } else if (style == 2 && std::abs(clampedHelixDeg) > 0.5) {
        // Herringbone (Double-Helical) gear: bottom half twists +twistHalf, top half twists back -twistHalf!
        const double halfH = h * 0.5;
        const double twistHalf = (halfH * std::tan(helixRad) / std::max(rp, 0.5)) * (180.0 / kPi);
        const int nDiv = std::clamp(static_cast<int>(std::ceil(std::abs(twistHalf) / 2.2)) + 3, 6, 28);
        const double overlap = 0.004;
        const double botTwist = twistHalf * ((halfH + overlap) / std::max(halfH, 0.1));
        auto bot = manifold::Manifold::Extrude(cleanPolys, halfH + overlap, nDiv, botTwist)
                       .Translate(manifold::vec3(0.0, 0.0, -halfH));
        auto top = manifold::Manifold::Extrude(cleanPolys, halfH, nDiv, -twistHalf)
                       .Rotate(0.0, 0.0, twistHalf);
        solid = bot + top;
    } else {
        // Classic Spur gear
        solid = manifold::Manifold::Extrude(cleanPolys, h)
                    .Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
    }

    // Subtract straight vertical center bore AFTER helical twist so motor shafts slide straight in!
    const double maxSafeBore = std::max(0.0, (rf * 2.0) - 2.4);
    const double boreD = std::clamp(bore_diameter, 0.0, maxSafeBore);
    if (bore_style != 0 && boreD >= 1.0) {
        const double cutH = h + 4.0;
        manifold::Manifold boreCutter;
        if (bore_style == 1) {
            manifold::CircularQuality qBore;
            qBore.segments = 44;
            boreCutter = manifold::Manifold::Cylinder(cutH, boreD * 0.5, boreD * 0.5, qBore, true);
        } else if (bore_style == 2) {
            // D-Shaft bore (flat cut at X = +0.40 * boreD for standard N20/stepper D-shafts)
            const double r = boreD * 0.5;
            const double flatX = r * 0.78;
            manifold::SimplePolygon dPoly;
            const int segs = 40;
            for (int k = 0; k < segs; ++k) {
                const double a = (2.0 * kPi * static_cast<double>(k)) / static_cast<double>(segs);
                double x = r * std::cos(a);
                double y = r * std::sin(a);
                if (x > flatX) x = flatX;
                dPoly.push_back({x, y});
            }
            manifold::Polygons dp;
            dp.push_back(std::move(dPoly));
            boreCutter = manifold::Manifold::Extrude(dp, cutH).Translate(manifold::vec3(0.0, 0.0, -cutH * 0.5));
        } else if (bore_style == 3) {
            // Hex shaft bore (across flats = boreD)
            const double hexR = boreD / std::sqrt(3.0);
            manifold::SimplePolygon hPoly;
            for (int k = 0; k < 6; ++k) {
                const double a = (kPi / 3.0) * static_cast<double>(k);
                hPoly.push_back({hexR * std::cos(a), hexR * std::sin(a)});
            }
            manifold::Polygons hp;
            hp.push_back(std::move(hPoly));
            boreCutter = manifold::Manifold::Extrude(hp, cutH).Translate(manifold::vec3(0.0, 0.0, -cutH * 0.5));
        }
        if (!boreCutter.IsEmpty()) {
            solid = solid - boreCutter;
        }
    }

    // Optional circular spoke weight-saving cutouts when web is wide enough
    if (lighten_holes) {
        const double innerR = (bore_style != 0 ? boreD * 0.5 : 0.0) + 2.4;
        const double outerR = rf - 2.4;
        const double webSpan = outerR - innerR;
        if (webSpan >= 6.0) {
            const double ringR = 0.5 * (innerR + outerR);
            const int spokeCount = (ringR >= 18.0) ? 6 : 5;
            const double maxHoleR = std::min(webSpan * 0.38, (ringR * std::sin(kPi / static_cast<double>(spokeCount))) - 1.5);
            if (maxHoleR >= 1.8) {
                const double cutH = h + 4.0;
                std::vector<manifold::Manifold> cutters;
                cutters.reserve(spokeCount);
                manifold::CircularQuality qSpoke;
                qSpoke.segments = 28;
                for (int k = 0; k < spokeCount; ++k) {
                    const double a = (2.0 * kPi * static_cast<double>(k)) / static_cast<double>(spokeCount);
                    cutters.push_back(
                        manifold::Manifold::Cylinder(cutH, maxHoleR, maxHoleR, qSpoke, true)
                            .Translate(manifold::vec3(ringR * std::cos(a), ringR * std::sin(a), 0.0))
                    );
                }
                solid = solid - manifold::Manifold::BatchBoolean(cutters, manifold::OpType::Add);
            }
        }
    }

    return wrap(std::move(solid));
}

EzyManifold* ezy_manifold_morpho(const EzyManifold* host,
                                 double twist_deg,
                                 double taper_ratio,
                                 double bulge_ratio,
                                 double bend_deg,
                                 double wave_amp,
                                 double wave_freq,
                                 int wave_mode,
                                 const double* sculpt_data,
                                 uint32_t sculpt_count) {
    if (!host || host->impl.IsEmpty()) return ezy_manifold_empty();

    const bool hasGlobal = std::abs(twist_deg) > 0.1 || std::abs(taper_ratio) > 0.002 ||
                           std::abs(bulge_ratio) > 0.002 || std::abs(bend_deg) > 0.1 ||
                           std::abs(wave_amp) > 0.02;
    const bool hasSculpt = (sculpt_data != nullptr && sculpt_count > 0);
    if (!hasGlobal && !hasSculpt) {
        return ezy_manifold_clone(host);
    }

    const auto origB = host->impl.BoundingBox();
    const double sx = std::max(0.1, origB.max.x - origB.min.x);
    const double sy = std::max(0.1, origB.max.y - origB.min.y);
    const double sz = std::max(0.1, origB.max.z - origB.min.z);
    const double cx = 0.5 * (origB.min.x + origB.max.x);
    const double cy = 0.5 * (origB.min.y + origB.max.y);
    const double minZ = origB.min.z;

    // Refine coarse meshes smoothly before warping so curves, flutes, bends & clay strokes stay silky smooth!
    manifold::Manifold work = host->impl;
    const double maxDim = std::max(sx, std::max(sy, sz));
    const double targetEdge = hasSculpt
        ? std::clamp(maxDim / 20.0, 1.3, 4.2)
        : std::clamp(maxDim / 16.0, 1.6, 5.2);
    if (work.NumTri() < 26000) {
        work = work.RefineToLength(targetEdge);
    }

    const double twistRad = std::clamp(twist_deg, -720.0, 720.0) * (kPi / 180.0);
    const double taper = std::clamp(taper_ratio, -0.78, 1.5);
    const double bulge = std::clamp(bulge_ratio, -0.65, 1.2);
    const double bendRad = std::clamp(bend_deg, -180.0, 180.0) * (kPi / 180.0);
    const double amp = std::clamp(wave_amp, -12.0, 12.0);
    const double freq = std::clamp(wave_freq, 1.0, 20.0);
    const bool keepBedFlat = std::abs(bend_deg) < 0.1;

    struct SculptStroke {
        double cx, cy, cz;
        double dx, dy, dz;
        double radius, strength;
    };
    std::vector<SculptStroke> strokes;
    if (hasSculpt) {
        strokes.reserve(sculpt_count);
        for (uint32_t i = 0; i < sculpt_count; ++i) {
            const double* d = sculpt_data + static_cast<size_t>(i) * 8;
            const double r = std::max(1.5, d[6]);
            strokes.push_back({d[0], d[1], d[2], d[3], d[4], d[5], r, d[7]});
        }
    }

    auto warped = work.Warp([&](manifold::vec3& p) {
        const double t = std::clamp((p.z - minZ) / sz, 0.0, 1.0);
        double rx = p.x - cx;
        double ry = p.y - cy;

        // 1. Taper (bottom = 1.0, top = 1.0 + taper) + Bulge/Pinch bell along Z
        const double taperScale = std::max(0.15, 1.0 + taper * t);
        const double bulgeScale = std::max(0.20, 1.0 + bulge * std::sin(kPi * t));
        const double radialScale = taperScale * bulgeScale;
        rx *= radialScale;
        ry *= radialScale;

        // 2. Organic Wave / Flutes / Ripples
        if (std::abs(amp) > 0.02) {
            const double rad = std::hypot(rx, ry);
            if (rad > 0.25) {
                const double ang = std::atan2(ry, rx);
                double waveVal = 0.0;
                if (wave_mode == 0) {
                    // Radial fluted ribs around circumference (designer planters & knurled grips!)
                    waveVal = std::cos(ang * freq);
                } else if (wave_mode == 1) {
                    // Horizontal layered organic ripples along Z (zero at bottom Z so base stays flat!)
                    waveVal = std::sin(t * freq * kPi);
                } else {
                    // Spiral organic wave
                    waveVal = std::cos(ang * freq + t * 2.0 * kPi);
                }
                const double newRad = std::max(0.25, rad + amp * waveVal);
                const double s = newRad / rad;
                rx *= s;
                ry *= s;
            }
        }

        // 3. Helical Twist around local Z axis (bottom t=0 stays flat & unrotated!)
        if (std::abs(twistRad) > 1e-4) {
            const double a = twistRad * t;
            const double c = std::cos(a);
            const double s = std::sin(a);
            const double nx = rx * c - ry * s;
            const double ny = rx * s + ry * c;
            rx = nx;
            ry = ny;
        }

        p.x = cx + rx;
        p.y = cy + ry;

        // 4. Smooth Circular Bend along X-Z (arches, ergonomic handles, curved brackets!)
        if (std::abs(bendRad) > 1e-3) {
            const double span = std::max(1.0, sx);
            const double R = span / bendRad;
            const double theta = (p.x - cx) / R;
            const double zRel = p.z - (minZ + sz * 0.5);
            const double rCur = R - zRel;
            p.x = cx + rCur * std::sin(theta);
            p.z = (minZ + sz * 0.5) + (R - rCur * std::cos(theta));
        }

        // 5. Interactive Clay Sculpt Strokes (smooth C2 falloff!)
        for (const auto& st : strokes) {
            const double dx = p.x - st.cx;
            const double dy = p.y - st.cy;
            const double dz = p.z - st.cz;
            const double d2 = dx * dx + dy * dy + dz * dz;
            const double r2 = st.radius * st.radius;
            if (d2 < r2) {
                const double u = 1.0 - (d2 / r2);
                const double weight = u * u;
                p.x += st.dx * st.strength * weight;
                p.y += st.dy * st.strength * weight;
                p.z += st.dz * st.strength * weight;
            }
        }

        // Preserve flat print-bed bottom when not bending so the morphed object prints cleanly!
        if (keepBedFlat && p.z < minZ) {
            p.z = minZ;
        }
    });

    if (warped.IsEmpty() || warped.Status() != manifold::Manifold::Error::NoError) {
        return ezy_manifold_clone(host);
    }
    return wrap(std::move(warped));
}

EzyManifold* ezy_manifold_threaded_cylinder(double major_diameter,
                                            double pitch,
                                            double thread_depth,
                                            double height,
                                            int segments_per_turn,
                                            bool left_handed,
                                            bool lead_in_chamfer) {
    const double h = std::max(height, kMinDim);
    const double rMajor = std::max(major_diameter, 1.0) * 0.5;
    const double p = std::clamp(pitch, 0.5, std::max(0.5, h));
    // Clamp thread depth to remain self-supporting and leave a solid inner core
    const double maxSafeDepth = std::min(rMajor * 0.45, p * 0.42);
    const double depth = std::clamp(thread_depth, 0.15, std::max(0.15, maxSafeDepth));
    const double rMinor = std::max(0.25, rMajor - depth);

    const int nSegs = std::clamp(segments_per_turn, 24, 96);

    // Build exact 1-start polar cross-section r(u) for u in [0, 1):
    // 0.00..0.12 root flat -> 0.12..0.50 rising flank -> 0.50..0.62 crest flat -> 0.62..1.00 falling flank
    // When extruded along Z with twistDegrees = ±360 * (h / pitch), this forms a mathematically exact,
    // 100% watertight helical screw thread with every crest/valley edge aligned along the true spiral!
    manifold::SimplePolygon crossSection;
    crossSection.reserve(nSegs);
    for (int i = 0; i < nSegs; ++i) {
        const double u = static_cast<double>(i) / static_cast<double>(nSegs);
        double t = 0.0;
        if (u < 0.12) {
            t = 0.0;
        } else if (u < 0.50) {
            t = (u - 0.12) / 0.38;
        } else if (u < 0.62) {
            t = 1.0;
        } else {
            t = 1.0 - (u - 0.62) / 0.38;
        }
        const double r = rMinor + (rMajor - rMinor) * t;
        const double theta = 2.0 * kPi * u;
        crossSection.push_back({r * std::cos(theta), r * std::sin(theta)});
    }

    manifold::Polygons polys;
    polys.push_back(std::move(crossSection));

    const double turns = h / p;
    const int nDivs = std::max(6, static_cast<int>(std::ceil(turns * 16.0)));
    // Right-hand thread: advancing +Z rotates the 2D polar lobe CCW (+360° per pitch) so grooves climb right-up.
    // Rotating back by -twistDeg * 0.5 locks phase = 0 at z = 0 regardless of height, so external bolts
    // and internal threaded holes of different lengths interlock tooth-for-tooth with zero interference!
    const double twistDeg = (left_handed ? -360.0 : 360.0) * turns;

    auto threadSolid = manifold::Manifold::Extrude(polys, h, nDivs, twistDeg)
                           .Translate(manifold::vec3(0.0, 0.0, -h * 0.5))
                           .Rotate(0.0, 0.0, -twistDeg * 0.5);

    // Optional 45° lead-in chamfer at top & bottom ends so 3D-printed threads engage cleanly without binding
    if (lead_in_chamfer && h > depth * 2.4) {
        const double bevelH = std::min(depth * 1.05, h * 0.22);
        const double midH = std::max(kMinDim, h - 2.0 * bevelH);
        const double rEnd = std::max(0.25, rMajor - bevelH * 0.92);
        manifold::CircularQuality q;
        q.segments = nSegs;

        auto botCone = manifold::Manifold::Cylinder(bevelH, rEnd, rMajor + 0.05, q, false)
                           .Translate(manifold::vec3(0.0, 0.0, -h * 0.5));
        auto midCyl = manifold::Manifold::Cylinder(midH + 0.04, rMajor + 0.05, rMajor + 0.05, q, true);
        auto topCone = manifold::Manifold::Cylinder(bevelH, rMajor + 0.05, rEnd, q, false)
                           .Translate(manifold::vec3(0.0, 0.0, h * 0.5 - bevelH));

        auto envelope = manifold::Manifold::BatchBoolean({botCone, midCyl, topCone}, manifold::OpType::Add);
        threadSolid = threadSolid ^ envelope;
    }

    return wrap(std::move(threadSolid));
}

EzyManifold* ezy_manifold_brim(const EzyManifold* solid,
                               double brim_width,
                               double brim_height,
                               double peel_gap,
                               bool mouse_ears_only,
                               double ear_diameter,
                               bool include_inner_holes) {
    if (!solid || solid->impl.IsEmpty()) return wrap(manifold::Manifold());

    const auto bbox = solid->impl.BoundingBox();
    // Only generate bed-adhesion brims for parts touching the Z = 0 print bed (within 0.45 mm)
    if (bbox.min.z > 0.45 || bbox.max.z < 0.1) {
        return wrap(manifold::Manifold());
    }

    const double w = std::clamp(brim_width, 1.0, 25.0);
    const double h = std::clamp(brim_height, 0.16, 1.2);
    const double gap = std::clamp(peel_gap, 0.0, 1.0);
    const double earDia = std::clamp(ear_diameter, 6.0, 32.0);

    // Slice right above Z = 0 to capture the exact bed-contact footprint (with chamfer fallback)
    const double sliceZ1 = std::max(0.05, bbox.min.z + 0.08);
    manifold::CrossSection footCS(solid->impl.Slice(sliceZ1));
    if (footCS.IsEmpty() && bbox.max.z > bbox.min.z + 0.35) {
        footCS = manifold::CrossSection(solid->impl.Slice(bbox.min.z + 0.30));
    }
    if (footCS.IsEmpty()) {
        return wrap(manifold::Manifold());
    }

    // Separate CCW outer contours (positive signed area) so outer-only brims never clog bottom holes
    auto allPolys = footCS.ToPolygons();
    manifold::Polygons outerPolys;
    for (const auto& poly : allPolys) {
        if (poly.size() < 3) continue;
        double area2 = 0.0;
        for (size_t i = 0; i < poly.size(); ++i) {
            const auto& p0 = poly[i];
            const auto& p1 = poly[(i + 1) % poly.size()];
            area2 += (p0.x * p1.y - p1.x * p0.y);
        }
        if (area2 > 1e-4) {
            outerPolys.push_back(poly);
        }
    }
    manifold::CrossSection outerOnlyCS = outerPolys.empty() ? footCS : manifold::CrossSection(outerPolys);
    manifold::CrossSection baseCS = include_inner_holes ? footCS : outerOnlyCS;

    manifold::CircularQuality q;
    q.segments = 24;

    manifold::CrossSection cutCS = (gap > 0.005)
        ? baseCS.Offset(gap, manifold::CrossSection::JoinType::Round, 2.0, q)
        : baseCS;

    manifold::CrossSection brimCS;
    if (!mouse_ears_only) {
        manifold::CrossSection expanded = baseCS.Offset(w, manifold::CrossSection::JoinType::Round, 2.0, q);
        brimCS = expanded - cutCS;
    } else {
        // Mouse Ears: place thin circular adhesion discs on sharp outer convex corners!
        std::vector<manifold::vec2> earCenters;
        const double minSpacing = earDia * 0.88;
        auto simplifiedPolys = outerOnlyCS.Simplify(0.45).ToPolygons();

        auto tryAddCorner = [&](const manifold::vec2& pt) {
            for (const auto& ex : earCenters) {
                double dx = pt.x - ex.x;
                double dy = pt.y - ex.y;
                if (dx * dx + dy * dy < minSpacing * minSpacing) return;
            }
            earCenters.push_back(pt);
        };

        for (const auto& poly : simplifiedPolys) {
            const size_t n = poly.size();
            if (n < 3) continue;
            for (size_t i = 0; i < n; ++i) {
                const auto& prev = poly[(i + n - 1) % n];
                const auto& cur = poly[i];
                const auto& next = poly[(i + 1) % n];
                manifold::vec2 e1{cur.x - prev.x, cur.y - prev.y};
                manifold::vec2 e2{next.x - cur.x, next.y - cur.y};
                const double l1 = std::hypot(e1.x, e1.y);
                const double l2 = std::hypot(e2.x, e2.y);
                if (l1 < 0.8 || l2 < 0.8) continue;
                e1.x /= l1; e1.y /= l1;
                e2.x /= l2; e2.y /= l2;
                const double cross = e1.x * e2.y - e1.y * e2.x;
                const double dot = std::clamp(e1.x * e2.x + e1.y * e2.y, -1.0, 1.0);
                // Positive cross on CCW contour = convex outer corner; turn >= 28° (dot <= 0.88)
                if (cross > 0.15 && dot <= 0.88) {
                    tryAddCorner(cur);
                }
            }
        }

        // Smooth circular/curved footprints with no sharp vertices -> place 4 cardinal perimeter ears!
        if (earCenters.empty()) {
            const double cx = (bbox.min.x + bbox.max.x) * 0.5;
            const double cy = (bbox.min.y + bbox.max.y) * 0.5;
            tryAddCorner({bbox.min.x, cy});
            tryAddCorner({bbox.max.x, cy});
            tryAddCorner({cx, bbox.min.y});
            tryAddCorner({cx, bbox.max.y});
        }

        const double earR = earDia * 0.5;
        manifold::CircularQuality qEar;
        qEar.segments = 28;
        for (const auto& pt : earCenters) {
            auto disc = manifold::CrossSection::Circle(earR, qEar).Translate(pt);
            brimCS = brimCS.IsEmpty() ? disc : (brimCS + disc);
        }
        if (!brimCS.IsEmpty()) {
            brimCS = brimCS - cutCS;
        }
    }

    if (brimCS.IsEmpty()) {
        return wrap(manifold::Manifold());
    }

    auto brimSolid = manifold::Manifold::Extrude(brimCS.ToPolygons(), h);
    return wrap(std::move(brimSolid));
}

EzyManifold* ezy_manifold_from_mesh(const float* positions, uint32_t vert_count,
                                    const uint32_t* indices, uint32_t tri_count) {
    if (!positions || !indices || vert_count == 0 || tri_count == 0) {
        return ezy_manifold_empty();
    }
    manifold::MeshGL mesh;
    mesh.numProp = 3;
    mesh.vertProperties.assign(positions, positions + static_cast<size_t>(vert_count) * 3);
    mesh.triVerts.assign(indices, indices + static_cast<size_t>(tri_count) * 3);
    mesh.Merge();
    return wrap(manifold::Manifold(mesh));
}

EzyManifold* ezy_manifold_transform(const EzyManifold* m, const double mat3x4_col_major[12]) {
    if (!m || !mat3x4_col_major) return ezy_manifold_empty();
    manifold::mat3x4 mat(
        manifold::vec3(mat3x4_col_major[0], mat3x4_col_major[1], mat3x4_col_major[2]),
        manifold::vec3(mat3x4_col_major[3], mat3x4_col_major[4], mat3x4_col_major[5]),
        manifold::vec3(mat3x4_col_major[6], mat3x4_col_major[7], mat3x4_col_major[8]),
        manifold::vec3(mat3x4_col_major[9], mat3x4_col_major[10], mat3x4_col_major[11])
    );
    return wrap(m->impl.Transform(mat));
}

EzyManifold* ezy_manifold_mirror(const EzyManifold* m, const double normal[3]) {
    if (!m || m->impl.IsEmpty() || !normal) return ezy_manifold_empty();
    manifold::vec3 n(normal[0], normal[1], normal[2]);
    return wrap(m->impl.Mirror(n));
}

EzyManifold* ezy_manifold_union(const EzyManifold* a, const EzyManifold* b) {
    if (!a && !b) return ezy_manifold_empty();
    if (!a) return ezy_manifold_clone(b);
    if (!b) return ezy_manifold_clone(a);
    return wrap(a->impl + b->impl);
}

EzyManifold* ezy_manifold_union_batch(const EzyManifold* const* items, uint32_t count) {
    if (!items || count == 0) return ezy_manifold_empty();
    std::vector<manifold::Manifold> list;
    list.reserve(count);
    for (uint32_t i = 0; i < count; ++i) {
        if (items[i] && !items[i]->impl.IsEmpty()) {
            list.push_back(items[i]->impl);
        }
    }
    if (list.empty()) return ezy_manifold_empty();
    if (list.size() == 1) return wrap(std::move(list[0]));
    return wrap(manifold::Manifold::BatchBoolean(list, manifold::OpType::Add));
}

EzyManifold* ezy_manifold_difference(const EzyManifold* a, const EzyManifold* b) {
    if (!a) return ezy_manifold_empty();
    if (!b || b->impl.IsEmpty()) return ezy_manifold_clone(a);
    return wrap(a->impl - b->impl);
}

EzyManifold* ezy_manifold_intersect(const EzyManifold* a, const EzyManifold* b) {
    if (!a || !b) return ezy_manifold_empty();
    return wrap(a->impl ^ b->impl);
}

EzyManifold* ezy_manifold_trim_by_plane(const EzyManifold* m, const double normal[3], double origin_offset) {
    if (!m || m->impl.IsEmpty() || !normal) return ezy_manifold_empty();
    manifold::vec3 n(normal[0], normal[1], normal[2]);
    return wrap(m->impl.TrimByPlane(n, origin_offset));
}

bool ezy_manifold_is_valid(const EzyManifold* m) {
    if (!m) return false;
    return m->impl.Status() == manifold::Manifold::Error::NoError && !m->impl.IsEmpty();
}

bool ezy_manifold_is_empty(const EzyManifold* m) {
    if (!m) return true;
    return m->impl.IsEmpty();
}

double ezy_manifold_volume(const EzyManifold* m) {
    if (!m || m->impl.IsEmpty()) return 0.0;
    return m->impl.Volume();
}

double ezy_manifold_surface_area(const EzyManifold* m) {
    if (!m || m->impl.IsEmpty()) return 0.0;
    return m->impl.SurfaceArea();
}

uint32_t ezy_manifold_num_tri(const EzyManifold* m) {
    if (!m) return 0;
    return static_cast<uint32_t>(m->impl.NumTri());
}

void ezy_manifold_bbox(const EzyManifold* m, double out_min[3], double out_max[3]) {
    if (!out_min || !out_max) return;
    if (!m || m->impl.IsEmpty()) {
        for (int i = 0; i < 3; ++i) {
            out_min[i] = 0.0;
            out_max[i] = 0.0;
        }
        return;
    }
    const auto b = m->impl.BoundingBox();
    out_min[0] = b.min.x;
    out_min[1] = b.min.y;
    out_min[2] = b.min.z;
    out_max[0] = b.max.x;
    out_max[1] = b.max.y;
    out_max[2] = b.max.z;
}

EzyRayHit ezy_manifold_raycast(const EzyManifold* m,
                               const double origin[3],
                               const double direction[3],
                               double max_distance) {
    EzyRayHit result{};
    result.hit = false;
    if (!m || m->impl.IsEmpty() || !origin || !direction) return result;

    const manifold::vec3 o(origin[0], origin[1], origin[2]);
    manifold::vec3 dir(direction[0], direction[1], direction[2]);
    const double len = manifold::la::length(dir);
    if (len < 1e-12) return result;
    dir /= len;

    const double maxDist = std::max(max_distance, 1.0);
    const manifold::vec3 end = o + dir * maxDist;
    const auto hits = m->impl.RayCast(o, end);
    if (hits.empty()) return result;

    // Find closest front-facing entry hit (crossing > 0, or fallback to smallest positive distance)
    const manifold::RayHit* best = nullptr;
    for (const auto& h : hits) {
        if (h.distance >= 0.0 && h.crossing > 0 && (!best || h.distance < best->distance)) {
            best = &h;
        }
    }
    if (!best) {
        for (const auto& h : hits) {
            if (h.distance >= 0.0 && (!best || h.distance < best->distance)) {
                best = &h;
            }
        }
    }
    if (!best) return result;

    manifold::vec3 normal = best->normal;
    const double nlen = manifold::la::length(normal);
    if (nlen > 1e-12) {
        normal /= nlen;
    } else {
        normal = manifold::vec3(0.0, 0.0, 1.0);
    }

    result.hit = true;
    result.distance = best->distance * maxDist;
    result.point[0] = best->position.x;
    result.point[1] = best->position.y;
    result.point[2] = best->position.z;
    result.normal[0] = normal.x;
    result.normal[1] = normal.y;
    result.normal[2] = normal.z;
    return result;
}

EzyRenderMesh ezy_manifold_extract_render_mesh(const EzyManifold* m,
                                               double sharp_angle_deg,
                                               double crease_angle_deg) {
    EzyRenderMesh out{};
    if (!m || m->impl.IsEmpty()) return out;

    // 1. Compute render mesh with crisp sharp normals & smooth curved normals
    auto withNormals = m->impl.CalculateNormals(sharp_angle_deg);
    auto gl = withNormals.GetMeshGL();
    const uint32_t vCount = gl.NumVert();
    const uint32_t tCount = gl.NumTri();
    const uint32_t stride = gl.numProp;

    if (vCount > 0 && tCount > 0 && stride >= 6) {
        out.vert_count = vCount;
        out.tri_count = tCount;
        out.positions = static_cast<float*>(std::malloc(sizeof(float) * vCount * 3));
        out.normals = static_cast<float*>(std::malloc(sizeof(float) * vCount * 3));
        out.indices = static_cast<uint32_t*>(std::malloc(sizeof(uint32_t) * tCount * 3));

        for (uint32_t i = 0; i < vCount; ++i) {
            out.positions[i * 3 + 0] = gl.vertProperties[i * stride + 0];
            out.positions[i * 3 + 1] = gl.vertProperties[i * stride + 1];
            out.positions[i * 3 + 2] = gl.vertProperties[i * stride + 2];
            out.normals[i * 3 + 0] = gl.vertProperties[i * stride + 3];
            out.normals[i * 3 + 1] = gl.vertProperties[i * stride + 4];
            out.normals[i * 3 + 2] = gl.vertProperties[i * stride + 5];
        }
        std::memcpy(out.indices, gl.triVerts.data(), sizeof(uint32_t) * tCount * 3);
    }

    // 2. Extract CAD crease edges from the unsplit geometric mesh
    auto raw = m->impl.GetMeshGL();
    const uint32_t rawT = raw.NumTri();
    const uint32_t rawStride = raw.numProp;
    if (rawT > 0 && rawStride >= 3) {
        std::vector<Vec3f> faceNormals(rawT);
        for (uint32_t t = 0; t < rawT; ++t) {
            const uint32_t i0 = raw.triVerts[t * 3 + 0];
            const uint32_t i1 = raw.triVerts[t * 3 + 1];
            const uint32_t i2 = raw.triVerts[t * 3 + 2];
            const Vec3f p0{raw.vertProperties[i0 * rawStride + 0],
                           raw.vertProperties[i0 * rawStride + 1],
                           raw.vertProperties[i0 * rawStride + 2]};
            const Vec3f p1{raw.vertProperties[i1 * rawStride + 0],
                           raw.vertProperties[i1 * rawStride + 1],
                           raw.vertProperties[i1 * rawStride + 2]};
            const Vec3f p2{raw.vertProperties[i2 * rawStride + 0],
                           raw.vertProperties[i2 * rawStride + 1],
                           raw.vertProperties[i2 * rawStride + 2]};
            faceNormals[t] = normalize3(cross3(sub3(p1, p0), sub3(p2, p0)));
        }

        const float cosThresh = static_cast<float>(std::cos(crease_angle_deg * kPi / 180.0));
        std::unordered_map<uint64_t, uint32_t> edgeFirstTri;
        edgeFirstTri.reserve(rawT * 2);
        std::vector<float> edgePts;

        for (uint32_t t = 0; t < rawT; ++t) {
            const uint32_t verts[3] = {
                raw.triVerts[t * 3 + 0],
                raw.triVerts[t * 3 + 1],
                raw.triVerts[t * 3 + 2]
            };
            for (int e = 0; e < 3; ++e) {
                const uint32_t a = verts[e];
                const uint32_t b = verts[(e + 1) % 3];
                const uint64_t key = packEdgeKey(a, b);
                auto it = edgeFirstTri.find(key);
                if (it == edgeFirstTri.end()) {
                    edgeFirstTri.emplace(key, t);
                } else {
                    const uint32_t otherT = it->second;
                    if (dot3(faceNormals[t], faceNormals[otherT]) < cosThresh) {
                        edgePts.push_back(raw.vertProperties[a * rawStride + 0]);
                        edgePts.push_back(raw.vertProperties[a * rawStride + 1]);
                        edgePts.push_back(raw.vertProperties[a * rawStride + 2]);
                        edgePts.push_back(raw.vertProperties[b * rawStride + 0]);
                        edgePts.push_back(raw.vertProperties[b * rawStride + 1]);
                        edgePts.push_back(raw.vertProperties[b * rawStride + 2]);
                    }
                }
            }
        }

        if (!edgePts.empty()) {
            out.edge_vert_count = static_cast<uint32_t>(edgePts.size() / 3);
            out.edge_positions = static_cast<float*>(std::malloc(sizeof(float) * edgePts.size()));
            std::memcpy(out.edge_positions, edgePts.data(), sizeof(float) * edgePts.size());
        }
    }

    return out;
}

void ezy_render_mesh_free(EzyRenderMesh* mesh) {
    if (!mesh) return;
    std::free(mesh->positions);
    std::free(mesh->normals);
    std::free(mesh->indices);
    std::free(mesh->edge_positions);
    *mesh = EzyRenderMesh{};
}

EzyExportMesh ezy_manifold_extract_export_mesh(const EzyManifold* m) {
    EzyExportMesh out{};
    if (!m || m->impl.IsEmpty()) return out;

    auto raw = m->impl.GetMeshGL();
    const uint32_t vCount = raw.NumVert();
    const uint32_t tCount = raw.NumTri();
    const uint32_t stride = raw.numProp;

    if (vCount == 0 || tCount == 0 || stride < 3) return out;

    out.vert_count = vCount;
    out.tri_count = tCount;
    out.positions = static_cast<float*>(std::malloc(sizeof(float) * vCount * 3));
    out.indices = static_cast<uint32_t*>(std::malloc(sizeof(uint32_t) * tCount * 3));

    for (uint32_t i = 0; i < vCount; ++i) {
        out.positions[i * 3 + 0] = raw.vertProperties[i * stride + 0];
        out.positions[i * 3 + 1] = raw.vertProperties[i * stride + 1];
        out.positions[i * 3 + 2] = raw.vertProperties[i * stride + 2];
    }
    std::memcpy(out.indices, raw.triVerts.data(), sizeof(uint32_t) * tCount * 3);
    return out;
}

void ezy_export_mesh_free(EzyExportMesh* mesh) {
    if (!mesh) return;
    std::free(mesh->positions);
    std::free(mesh->indices);
    *mesh = EzyExportMesh{};
}

}  // extern "C"
