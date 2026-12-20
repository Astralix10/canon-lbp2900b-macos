#include "PrinterBridge.h"
#include <cups/cups.h>
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>
#include <stdlib.h>
#include <limits.h>
#include <unistd.h>

#define DEST "LBP2900B_USB"
#define PATH "/printers/" DEST
#define URI "ipp://localhost" PATH

static int usb(void) {
    io_iterator_t iter;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iter) != KERN_SUCCESS)
        return -1;
    io_service_t dev;
    int online = 0;
    while ((dev = IOIteratorNext(iter))) {
        io_name_t name = {0};
        IORegistryEntryGetName(dev, name);
        CFTypeRef product = IORegistryEntryCreateCFProperty(dev, CFSTR("USB Product Name"), kCFAllocatorDefault, 0);
        CFTypeRef vendor = IORegistryEntryCreateCFProperty(dev, CFSTR("idVendor"), kCFAllocatorDefault, 0);
        int vid=0;
        if (vendor && CFGetTypeID(vendor)==CFNumberGetTypeID()) CFNumberGetValue(vendor, kCFNumberIntType, &vid);
        if (vid==0x04a9 && (strcasestr(name,"LBP2900") || (product && CFGetTypeID(product)==CFStringGetTypeID() &&
            CFStringFind(product, CFSTR("LBP2900"), kCFCompareCaseInsensitive).location != kCFNotFound))) online=1;
        if (vendor) CFRelease(vendor);
        if (product) CFRelease(product);
        IOObjectRelease(dev);
    }
    IOObjectRelease(iter);
    return online;
}

static http_t *local(void) {
    http_t *h=httpConnect2("/private/var/run/cupsd", ippPort(), NULL, AF_UNSPEC, HTTP_ENCRYPTION_NEVER, 1, 2000, NULL);
    if (h) httpSetTimeout(h, 8, NULL, NULL);
    return h;
}

static ipp_t *request(ipp_op_t op) {
    ipp_t *req = ippNewRequest(op);
    ippAddString(req, IPP_TAG_OPERATION, IPP_TAG_URI, "printer-uri", NULL, URI);
    ippAddString(req, IPP_TAG_OPERATION, IPP_TAG_NAME,"requesting-user-name",NULL,cupsUser());
    return req;
}
static int success(ipp_t *r) {
    return r && ippGetStatusCode(r) < IPP_STATUS_ERROR_BAD_REQUEST;
}
static const char *str(ipp_t *r, const char *name) {
    const char *v = ippGetString(ippFindAttribute(r,name,IPP_TAG_ZERO),0,NULL);
    return v ? v : "";
}
static int read_printer(http_t *h,CPMStatus *s) {
    const char *attrs[]={"printer-state","printer-is-accepting-jobs","printer-make-and-model","device-uri"};
    ipp_t *req=request(IPP_OP_GET_PRINTER_ATTRIBUTES);
    ippAddStrings(req,IPP_TAG_OPERATION,IPP_TAG_KEYWORD,"requested-attributes",4,NULL,attrs);
    ipp_t *r=cupsDoRequest(h,req,PATH);
    int ok=success(r);
    if(ok) {
        s->state=ippGetInteger(ippFindAttribute(r,"printer-state",IPP_TAG_ENUM),0);
        s->accepting=ippGetBoolean(ippFindAttribute(r,"printer-is-accepting-jobs",IPP_TAG_BOOLEAN),0);
        const char *model=str(r,"printer-make-and-model");
        const char *device=str(r,"device-uri");
        s->matches=strstr(model,"LBP2900B USB") && strstr(model,"1.0.2") && !strncasecmp(device,"usb://Canon/LBP2900",strlen("usb://Canon/LBP2900"));
    }
    if(r) ippDelete(r);
    return ok;
}

