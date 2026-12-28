// Silent, software-rendered status window while Steam starts.
#include <SDL2/SDL.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

struct glyph { char c; unsigned char row[7]; };
static const struct glyph glyphs[] = {
 {'A',{14,17,17,31,17,17,17}}, {'E',{31,16,16,30,16,16,31}},
 {'G',{14,17,16,23,17,17,14}}, {'I',{31,4,4,4,4,4,31}},
 {'M',{17,27,21,21,17,17,17}}, {'N',{17,25,25,21,19,19,17}},
 {'O',{14,17,17,17,17,17,14}}, {'R',{30,17,17,30,20,18,17}},
 {'S',{15,16,16,14,1,1,30}}, {'T',{31,4,4,4,4,4,4}},
 {'X',{17,17,10,4,10,17,17}}, {'2',{14,17,1,2,4,8,31}}
};
static void mark(const char *stage) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC,&now);
    FILE *f=fopen("/run/user/1000/polaris-boot-timing","a");
    if(f) { fprintf(f,"%.2f %s\n",now.tv_sec+now.tv_nsec/1e9,stage); fclose(f); }
}
static void text(SDL_Surface *s, const char *label, int y, int scale, Uint32 color) {
    int x=(s->w-(int)strlen(label)*6*scale)/2;
    for (const char *p=label; *p; ++p,x+=6*scale) {
        for (unsigned g=0;g<sizeof(glyphs)/sizeof(*glyphs);++g) {
            if (glyphs[g].c!=*p) continue;
            for(int r=0;r<7;r++) for(int c=0;c<5;c++) if(glyphs[g].row[r]&(1<<(4-c))) {
                SDL_Rect rect={x+c*scale,y+r*scale,scale,scale};
                SDL_FillRect(s,&rect,color);
            }
        }
    }
}
int main(int argc,char **argv) {
    SDL_SetHint(SDL_HINT_FRAMEBUFFER_ACCELERATION,"0");
    if(argc!=2 || SDL_Init(SDL_INIT_VIDEO)) return 1;
    SDL_Window *w=SDL_CreateWindow("SteamOS startup",0,0,1440,720,SDL_WINDOW_BORDERLESS);
    if(!w) return 1;
    SDL_Surface *s=SDL_GetWindowSurface(w);
    if(!s) return 1;
    FILE *log=fopen(argv[1],"r");
    if(log) fseek(log,0,SEEK_END);
    Uint32 start=SDL_GetTicks(),ready=0;
    int shown=0;
    while(SDL_GetTicks()-start<45000) {
        SDL_Event e;
        while(SDL_PollEvent(&e)) if(e.type==SDL_QUIT) goto done;
        if(!log) { log=fopen(argv[1],"r"); if(log) fseek(log,0,SEEK_END); }
        if(log) {
            char line[2048];
            clearerr(log);
            while(fgets(line,sizeof(line),log)) {
                if(strstr(line,"SP BPM_")&&strstr(line,"WasHidden 0")) ready=SDL_GetTicks();
            }
        }
        if(ready && SDL_GetTicks()-ready>400) break;
        SDL_FillRect(s,NULL,SDL_MapRGB(s->format,12,17,25));
        Uint32 fg=SDL_MapRGB(s->format,220,234,247);
        text(s,"STEAMOS",270,8,fg);
        text(s,"MIX 2S",358,3,fg);
        text(s,"STARTING STEAM",450,3,SDL_MapRGB(s->format,125,150,175));
        int active=((SDL_GetTicks()-start)/250)%5;
        for(int i=0;i<5;i++) {
            SDL_Rect dot={665+i*24,415,10,10};
            SDL_FillRect(s,&dot,SDL_MapRGB(s->format,40,i==active?200:80,i==active?250:110));
        }
        if(SDL_UpdateWindowSurface(w)==0 && !shown) { mark("startup_status_presented"); shown=1; }
        SDL_Delay(100);
    }
done:
    mark("startup_status_closed");
    if(log) fclose(log);
    SDL_DestroyWindow(w);
    SDL_Quit();
    return 0;
}
