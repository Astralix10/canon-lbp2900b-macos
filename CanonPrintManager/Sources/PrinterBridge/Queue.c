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

// Some LBP2900B units call themselves "Canon CAPT USB Device" in both
// registry strings. The USB vendor/product pair identifies this model.
// The serial stays in process and is never written to the journal.
enum { CANON_VID=0x04a9, LBP2900_PID=0x2676 };

static int registry_number(io_service_t dev, CFStringRef key) {
    CFTypeRef value=IORegistryEntryCreateCFProperty(dev,key,kCFAllocatorDefault,0);
    int number=0;
    if (value) {
        if (CFGetTypeID(value)==CFNumberGetTypeID())
            CFNumberGetValue(value,kCFNumberIntType,&number);
        CFRelease(value);
    }
    return number;
}

static void registry_text(io_service_t dev, CFStringRef key, char *out, size_t size) {
    CFTypeRef value=IORegistryEntryCreateCFProperty(dev,key,kCFAllocatorDefault,0);
    if (!value || CFGetTypeID(value)!=CFStringGetTypeID() ||
        !CFStringGetCString(value,out,size,kCFStringEncodingUTF8)) out[0]=0;
    if (value) CFRelease(value);
}

static int model_name(const char *text) {
    if (!text) return 0;
    if (!strncasecmp(text,"Canon ",6)) text+=6;
    if (!strncasecmp(text,"LBP ",4)) text+=4;
    else if (!strncasecmp(text,"LBP",3)) text+=3;
    else return 0;
    return !strcasecmp(text,"2900") || !strcasecmp(text,"2900B");
}

static int is_lbp2900(int vid,int pid,const char *name,const char *product) {
    return vid==CANON_VID &&
        (pid==LBP2900_PID || model_name(name) || model_name(product));
}

typedef struct {
    char serial[256];
    int candidates, matches;
} USBTarget;

// Parse only the two local USB forms used by the installer. Preserve leading
// zeroes, reject empty and duplicate serial fields and match the whole model.
static int parse_target(const char *uri, USBTarget *t) {
    const char prefix[]="usb://Canon/";
    *t=(USBTarget){0};
    if (!uri || strncasecmp(uri,prefix,sizeof(prefix)-1)) return 0;
    const char *path=uri+sizeof(prefix)-1;
    size_t model=strcspn(path,"?");
    if (!((model==7 && !strncasecmp(path,"LBP2900",7)) ||
          (model==8 && !strncasecmp(path,"LBP2900B",8)))) return 0;
    const char *part=path+model;
    while (*part) {
        ++part;
        size_t length=strcspn(part,"&");
        if (!strncasecmp(part,"serial=",7)) {
            if (t->serial[0] || length<=7 || length-7>=sizeof(t->serial)) return 0;
            memcpy(t->serial,part+7,length-7);
            t->serial[length-7]=0;
            if (strspn(t->serial,"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz._-")!=length-7)
                return 0;
        }
        part+=length;
    }
    return 1;
}

static void consider_device(USBTarget *t,int vid,int pid,const char *name,
                            const char *product,const char *serial) {
    if (!is_lbp2900(vid,pid,name,product)) return;
    t->candidates++;
    if (!t->serial[0] || (serial && !strcmp(t->serial,serial))) t->matches++;
}

static int usb_result(const USBTarget *t) {
    if (t->matches==1) return 1;
    if (t->matches>1) return 3;
    return t->candidates ? 2 : 0;
}

