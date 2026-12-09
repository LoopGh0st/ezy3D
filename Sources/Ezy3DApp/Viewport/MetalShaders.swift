import Foundation

enum MetalShaderSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct FrameUniforms {
        float4x4 viewProjection;
        float4 cameraPosAndDark; // xyz = cameraPos, w = isDarkMode
        float4 bedSizeAndViewport; // xy = bedSize, zw = drawableSize in pixels
        float4 overhangParams; // x = enabled(0/1), y = sin(critAngle), z = sin(warnAngle), w = 0
        float4 sectionPlane; // xyz = outward clip normal (length > 0.5 when active), w = plane offset
    };

    struct ObjectUniforms {
        float4 baseColor;
        float selected;
        float hovered;
        float depthBias;
        float _pad;
        float4x4 modelMatrix;
    };

    struct SolidVertexIn {
        float3 position [[attribute(0)]];
        float3 normal   [[attribute(1)]];
    };

    struct SolidVertexOut {
        float4 position [[position]];
        float3 worldPos;
        float3 worldNormal;
    };

    // MARK: - 1. Matte Studio CAD Solid Shader

    vertex SolidVertexOut solidVertex(
        SolidVertexIn in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]]
    ) {
        SolidVertexOut out;
        float4 wp = obj.modelMatrix * float4(in.position, 1.0);
        float3x3 rotMat = float3x3(obj.modelMatrix[0].xyz, obj.modelMatrix[1].xyz, obj.modelMatrix[2].xyz);
        out.worldPos = wp.xyz;
        out.worldNormal = normalize(rotMat * in.normal);
        out.position = frame.viewProjection * wp;
        return out;
    }

    fragment float4 solidFragment(
        SolidVertexOut in [[stage_in]],
        bool isFrontFacing [[front_facing]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]]
    ) {
        // Non-destructive X-Ray Cross-Section clipping plane
        if (length(frame.sectionPlane.xyz) > 0.5) {
            float clipSide = dot(in.worldPos, frame.sectionPlane.xyz) - frame.sectionPlane.w;
            if (clipSide > 0.0) {
                discard_fragment();
            }
        }

        float3 N = normalize(in.worldNormal);
        float3 V = normalize(frame.cameraPosAndDark.xyz - in.worldPos);

        // Distinct hatched cross-section shading on interior walls revealed by the cutaway plane!
        if (!isFrontFacing) {
            float3 innerN = -N;
            float3 keyDir = normalize(float3(0.45, -0.55, 0.85));
            float diff = 0.45 + 0.55 * max(dot(innerN, keyDir), 0.0);
            float stripe = 0.88 + 0.12 * sin((in.worldPos.x + in.worldPos.y + in.worldPos.z) * 3.4);
            float3 cutColor = mix(obj.baseColor.rgb, float3(0.95, 0.45, 0.24), 0.58) * diff * stripe;
            return float4(cutColor, obj.baseColor.a);
        }

        // Clean 3-point studio CAD lighting (Z-up)
        float3 keyDir  = normalize(float3(0.45, -0.55, 0.85));
        float3 fillDir = normalize(float3(-0.75, 0.35, 0.45));
        float3 rimDir  = normalize(float3(-0.20, 0.85, 0.35));

        float keyDiff  = max(dot(N, keyDir), 0.0);
        float fillDiff = max(dot(N, fillDir), 0.0);
        float rimDiff  = max(dot(N, rimDir), 0.0);

        // Subtle hemisphere sky/ground ambient (gives immediate spatial readability)
        float hemi = N.z * 0.5 + 0.5;
        float3 skyAmbient    = frame.cameraPosAndDark.w > 0.5 ? float3(0.32, 0.35, 0.40) : float3(0.44, 0.46, 0.50);
        float3 groundAmbient = frame.cameraPosAndDark.w > 0.5 ? float3(0.14, 0.15, 0.18) : float3(0.24, 0.25, 0.28);
        float3 ambient = mix(groundAmbient, skyAmbient, hemi);

        // Soft matte Blinn-Phong specular highlight (helps read curved hole walls!)
        float3 H = normalize(keyDir + V);
        float spec = pow(max(dot(N, H), 0.0), 36.0) * 0.16;

        // Subtle fresnel rim
        float fresnel = pow(1.0 - max(dot(N, V), 0.0), 3.0);

        float3 base = obj.baseColor.rgb;
        // Soft underside inspection fill ONLY when camera orbits below Z = 0 so bottom details read crisply through glass bed
        float underCam = smoothstep(0.0, -12.0, frame.cameraPosAndDark.z);
        float underFill = underCam * max(dot(N, V), 0.0) * 0.48;
        float3 lit = base * (ambient + keyDiff * 0.62 + fillDiff * 0.22 + rimDiff * 0.12 + underFill) + float3(spec);

        // Gentle grounding shadow near print bed Z=0 on bottom-facing bevels
        float bedProximity = smoothstep(0.0, 2.5, in.worldPos.z);
        lit *= mix(0.92, 1.0, bedProximity);

        // Selection & hover feedback
        if (obj.selected > 0.5) {
            float3 accent = float3(0.16, 0.52, 1.0);
            lit = mix(lit, lit * 1.06 + accent * 0.12, 0.55);
            lit += accent * fresnel * 0.24;
        } else if (obj.hovered > 0.5) {
            lit = mix(lit, lit + float3(0.06), 0.5);
        }

        // Live 3D-Printing Overhang / Printability Heatmap
        if (frame.overhangParams.x > 0.5) {
            float critSin = frame.overhangParams.y;
            float warnSin = frame.overhangParams.z;
            float downness = -N.z;
            if (in.worldPos.z > 0.20 && downness > warnSin) {
                if (downness >= critSin) {
                    float stripe = 0.86 + 0.14 * sin((in.worldPos.x + in.worldPos.y + in.worldPos.z) * 4.2);
                    float severity = clamp((downness - critSin) / max(1.0 - critSin, 0.05), 0.0, 1.0);
                    float3 redCol = mix(float3(0.98, 0.30, 0.16), float3(0.94, 0.08, 0.14), severity) * stripe;
                    lit = mix(lit, redCol, 0.84);
                } else {
                    float t = (downness - warnSin) / max(critSin - warnSin, 0.01);
                    lit = mix(lit, float3(0.98, 0.72, 0.14), t * 0.46);
                }
            } else if (in.worldPos.z <= 0.20 && downness > 0.85) {
                // Crisp bed-contact confirmation tint on Z = 0 faces
                lit = mix(lit, float3(0.16, 0.80, 0.46), 0.28);
            }
        }

        return float4(lit, obj.baseColor.a);
    }

    // MARK: - 2. Translucent X-Ray Hole / Cutter Ghost Shader

    fragment float4 ghostFragment(
        SolidVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]]
    ) {
        float3 N = normalize(in.worldNormal);
        float3 V = normalize(frame.cameraPosAndDark.xyz - in.worldPos);
        float facing = abs(dot(N, V));
        float rim = pow(1.0 - facing, 1.7);
        float alpha = clamp(obj.baseColor.a * (0.45 + rim * 0.85), 0.12, 0.88);
        float3 color = obj.baseColor.rgb * (0.85 + 0.25 * facing) + float3(0.12) * rim;
        return float4(color, alpha);
    }

    // MARK: - 3. Crisp CAD Crease & Overlay Line Shader

    struct LineVertexOut {
        float4 position [[position]];
        float4 worldPosAndClip; // xyz = worldPos, w = 1 if subject to sectionPlane clipping
    };

    vertex LineVertexOut lineVertex(
        constant float3* positions [[buffer(0)]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]],
        uint vid [[vertex_id]]
    ) {
        LineVertexOut out;
        float3 wp = (obj.modelMatrix * float4(positions[vid], 1.0)).xyz;
        float4 clip = frame.viewProjection * float4(wp, 1.0);
        // Tiny depth nudge toward camera prevents z-fighting on planar faces
        clip.z -= obj.depthBias * clip.w;
        out.position = clip;
        out.worldPosAndClip = float4(wp, 1.0);
        return out;
    }

    fragment float4 lineFragment(
        LineVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]]
    ) {
        if (in.worldPosAndClip.w > 0.5 && length(frame.sectionPlane.xyz) > 0.5) {
            float clipSide = dot(in.worldPosAndClip.xyz, frame.sectionPlane.xyz) - frame.sectionPlane.w;
            if (clipSide > 0.0) {
                discard_fragment();
            }
        }
        return obj.baseColor;
    }

    // MARK: - 3b. Bold Screen-Space Ribbon Line Shader (Crisp on Retina displays)

    struct ThickLineVertexIn {
        float4 posA;       // xyz = segment start
        float4 posB;       // xyz = segment end
        float4 cornerData; // x = 0(A) or 1(B), y = -1 or +1 perp offset, z = halfWidthPx
    };

    vertex LineVertexOut thickLineVertex(
        constant ThickLineVertexIn* verts [[buffer(0)]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ObjectUniforms& obj [[buffer(2)]],
        uint vid [[vertex_id]]
    ) {
        ThickLineVertexIn v = verts[vid];
        float4 clipA = frame.viewProjection * float4(v.posA.xyz, 1.0);
        float4 clipB = frame.viewProjection * float4(v.posB.xyz, 1.0);

        float2 viewport = max(frame.bedSizeAndViewport.zw, float2(100.0, 100.0));
        float2 ndcA = clipA.xy / max(abs(clipA.w), 1e-4);
        float2 ndcB = clipB.xy / max(abs(clipB.w), 1e-4);

        float2 dirPx = (ndcB - ndcA) * viewport * 0.5;
        float lenPx = length(dirPx);
        float2 perpPx = lenPx > 1e-4 ? float2(-dirPx.y, dirPx.x) / lenPx : float2(0.0, 1.0);

        float4 clip = mix(clipA, clipB, v.cornerData.x);
        float2 offsetNDC = perpPx * (v.cornerData.z * 2.0 / viewport) * v.cornerData.y;
        clip.xy += offsetNDC * clip.w;
        clip.z -= obj.depthBias * clip.w;

        LineVertexOut out;
        out.position = clip;
        out.worldPosAndClip = float4(0.0);
        return out;
    }

    // MARK: - 4. Procedural Millimeter Print Bed Grid Shader (Z = 0, Multi-Plate Side-by-Side)

    struct GridPlateUniforms {
        float4 offsetAndActive; // xy = world plate center, z = isActive (0/1), w = bedCount
    };

    struct GridVertexOut {
        float4 position [[position]];
        float2 localXY;
    };

    vertex GridVertexOut gridVertex(
        constant float2* corners [[buffer(0)]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant GridPlateUniforms& plate [[buffer(2)]],
        uint vid [[vertex_id]]
    ) {
        GridVertexOut out;
        float2 localXY = corners[vid] * (frame.bedSizeAndViewport.xy * 0.5);
        float2 worldXY = localXY + plate.offsetAndActive.xy;
        out.localXY = localXY;
        out.position = frame.viewProjection * float4(worldXY.x, worldXY.y, -0.02, 1.0);
        return out;
    }

    float gridLineFactor(float2 coord, float spacing, float lineThicknessPx) {
        float2 scaled = coord / spacing;
        float2 grid = abs(fract(scaled - 0.5) - 0.5) / max(fwidth(scaled), float2(1e-5));
        float line = min(grid.x, grid.y);
        return 1.0 - min(line / lineThicknessPx, 1.0);
    }

    fragment float4 gridFragment(
        GridVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant GridPlateUniforms& plate [[buffer(2)]]
    ) {
        bool dark = frame.cameraPosAndDark.w > 0.5;
        bool multiBed = plate.offsetAndActive.w > 1.5;
        bool isActive = plate.offsetAndActive.z > 0.5;
        float2 xy = in.localXY;
        float2 halfBed = frame.bedSizeAndViewport.xy * 0.5;

        // Subtle bed surface base color (slightly brighter on active plate in multi-bed mode)
        float3 bedBase = dark
            ? (multiBed && !isActive ? float3(0.118, 0.128, 0.152) : float3(0.135, 0.148, 0.175))
            : (multiBed && !isActive ? float3(0.942, 0.946, 0.958) : float3(0.965, 0.968, 0.978));

        // Anti-aliased 1mm, 10mm, and 50mm millimeter grids
        float fine1 = gridLineFactor(xy, 1.0, 0.85);
        float major10 = gridLineFactor(xy, 10.0, 1.05);
        float super50 = gridLineFactor(xy, 50.0, 1.35);

        // Fade out 1mm sub-grid smoothly when zoomed far out so there's zero moire
        float pxPerMM = 1.0 / max(length(fwidth(xy)), 1e-4);
        float fineFade = smoothstep(2.2, 6.0, pxPerMM);

        float3 fineColor   = dark ? float3(0.18, 0.20, 0.24) : float3(0.90, 0.91, 0.93);
        float3 majorColor  = dark ? float3(0.24, 0.27, 0.32) : float3(0.81, 0.83, 0.87);
        float3 superColor  = dark ? float3(0.32, 0.36, 0.43) : float3(0.71, 0.74, 0.80);

        float3 color = bedBase;
        color = mix(color, fineColor,  fine1 * fineFade * 0.55);
        color = mix(color, majorColor, major10 * 0.75);
        color = mix(color, superColor, super50 * 0.85);

        // Center X (coral-red) and Y (soft-green) origin axes
        float2 deriv = max(fwidth(xy), float2(1e-4));
        float xAxis = 1.0 - min(abs(xy.y) / (deriv.y * 1.45), 1.0);
        float yAxis = 1.0 - min(abs(xy.x) / (deriv.x * 1.45), 1.0);
        float3 xAxisColor = dark ? float3(0.82, 0.34, 0.34) : float3(0.84, 0.30, 0.28);
        float3 yAxisColor = dark ? float3(0.32, 0.72, 0.48) : float3(0.24, 0.66, 0.42);
        color = mix(color, xAxisColor, xAxis * (multiBed && !isActive ? 0.40 : 0.65));
        color = mix(color, yAxisColor, yAxis * (multiBed && !isActive ? 0.40 : 0.65));

        // Crisp outer print bed border frame (Apple-blue highlight on active bed in multi-bed mode)
        float2 edgeDist = halfBed - abs(xy);
        float borderPx = (multiBed && isActive) ? 2.6 : 1.8;
        float borderX = 1.0 - min(edgeDist.x / (deriv.x * borderPx), 1.0);
        float borderY = 1.0 - min(edgeDist.y / (deriv.y * borderPx), 1.0);
        float border = max(borderX, borderY);
        float3 borderColor = (multiBed && isActive)
            ? float3(0.18, 0.56, 1.0)
            : (dark ? float3(0.42, 0.47, 0.56) : float3(0.55, 0.60, 0.68));
        color = mix(color, borderColor, border * (multiBed && isActive ? 0.96 : 0.90));

        // When orbiting underneath the bed (cameraPos.z < 0), smoothly fade the solid surface to clear glass
        // while keeping faint blueprint grid lines & border visible so you can inspect the underside cleanly!
        float underFactor = smoothstep(0.0, -12.0, frame.cameraPosAndDark.z);
        float lineStrength = max(
            max(major10 * 0.55, super50 * 0.85),
            max(max(xAxis, yAxis) * 0.85, border)
        );
        float underAlpha = mix(0.055, 0.34, clamp(lineStrength, 0.0, 1.0));
        float finalAlpha = mix(0.96, underAlpha, underFactor);

        return float4(color, finalAlpha);
    }
    """
}