// Only metadata for the current user's local queue. No names, paths or document data.
int cpm_history(CPMStatus *s, void *context, CPMAdd add) {
    *s=(CPMStatus){0};
    s->usb=usb();
    http_t *h=local();
    if(!h) return -1;
    if(!read_printer(h,s)) { httpClose(h); return -2; }
    const char *attrs[]={"job-id","job-state","job-media-sheets-completed","job-impressions-completed",
                         "time-at-creation","time-at-completed","captTonerSave"};
    int start=1;
    for (int batch=0;batch<100;batch++) {
        ipp_t *req=request(IPP_OP_GET_JOBS);
        ippAddString(req,IPP_TAG_OPERATION,IPP_TAG_KEYWORD,"which-jobs",NULL,"all");
        ippAddBoolean(req,IPP_TAG_OPERATION,"my-jobs",1);
        ippAddInteger(req,IPP_TAG_OPERATION,IPP_TAG_INTEGER,"first-job-id",start);
        ippAddInteger(req,IPP_TAG_OPERATION,IPP_TAG_INTEGER,"limit",500);
        ippAddStrings(req,IPP_TAG_OPERATION,IPP_TAG_KEYWORD,"requested-attributes",7,NULL,attrs);
        ipp_t *r=cupsDoRequest(h,req,PATH);
        if(!success(r)) { if(r) ippDelete(r); httpClose(h); return -3; }
        CPMJob j={0};
        int total=0,max=0;
        for(ipp_attribute_t *a=ippFirstAttribute(r);;a=ippNextAttribute(r)) {
            const char *name=a ? ippGetName(a) : NULL;
            if(!name || ippGetGroupTag(a)!=IPP_TAG_JOB) {
                if(j.id>0) {
                    if(j.id>max) max=j.id;
                    add(context,j); total++;
                    j=(CPMJob){0};
                }
                if (!a) break;
                continue;
            }
            int value=ippGetInteger(a,0);
            if(!strcmp(name,"job-id")) j.id=value;
            else if(!strcmp(name,"job-state")) j.state=value;
            else if(!strcmp(name,"job-media-sheets-completed")) j.sheets=value;
            else if(!strcmp(name,"job-impressions-completed")) j.impressions=value;
            else if(!strcmp(name,"time-at-creation")) j.created=value;
            else if(!strcmp(name,"time-at-completed")) j.completed=value;
            else if(!strcasecmp(name,"captTonerSave")) {
                const char *v=ippGetString(a,0,NULL);
                j.eco=ippGetBoolean(a,0) || (v && !strcasecmp(v,"True"));
            }
        }
        ippDelete(r);
        if(total<500 || max<start || max==INT_MAX) break;
        start=max+1;
    }
    httpClose(h);
    return 0;
}

// Also used by the local serialization test. This function never connects.
static ipp_t *make_print_job(int copies,int eco,const char *media) {
    ipp_t *req=request(IPP_OP_PRINT_JOB);
    ippAddString(req,IPP_TAG_OPERATION,IPP_TAG_NAME,"job-name",NULL,"Canon Print Manager");
    ippAddString(req,IPP_TAG_OPERATION,IPP_TAG_MIMETYPE,"document-format",NULL,"application/pdf");
    ippAddInteger(req,IPP_TAG_JOB,IPP_TAG_INTEGER,"copies",copies);
    ippAddString(req,IPP_TAG_JOB,IPP_TAG_KEYWORD,"media",NULL,"A4");
    ippAddString(req,IPP_TAG_JOB,IPP_TAG_KEYWORD,"MediaType",NULL,media);
    ippAddString(req,IPP_TAG_JOB,IPP_TAG_KEYWORD,"captTonerSave",NULL,eco?"True":"False");
    return req;
}

// A single, explicitly confirmed, in-memory IPP Print-Job. No retry on an uncertain reply.
int cpm_submit(const uint8_t *pdf, size_t count, int copies, int eco, const char *media) {
    if(!pdf || count<5 || memcmp(pdf,"%PDF-",5) || copies<1 || copies>99 ||
      (strcmp(media,"Plain") && strcmp(media,"Heavy") && strcmp(media,"PlainL") && strcmp(media,"HeavyH"))) return -1;
    http_t *h=local();
    if(!h) return -1;
    CPMStatus s={0};
    if(!read_printer(h,&s) || !s.matches || s.state==5 || !s.accepting || usb()!=1) { httpClose(h); return -2; }
    ipp_t *req=make_print_job(copies,eco,media);
    int id=-3;
    http_status_t state=cupsSendRequest(h,req,PATH,ippLength(req)+count);
    if(state==HTTP_STATUS_CONTINUE) state=cupsWriteRequestData(h,(const char*)pdf,count);
    if(state==HTTP_STATUS_CONTINUE || state==HTTP_STATUS_OK) {
        ipp_t *r=cupsGetResponse(h,PATH);
        if(success(r)) id=ippGetInteger(ippFindAttribute(r,"job-id",IPP_TAG_INTEGER),0);
        if(r) ippDelete(r);
    }
    ippDelete(req);
    httpClose(h);
    return id;
}
