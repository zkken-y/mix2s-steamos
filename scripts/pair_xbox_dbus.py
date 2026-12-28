#!/usr/bin/env python3
"""Register a standard BlueZ agent and pair the selected Xbox controller."""
import dbus
import dbus.service
import dbus.mainloop.glib
import sys
from gi.repository import GLib

dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
loop = GLib.MainLoop()
manager = dbus.Interface(bus.get_object('org.bluez', '/'), 'org.freedesktop.DBus.ObjectManager')
agent_manager = dbus.Interface(bus.get_object('org.bluez', '/org/bluez'), 'org.bluez.AgentManager1')
adapter = dbus.Interface(bus.get_object('org.bluez', '/org/bluez/hci0'), 'org.bluez.Adapter1')
target = None
completed = False
started = False


class Agent(dbus.service.Object):
    def selected(self, device):
        if str(device) != target:
            raise dbus.exceptions.DBusException('Unexpected pairing device', name='org.bluez.Error.Rejected')

    @dbus.service.method('org.bluez.Agent1', in_signature='', out_signature='')
    def Release(self):
        pass

    @dbus.service.method('org.bluez.Agent1', in_signature='o', out_signature='')
    def RequestAuthorization(self, device):
        self.selected(device)
        print('Authorized the user-selected Xbox controller', flush=True)

    @dbus.service.method('org.bluez.Agent1', in_signature='ou', out_signature='')
    def RequestConfirmation(self, device, passkey):
        self.selected(device)
        # NoInputNoOutput advertises Just Works, appropriate for a gamepad without a display.
        print('Confirmed standard NoInputNoOutput pairing for the selected controller', flush=True)

    @dbus.service.method('org.bluez.Agent1', in_signature='os', out_signature='')
    def AuthorizeService(self, device, uuid):
        self.selected(device)

    @dbus.service.method('org.bluez.Agent1', in_signature='', out_signature='')
    def Cancel(self):
        print('Pairing cancelled by BlueZ', flush=True)


def properties(path):
    return dbus.Interface(bus.get_object('org.bluez', path), 'org.freedesktop.DBus.Properties')


def failed(error):
    print('BlueZ pairing result:', error.get_dbus_name(), str(error).split(':')[-1], flush=True)
    loop.quit()


def connected():
    global completed
    state = properties(target).GetAll('org.bluez.Device1')
    for key in ('Name', 'Paired', 'Bonded', 'Trusted', 'Connected', 'ServicesResolved'):
        print(f'{key}: {state.get(key, "unknown")}', flush=True)
    completed = bool(state.get('Paired') and state.get('Connected'))
    loop.quit()


def paired():
    print('BlueZ Pair succeeded', flush=True)
    properties(target).Set('org.bluez.Device1', 'Trusted', dbus.Boolean(True))
    device = dbus.Interface(bus.get_object('org.bluez', target), 'org.bluez.Device1')
    device.Connect(reply_handler=connected, error_handler=failed, timeout=15)


def check():
    global target, started
    if started:
        return False
    candidates = []
    for path, interfaces in manager.GetManagedObjects().items():
        state = interfaces.get('org.bluez.Device1', {})
        if state.get('Name') == 'Xbox Wireless Controller' and 'RSSI' in state:
            candidates.append(str(path))
    if len(candidates) > 1:
        print('More than one Xbox controller is discoverable; select one in Steam settings', flush=True)
        loop.quit()
        return False
    if len(candidates) == 1:
        target = candidates[0]
        started = True
        print('Discovered user-selected Xbox controller; starting standard pairing', flush=True)
        if properties(target).Get('org.bluez.Device1', 'Paired'):
            paired()
            return False
        device = dbus.Interface(bus.get_object('org.bluez', target), 'org.bluez.Device1')
        device.Pair(reply_handler=paired, error_handler=failed, timeout=30)
        return False
    return True


agent_path = '/org/polaris/PairingAgent'
agent = Agent(bus, agent_path)
agent_manager.RegisterAgent(agent_path, 'NoInputNoOutput')
agent_manager.RequestDefaultAgent(agent_path)
print('Dedicated BlueZ agent registered', flush=True)
try:
    # Reset only the selected controller when explicitly requested by the operator.
    for path, interfaces in manager.GetManagedObjects().items():
        state = interfaces.get('org.bluez.Device1', {})
        if state.get('Name') == 'Xbox Wireless Controller' and ('--reset' in sys.argv or not state.get('Paired')):
            adapter.RemoveDevice(path)
    adapter.StartDiscovery()
    GLib.timeout_add(400, check)
    GLib.timeout_add_seconds(55, lambda: (loop.quit(), False)[1])
    loop.run()
finally:
    try:
        adapter.StopDiscovery()
        agent_manager.UnregisterAgent(agent_path)
    except dbus.DBusException:
        pass
raise SystemExit(0 if completed else 1)
