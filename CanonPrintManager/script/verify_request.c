// Build and inspect the exact IPP envelope in memory without sending it.
#include "../Sources/PrinterBridge/Queue.c"
#include <assert.h>
#include <stdio.h>
int main(void) {
    for (int eco=0;eco<2;eco++) {
        ipp_t *r=make_print_job(3,eco,eco?"Heavy":"Plain");
        assert(r && ippGetOperation(r)==IPP_OP_PRINT_JOB);
        assert(!strcmp(str(r,"printer-uri"),"ipp://localhost/printers/LBP2900B_USB"));
        assert(!strcmp(str(r,"document-format"),"application/pdf"));
        assert(ippGetInteger(ippFindAttribute(r,"copies",IPP_TAG_INTEGER),0)==3);
        assert(!strcmp(str(r,"media"),"A4"));
        assert(!strcmp(str(r,"MediaType"),eco?"Heavy":"Plain"));
        assert(!strcmp(str(r,"captTonerSave"),eco?"True":"False"));
        assert(!strcmp(str(r,"captManualDuplex"),"False"));
        assert(ippValidateAttributes(r));
        ippDelete(r);
    }
    puts("PASS IPP settings for normal and economy print, three copies, A4, correct local URI");
}
