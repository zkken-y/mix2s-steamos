#!/usr/bin/env python3
"""Pair the single user-selected Xbox controller using a registered BlueZ agent."""
import os
import re
import selectors
import subprocess
import time

ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]')


def devices():
    output = subprocess.check_output(['bluetoothctl', 'devices'], text=True)
    found = []
    for line in ANSI.sub('', output).splitlines():
        parts = line.strip().split(' ', 2)
        if len(parts) == 3 and parts[2] == 'Xbox Wireless Controller':
            found.append(parts[1])
    return found


if __name__ == '__main__':
    process = subprocess.Popen(['bluetoothctl'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, bufsize=0)
    selector = selectors.DefaultSelector()
    selector.register(process.stdout, selectors.EVENT_READ)
    address = None

    def send(command):
        process.stdin.write((command + '\n').encode())
        process.stdin.flush()

    def until(pattern, timeout=8):
        output = ''
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not selector.select(0.2):
                continue
            data = os.read(process.stdout.fileno(), 65536)
            if not data:
                raise RuntimeError('Bluetooth agent process exited')
            output += ANSI.sub('', data.decode(errors='replace'))
            if re.search(pattern, output):
                return output
        detail=output[-1200:]
        detail=re.sub(r'(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}','[device]',detail)
        print('Bluetooth response:',detail,flush=True)
        raise TimeoutError(f'Bluetooth operation did not reach: {pattern}')

    try:
        send('agent NoInputNoOutput')
        until(r'Agent registered')
        send('default-agent')
        until(r'Default agent request successful')
        print('BlueZ pairing agent registered and selected', flush=True)
        send('scan on')
        for _ in range(20):
            targets = devices()
            if len(targets) == 1:
                address = targets[0]
                break
            time.sleep(0.4)
        if not address:
            raise RuntimeError('Expected one Xbox Wireless Controller in pairing mode')
        subprocess.run(['bluetoothctl','disconnect',address],capture_output=True,timeout=8)
        send('pair ' + address)
        result = until(r'Pairing successful|Failed to pair', 25)
        relevant = [line for line in result.splitlines() if 'Pairing successful' in line or 'Failed to pair' in line]
        print('\n'.join(relevant), flush=True)
        if 'Pairing successful' not in result:
            raise RuntimeError('Pairing failed; the existing secure pairing must be completed normally')
        send('trust ' + address)
        until(r'trust succeeded|Failed to trust')
        send('connect ' + address)
        result = until(r'Connection successful|Failed to connect', 12)
        print('\n'.join(line for line in result.splitlines() if 'successful' in line or 'Failed' in line), flush=True)
        info = subprocess.check_output(['bluetoothctl', 'info', address], text=True)
        print('\n'.join(line for line in info.splitlines() if any(key in line for key in ('Name:', 'Paired:', 'Bonded:', 'Trusted:', 'Connected:'))), flush=True)
    finally:
        try:
            send('scan off')
            send('quit')
            process.wait(timeout=2)
        except (OSError, subprocess.TimeoutExpired):
            process.terminate()
