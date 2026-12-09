// CZlib exposes the macOS SDK's zlib (libz) to Swift.
//
// zlib's deflateInit2 and inflateInit2 are function-like C macros that add
// ZLIB_VERSION and sizeof(z_stream) before calling deflateInit2_ and
// inflateInit2_. Swift cannot call such macros, so the inline functions below
// wrap them with the same parameters.
//
// OpenDisplay devices inflate with a 512-byte window, so frames sent to them
// must be deflated with windowBits 9.

#ifndef CZLIB_SHIM_H
#define CZLIB_SHIM_H

#include <zlib.h>

static inline int czlib_deflateInit2(z_streamp strm, int level, int method,
                                     int windowBits, int memLevel,
                                     int strategy) {
    return deflateInit2(strm, level, method, windowBits, memLevel, strategy);
}

static inline int czlib_inflateInit2(z_streamp strm, int windowBits) {
    return inflateInit2(strm, windowBits);
}

#endif
