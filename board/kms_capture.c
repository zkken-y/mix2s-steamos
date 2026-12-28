// One low-resolution sample of the live test's primary scanout.
// Only used by the opt-in lab build. No modesets and no input injection.
#include <libdrm/drm.h>
#include <libdrm/drm_fourcc.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <linux/dma-buf.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

int main(void) {
    int fd = open("/dev/dri/card0",O_RDWR|O_CLOEXEC);
    uint32_t ids[32];
    struct drm_mode_card_res res = {.crtc_id_ptr=(uintptr_t)ids, .count_crtcs=32};
    if (fd < 0 || ioctl(fd,DRM_IOCTL_MODE_GETRESOURCES,&res) || res.count_crtcs>32)
        return 1;
    for (unsigned i=0; i<res.count_crtcs; i++) {
        struct drm_mode_crtc crtc={.crtc_id=ids[i]};
        if (ioctl(fd,DRM_IOCTL_MODE_GETCRTC,&crtc) || !crtc.mode_valid || !crtc.fb_id)
            continue;
        struct drm_mode_fb_cmd2 fb={.fb_id=crtc.fb_id};
        if (ioctl(fd,DRM_IOCTL_MODE_GETFB2,&fb)) continue;
        fprintf(stderr,"POLARIS_CAPTURE CRTC=%u fb=%u %ux%u %08x modifier=%llx pitch=%u\n",
            ids[i],fb.fb_id,fb.width,fb.height,fb.pixel_format,(unsigned long long)fb.modifier[0],fb.pitches[0]);
        if (fb.modifier[0] || fb.width != 1080 || fb.height != 2160 ||
            fb.pitches[0]<4320 || fb.pitches[0]>16384 || fb.offsets[0]) continue;
        int wide = fb.pixel_format == DRM_FORMAT_XRGB2101010 || fb.pixel_format == DRM_FORMAT_ARGB2101010 ||
            fb.pixel_format == DRM_FORMAT_XBGR2101010 || fb.pixel_format == DRM_FORMAT_ABGR2101010;
        int rgb = fb.pixel_format == DRM_FORMAT_XRGB8888 || fb.pixel_format == DRM_FORMAT_ARGB8888 ||
            fb.pixel_format == DRM_FORMAT_XRGB2101010 || fb.pixel_format == DRM_FORMAT_ARGB2101010;
        if (!wide && !rgb && fb.pixel_format != DRM_FORMAT_XBGR8888 && fb.pixel_format != DRM_FORMAT_ABGR8888) continue;
        struct drm_prime_handle prime={.handle=fb.handles[0], .flags=DRM_CLOEXEC};
        if (ioctl(fd,DRM_IOCTL_PRIME_HANDLE_TO_FD,&prime)) { perror("prime"); continue; }
        size_t n = fb.pitches[0]*fb.height;
        const unsigned char *p = mmap(NULL,n,PROT_READ,MAP_SHARED,prime.fd,0);
        if (p==MAP_FAILED) { perror("mmap"); continue; }
        struct dma_buf_sync s={.flags=DMA_BUF_SYNC_START|DMA_BUF_SYNC_READ};
        if (ioctl(prime.fd,DMA_BUF_IOCTL_SYNC,&s)) continue;
        printf("P6\n360 720\n255\n");
        for (unsigned y=1;y<fb.height;y+=3) for (unsigned x=1;x<fb.width;x+=3) {
            const unsigned char *q=p+fb.pitches[0]*y+x*4;
            if (wide) {
                uint32_t value;
                __builtin_memcpy(&value,q,sizeof value);
                putchar((value >> (rgb?22:2)) & 255);
                putchar((value >> 12) & 255);
                putchar((value >> (rgb?2:22)) & 255);
            } else {
                putchar(q[rgb?2:0]); putchar(q[1]); putchar(q[rgb?0:2]);
            }
        }
        s.flags=DMA_BUF_SYNC_END|DMA_BUF_SYNC_READ;
        ioctl(prime.fd,DMA_BUF_IOCTL_SYNC,&s);
        return 0;
    }
    return 1;
}
