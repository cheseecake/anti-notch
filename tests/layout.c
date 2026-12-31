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
}
