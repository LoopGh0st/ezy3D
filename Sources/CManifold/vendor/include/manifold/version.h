#pragma once

#define MANIFOLD_VERSION_MAJOR 4
#define MANIFOLD_VERSION_MINOR 0
#define MANIFOLD_VERSION_PATCH 0
#define MANIFOLD_VERSION_STRING "4.0.0-alpha.0"

#define MANIFOLD_VERSION_NUMBER(v_major, v_minor, v_patch) \
  (((v_major) * 1000000) + ((v_minor) * 1000) + (v_patch))

#define MANIFOLD_VERSION MANIFOLD_VERSION_NUMBER(MANIFOLD_VERSION_MAJOR, \
                                                 MANIFOLD_VERSION_MINOR, \
                                                 MANIFOLD_VERSION_PATCH)
