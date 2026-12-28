#!/usr/bin/python3
"""A bounded synthetic press on the handset power-key device."""
import argparse
import os
from pathlib import Path
import struct
import time

p=argparse.ArgumentParser()
p.add_argument('--hold',type=float,default=.1)
args=p.parse_args()
if not .05<=args.hold<=2.2: raise SystemExit('Hold must be between 0.05 and 2.2 seconds')
devices=[d for d in Path('/sys/class/input').glob('event*')
         if (d/'device/name').read_text().strip()=='pm8941_pwrkey']
if len(devices)!=1: raise SystemExit('Expected one known power key')
fd=os.open('/dev/input/'+devices[0].name,os.O_WRONLY)
def send(value):
    os.write(fd,struct.pack('llHHi',0,0,1,116,value)+struct.pack('llHHi',0,0,0,0,0))
try:
    send(1)
    time.sleep(args.hold)
finally:
    send(0)
    os.close(fd)
