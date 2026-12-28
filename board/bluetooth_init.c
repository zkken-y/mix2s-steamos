// Linux Bluetooth management channel, little-endian ARM64.
// Cold boot with an unconfigured WCN3990 and no factory address partition.
#include <sys/socket.h>
#include <sys/random.h>
#include <unistd.h>
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <poll.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <errno.h>

static int fd;
static uint8_t reply[512];
static int request(uint16_t op,const void *data,uint16_t len) {
    struct {
        uint16_t command,index,length;
        uint8_t data[6];
    } pkt={.command=op,.index=0,.length=len};
    if(len>6)return -1;
    if(len)memcpy(pkt.data,data,len);
    if(write(fd,&pkt,6+len)!=6+len)return -1;
    for(int i=0;i<16;i++){
        struct pollfd p={fd,POLLIN,0};
        if(poll(&p,1,3500)<=0)return -1;
        int n=read(fd,reply,sizeof reply);
        if(n<9 || reply[2] || reply[3])continue;
        if(reply[0]==2 && reply[7]==op)return -1;
        if(reply[0]!=1 || reply[6]!=op || reply[7])continue;
        if(reply[8])return -1;
        return n-9;
    }
    return -1;
}
int main(void) {
    alarm(13);
    setbuf(stdout,NULL);
    fd=socket(AF_BLUETOOTH,SOCK_RAW|SOCK_CLOEXEC,1); // BTPROTO_HCI
    struct { sa_family_t family; uint16_t device,channel; } sa={AF_BLUETOOTH,0xffff,3};
    if(fd<0 || bind(fd,(struct sockaddr*)&sa,sizeof sa))return 1;
    if(request(0x37,NULL,0)>=10 && (reply[15]&2)){
        uint8_t addr[6];
        int saved=open("/var/lib/polaris/bluetooth-address",O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
        ssize_t size=saved>=0 ? read(saved,addr,sizeof addr) : -1;
        if(saved>=0)close(saved);
        if(size!=6){
            if(getrandom(addr,sizeof addr,0)!=6)return 2;
            addr[5]=(addr[5]&0xfc)|2;
            mkdir("/var/lib/polaris",0700);
            saved=open("/var/lib/polaris/bluetooth-address",O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW,0600);
            if(saved<0)return 5;
            if(write(saved,addr,sizeof addr)!=6 || fsync(saved)){close(saved);return 6;}
            close(saved);
        }
        if(request(0x39,addr,6)<0)return 3;
        puts("HW Bluetooth persistent local host address configured");
        sleep(3);
    }
    uint8_t on=1;
    if(request(5,&on,1)<4)return 4;
    printf("HW Bluetooth controller powered=%u\n",reply[9]&1);
    return !(reply[9]&1);
}
