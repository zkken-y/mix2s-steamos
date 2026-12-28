#!/usr/bin/python3
"""Exercise the phone touch path using its existing, named touch device."""
import argparse
import fcntl
import os
from pathlib import Path
import struct
import time

parser=argparse.ArgumentParser()
parser.add_argument('--tap',action='store_true')
parser.add_argument('--swipe-down',action='store_true')
parser.add_argument('--x',type=int,default=55)
parser.add_argument('--y',type=int,default=695)
args=parser.parse_args()
if not (0<=args.x<1440 and 0<=args.y<720):
    raise SystemExit('Point is outside the session canvas')
devices=[p for p in Path('/sys/class/input').glob('event*')
         if (p/'device/name').read_text().strip()=='Synaptics S3330']
if len(devices)!=1:
    raise SystemExit('Expected the single known Polaris touch panel')
fd=os.open('/dev/input/'+devices[0].name,os.O_RDWR)

def abs_info(axis):
    data=bytearray(24)
    fcntl.ioctl(fd,(2<<30)|(24<<16)|(ord('E')<<8)|(0x40+axis),data)
    return struct.unpack('6i',data)

xabs,yabs=abs_info(53),abs_info(54)
print('Touch ranges:',xabs[1:3],yabs[1:3])
if args.tap or args.swipe_down:
    keys=bytearray(96)
    fcntl.ioctl(fd,(2<<30)|(96<<16)|(ord('E')<<8)|0x18,keys)
    if keys[330//8]&(1<<(330%8)):
        raise SystemExit('A physical finger is already touching the panel')
    caps=bytearray(96)
    fcntl.ioctl(fd,(2<<30)|(96<<16)|(ord('E')<<8)|0x21,caps)
    # KMS capture rotated counter-clockwise gives the upright landscape UI.
    x=xabs[1]+round((1-args.y/720)*(xabs[2]-xabs[1]))
    y=yabs[1]+round(args.x/1440*(yabs[2]-yabs[1]))
    def send(events):
        os.write(fd,b''.join(struct.pack('llHHi',0,0,*e) for e in events))
    press=[(3,47,0),(3,57,1000),(3,53,x),(3,54,y),(3,0,x),(3,1,y)]
    release=[(3,47,0),(3,57,-1)]
    for axis in (24,48,49,58):
        info=abs_info(axis)
        value=max(info[1],min(info[2],50 if axis in (24,58) else 6))
        press.append((3,axis,value))
        release.append((3,axis,0))
    for key in (325,330):
        if caps[key//8]&(1<<(key%8)):
            press.append((1,key,1));release.append((1,key,0))
    send(press+[(0,0,0)])
    if args.swipe_down:
        for step in range(1,21):
            yy=min(680,args.y+step*15)
            xx=xabs[1]+round((1-yy/720)*(xabs[2]-xabs[1]))
            send([(3,47,0),(3,53,xx),(3,54,y),(3,0,xx),(3,1,y),(0,0,0)])
            time.sleep(.02)
    else:
        time.sleep(.12)
    send(release+[(0,0,0)])
    print('Injected panel tap at:',x,y)
os.close(fd)
