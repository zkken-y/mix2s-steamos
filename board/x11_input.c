// Narrow test helper for Steam's menu hotkey and pointer clicks.
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <X11/extensions/XTest.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    Display *d = XOpenDisplay(NULL);
    if (!d) { fputs("Cannot open session display\n", stderr); return 1; }
    if (argc == 2 && !strcmp(argv[1], "menu")) {
        KeyCode shift = XKeysymToKeycode(d, XK_Shift_L);
        KeyCode tab = XKeysymToKeycode(d, XK_Tab);
        XTestFakeKeyEvent(d, shift, True, 0);
        XTestFakeKeyEvent(d, tab, True, 30);
        XTestFakeKeyEvent(d, tab, False, 60);
        XTestFakeKeyEvent(d, shift, False, 30);
    } else if (argc == 2 && (!strcmp(argv[1], "escape") || !strcmp(argv[1],"pageup") || !strcmp(argv[1],"pagedown"))) {
        KeySym symbol=!strcmp(argv[1],"pageup") ? XK_Prior : !strcmp(argv[1],"pagedown") ? XK_Next : XK_Escape;
        KeyCode key=XKeysymToKeycode(d,symbol);
        XTestFakeKeyEvent(d,key,True,0);
        XTestFakeKeyEvent(d,key,False,40);
    } else if (argc == 3 && !strcmp(argv[1], "scroll")) {
        int n=atoi(argv[2]);
        if (n < -30 || n > 30) return 2;
        unsigned button=n>=0 ? 5 : 4;
        if(n<0)n=-n;
        XTestFakeMotionEvent(d,-1,1001,500,0);
        XTestFakeMotionEvent(d,-1,1000,500,20);
        for(int i=0;i<n;i++) {
            XTestFakeButtonEvent(d,button,True,10);
            XTestFakeButtonEvent(d,button,False,10);
        }
    } else if (argc == 4 && !strcmp(argv[1], "click")) {
        int x = atoi(argv[2]), y = atoi(argv[3]);
        if (x < 0 || x >= DisplayWidth(d, DefaultScreen(d)) ||
            y < 0 || y >= DisplayHeight(d, DefaultScreen(d))) return 2;
        XTestFakeMotionEvent(d, -1, x ? x-1 : 1, y, 0);
        XTestFakeMotionEvent(d, -1, x, y, 20);
        XTestFakeButtonEvent(d, 1, True, 40);
        XTestFakeButtonEvent(d, 1, False, 60);
    } else {
        fputs("Usage: polaris-x11-test menu | click X Y\n", stderr);
        XCloseDisplay(d);
        return 2;
    }
    XSync(d, False);
    XCloseDisplay(d);
    return 0;
}
