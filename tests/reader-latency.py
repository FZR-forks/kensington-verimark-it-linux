#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Time a single verification on a paired reader. Never print biometric data."""
from time import monotonic

from gi.repository import Gio, GLib

NAME = "net.reactivated.Fprint"
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
manager = Gio.DBusProxy.new_sync(bus, 0, None, NAME, "/net/reactivated/Fprint/Manager",
                                 NAME + ".Manager", None)
reader = Gio.DBusProxy.new_sync(bus, 0, None, NAME, manager.GetDefaultDevice(),
                               NAME + ".Device", None)
loop = GLib.MainLoop()
matched = False


def report(event):
    print(f"{(monotonic() - start) * 1000:7.0f} ms  {event}", flush=True)


def changed(proxy, properties, invalidated):
    for key, value in properties.unpack().items():
        if key in ("finger-needed", "finger-present") and value:
            report(key)


def signal_received(proxy, sender, name, args):
    global matched
    if name == "VerifyStatus":
        status, done = args.unpack()
        report(status)
        if done:
            matched = status == "verify-match"
            loop.quit()


def timeout():
    report("timeout")
    loop.quit()
    return GLib.SOURCE_REMOVE


reader.connect("g-properties-changed", changed)
reader.connect("g-signal", signal_received)
start = monotonic()
reader.Claim("(s)", "")
try:
    report("claimed")
    reader.VerifyStart("(s)", "any")
    try:
        GLib.timeout_add(10000, timeout)
        loop.run()
    finally:
        reader.VerifyStop()
finally:
    reader.Release()
    report("released")
raise SystemExit(0 if matched else 1)