static int usb(USBTarget *t) {
    io_iterator_t iter;
    CFMutableDictionaryRef match=IOServiceMatching("IOUSBHostDevice");
    if (!match || IOServiceGetMatchingServices(kIOMainPortDefault,match,&iter)!=KERN_SUCCESS)
        return -1;
    if (iter == IO_OBJECT_NULL) return 0;
    io_service_t dev;
    while ((dev=IOIteratorNext(iter))) {
        int vid=registry_number(dev,CFSTR("idVendor"));
        if (vid==CANON_VID) {
            io_name_t name={0};
            char product[256], serial[256];
            IORegistryEntryGetName(dev,name);
            int pid=registry_number(dev,CFSTR("idProduct"));
            registry_text(dev,CFSTR("USB Product Name"),product,sizeof(product));
            if (is_lbp2900(vid,pid,name,product)) {
                registry_text(dev,CFSTR("USB Serial Number"),serial,sizeof(serial));
                consider_device(t,vid,pid,name,product,serial);
            }
        }
        IOObjectRelease(dev);
    }
    int result=IOIteratorIsValid(iter) ? usb_result(t) : -1;
    IOObjectRelease(iter);
    return result;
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
// Only standardized IPP reasons actually provided by this queue.
static int reason_mask(const char *v) {
    if (!v) return 0;
    if (strstr(v,"media-empty") || strstr(v,"media-needed")) return 1;
    if (strstr(v,"media-jam")) return 2;
    if (strstr(v,"cover-open") || strstr(v,"door-open") || strstr(v,"interlock-open")) return 4;
    if (strstr(v,"toner-empty") || strstr(v,"marker-supply-empty") ||
        strstr(v,"marker-supply-missing") || strstr(v,"toner-missing")) return 8;
    if (strstr(v,"toner-low") || strstr(v,"marker-supply-low")) return 16;
    if (strstr(v,"offline") || strstr(v,"lost-connection") || strstr(v,"timed-out")) return 32;
    if (strstr(v,"filter-failed") || strstr(v,"backend-failed")) return 64;
    return 0;
}

static int read_printer(http_t *h,CPMStatus *s) {
    const char *attrs[]={"printer-state","printer-is-accepting-jobs","printer-make-and-model","device-uri","printer-state-reasons","queued-job-count"};
    ipp_t *req=request(IPP_OP_GET_PRINTER_ATTRIBUTES);
    ippAddStrings(req,IPP_TAG_OPERATION,IPP_TAG_KEYWORD,"requested-attributes",6,NULL,attrs);
    ipp_t *r=cupsDoRequest(h,req,PATH);
    int ok=success(r);
    if(ok) {
        s->state=ippGetInteger(ippFindAttribute(r,"printer-state",IPP_TAG_ENUM),0);
        s->accepting=ippGetBoolean(ippFindAttribute(r,"printer-is-accepting-jobs",IPP_TAG_BOOLEAN),0);
        const char *model=str(r,"printer-make-and-model");
        const char *device=str(r,"device-uri");
        USBTarget target;
        s->driver=strstr(model,"LBP2900B USB, 1.1.0") ? 110 :
                  strstr(model,"LBP2900B USB, 1.0.2") ? 102 : 0;
        s->matches=s->driver && parse_target(device,&target);
        s->queued=ippGetInteger(ippFindAttribute(r,"queued-job-count",IPP_TAG_INTEGER),0);
        ipp_attribute_t *reasons=ippFindAttribute(r,"printer-state-reasons",IPP_TAG_KEYWORD);
        if (reasons) for (int i=0;i<ippGetCount(reasons);i++)
            s->faults |= reason_mask(ippGetString(reasons,i,NULL));
        s->usb=s->matches ? usb(&target) : -1;
    }
    if(r) ippDelete(r);
    return ok;
}

// Only metadata for the current user's local queue. No names, paths or document data.
int cpm_history(CPMStatus *s, void *context, CPMAdd add) {
    *s=(CPMStatus){0};
    s->usb=-1;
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
    // The app handles manual duplex as separate, confirmed passes.
    ippAddString(req,IPP_TAG_JOB,IPP_TAG_KEYWORD,"captManualDuplex",NULL,"False");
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
    if(!read_printer(h,&s) || !s.matches || s.state==5 || !s.accepting || s.usb!=1 || (s.faults & 15)) { httpClose(h); return -2; }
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
