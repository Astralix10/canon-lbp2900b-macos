/* SPDX-License-Identifier: GPL-3.0-or-later */
#include "../src/meter.h"
#include <assert.h>
#include <pwd.h>
#include <stdlib.h>
#include <unistd.h>

int main(void) {
    const uint8_t known[] = {0, 0x80, 0xff, 0x55, 0};
    assert(black_dots(known,sizeof(known)) == 13);
    setenv("PRINTER","LBP2900B_USB",1);
    meter_begin("1029",getpwuid(getuid())->pw_name);
    meter_add(13,40,1);
    meter_add(0,40,1);
    meter_finish();
    return 0;
}
