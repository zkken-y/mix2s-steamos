#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(int argc,char **argv) {
    if(argc!=2) return 2;
    void *lib=dlopen(argv[1],RTLD_NOW|RTLD_GLOBAL);
    if(!lib) { fprintf(stderr,"%s\n",dlerror()); return 1; }
    const void *(*active)(void)=dlsym(RTLD_DEFAULT,"_Z17GetCPUInformationv");
    const void *(*native)(void)=dlsym(lib,"_Z17GetCPUInformationv");
    if(!active || !native) return 1;
    const unsigned char *a=active(),*b=native();
    if(!a || !b) return 1;
    uint32_t size;
    memcpy(&size,a,4);
    printf("CPU information ABI size: %u\n",size);
    if(size!=56) return 1;
    const char *vendor,*name;
    memcpy(&vendor,a+24,8);memcpy(&name,a+32,8);
    printf("Vendor: %s\nModel: %s\n",vendor,name);
    if(memcmp(a,b,24) || memcmp(a+40,b+40,16)) {
        fputs("Unexpected change to capability/topology/clock fields\n",stderr);
        return 1;
    }
    puts("Capabilities, topology and clock fields preserved");
    return 0;
}
