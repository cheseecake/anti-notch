#include <assert.h>
#include "../Layout.h"

int main(void) {
    double shift = notchShift(414, 896);
    assert(shift >= 32 && shift <= 36);
    assert(notchShift(393, 852) >= 31);
    assert(notchShift(896, 414) == 0);
    assert(notchShift(0, 0) == 0);
    assert(contentTop(59, shift) == 59 + shift);
    assert(contentTop(44, shift) == 59 + shift);
    assert(contentTop(0, shift) == 0);
    assert(contentTop(100, shift) == 100);
    assert(contentTop(44, 0) == 44);
    assert(contentTop(contentTop(59, shift), shift) == 59 + shift);

    // 924 px capture on a 414 pt screen: Island center y=142, lock carrier y=51.
    double scale = 924.0 / 414;
    double lockCenter = 51 / scale;
    double aligned = lockCenter + statusCorrection(lockCenter, shift);
    assert(aligned * scale >= 140 && aligned * scale <= 144);
    assert(statusCorrection(aligned, shift) == 0);
    assert(statusCorrection(29.5, shift) == shift);
    assert(statusCorrection(23, 0) == 0);
    assert(statusCorrection(120, shift) == 0);
    assert(contentTop(66, shift) > aligned + 20);
    assert(contentTop(66, 0) == 66);
    assert(contentTop(110, shift) == 110);
}
