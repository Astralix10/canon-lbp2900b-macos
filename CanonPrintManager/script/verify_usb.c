// Offline USB matching tests. These are synthetic inputs, never printer traffic.
#include "../Sources/PrinterBridge/Queue.c"
#include <assert.h>
#include <stdio.h>
int main(void) {
    assert(reason_mask("media-jam-error")==2);
    assert(reason_mask("cover-open")==4);
    assert(reason_mask("door-open-warning")==4);
    assert(reason_mask("media-empty-warning")==1);
    assert(reason_mask("marker-supply-empty")==8);
    assert(reason_mask("offline-report")==32);
    assert(reason_mask("toner-low-warning")==16);
    assert(reason_mask("none")==0);
    USBTarget t;
    const char *generic="Canon CAPT USB Device";
    assert(!parse_target("usb://Canon/LBP29000?serial=DEMO",&t));
    assert(!parse_target("usb://Canon/LBP3000?serial=DEMO",&t));
    assert(!parse_target("usb://Canon/LBP2900?serial=",&t));
    assert(!parse_target("usb://Canon/LBP2900?serial=A&serial=B",&t));
    assert(!parse_target("ipp://Canon/LBP2900",&t));
    assert(parse_target("usb://Canon/LBP2900?serial=00123&interface=1",&t));
    assert(usb_result(&t)==0);
    consider_device(&t,0x1234,0x2676,generic,"LBP2900","00123");
    consider_device(&t,0x04a9,0x1234,generic,generic,"00123");
    consider_device(&t,0x04a9,0x1234,"LBP29000","LBP3000","00123");
    assert(usb_result(&t)==0);
    consider_device(&t,0x04a9,0x2676,generic,generic,"123");
    consider_device(&t,0x04a9,0x2676,generic,generic,NULL);
    assert(usb_result(&t)==2);
    consider_device(&t,0x04a9,0x2676,generic,generic,"00123");
    assert(usb_result(&t)==1);
    assert(parse_target("usb://Canon/LBP2900B?interface=1&serial=ABC",&t));
    consider_device(&t,0x04a9,0,"Canon LBP 2900B",NULL,"ABC");
    assert(usb_result(&t)==1);
    assert(parse_target("usb://canon/LBP2900",&t));
    consider_device(&t,0x04a9,0,NULL,"LBP2900",NULL);
    assert(usb_result(&t)==1);
    consider_device(&t,0x04a9,0x2676,generic,generic,"OTHER");
    assert(usb_result(&t)==3);
    puts("PASS Canon USB identity, serial, missing/ambiguous devices and unrelated CAPT printers");
}
