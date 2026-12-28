// Supply the verified SDM845 model label through tier0's CPU information ABI.
// Feature bits, topology, affinity counts and measured clock are copied intact.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_once_t once=PTHREAD_ONCE_INIT;
static const void *original_info;
static unsigned char corrected[56] __attribute__((aligned(8)));
static int use_corrected;

__attribute__((constructor)) static void local_preload_only(void) {
    const char *old=getenv("POLARIS_ORIGINAL_LD_PRELOAD");
    if(old) {
        int (*set)(const char *,const char *,int)=dlsym(RTLD_NEXT,"setenv");
        int (*unset)(const char *)=dlsym(RTLD_NEXT,"unsetenv");
        if(*old && set) set("LD_PRELOAD",old,1);
        else if(unset) unset("LD_PRELOAD");
        if(unset) unset("POLARIS_ORIGINAL_LD_PRELOAD");
    }
}

static void initialize(void) {
    const void *(*native)(void)=dlsym(RTLD_NEXT,"_Z17GetCPUInformationv");
    if(!native) {
        void *lib=dlopen("libtier0_s.so",RTLD_NOLOAD|RTLD_NOW);
        if(lib) native=dlsym(lib,"_Z17GetCPUInformationv");
    }
    if(!native) return;
    original_info=native();
    if(!original_info) return;
    uint32_t size;
    memcpy(&size,original_info,sizeof(size));
    if(size!=sizeof(corrected)) return;
    FILE *f=fopen("/sys/devices/soc0/soc_id","r");
    unsigned soc=0;
    if(!f) return;
    int read=fscanf(f,"%u",&soc);
    fclose(f);
    if(read!=1 || soc!=321) return;
    const char *vendor,*name;
    memcpy(&vendor,(const char *)original_info+24,sizeof(vendor));
    memcpy(&name,(const char *)original_info+32,sizeof(name));
    if(!vendor || !name || strcmp(vendor,"ARM-64") || strcmp(name,"Unknown")) return;
    memcpy(corrected,original_info,sizeof(corrected));
    vendor="Qualcomm";
    name="Qualcomm Snapdragon 845 (Kryo 385)";
    memcpy(corrected+24,&vendor,sizeof(vendor));
    memcpy(corrected+32,&name,sizeof(name));
    use_corrected=1;
    fputs("Polaris CPU model identified as SDM845\n",stderr);
}

const void *polaris_cpu_info(void) __asm__("_Z17GetCPUInformationv");
const void *polaris_cpu_info(void) {
    pthread_once(&once,initialize);
    return use_corrected ? corrected : original_info;
}
