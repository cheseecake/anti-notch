#pragma once

// Scale the XS Max's physical cutout with the active logical display width.
static inline double notchShift(double width, double height) {
    if (width <= 0 || height <= width) return 0;
    return __builtin_ceil(34.0 * width / 414.0);
}

static inline double contentTop(double top, double shift) {
    if (shift <= 0 || top < 44) return top;
    double target = 59 + shift;
    return top < target ? target : top;
}

static inline double statusCorrection(double center, double shift) {
    if (shift <= 0 || center < 0 || center > 42) return 0;
    return shift + 29.5 - center;
}
