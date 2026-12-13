"""Two isolated Lua 5.4 runtimes. Event distribution is a hypothesis, not a network capture.
Run from the package root with Python and lupa. No Steam, sockets or game saves.
"""
from lupa.lua54 import LuaRuntime


def endpoint(side):
    lua = LuaRuntime(unpack_returned_tuples=True, register_eval=False, register_builtins=False)
    lua.globals().SS_SIM_SIDE = side
    callback = lua.execute('function print(s) end; return dofile("Tests/mock.lua")')
    return lua, callback


UNKNOWN = ("no-instigator", "-", "")
SERVER_PEER = ("chip", "peer", "Dreamer")
SERVER_SELF = ("chip", "self", "")


def scenario(name, host_events, client_events, expected):
    host, send_h = endpoint("host")
    guest, send_c = endpoint("client")
    assert host is not guest
    for queue, send in ((host_events, send_h), (client_events, send_c)):
        for event in queue.split():
            action, _, player = event.partition("/")
            send(action, player)
    send_c("settle")
    send_h("settle")
    got = send_h("result"), send_c("result")
    assert got == expected, (name, got, expected)
    print(f"PASS {name}: host={got[0]}, guest={got[1]}")


if __name__ == "__main__":
    scenario("neither side knows sender", "bank hud", "hud bank", (UNKNOWN, UNKNOWN))
    scenario("guest pickup visible only on host", "hud bank pickup/client", "bank hud",
             (SERVER_PEER, UNKNOWN))
    scenario("host pickup visible only on host", "pickup/host bank hud", "hud bank",
             (SERVER_SELF, UNKNOWN))
    scenario("guest gets original payload before HUD", "pickup/host bank hud",
             "payload/host bank hud", (SERVER_SELF, ("payload", "peer", "Builder")))
    scenario("guest gets original payload after HUD", "bank hud pickup/host",
             "hud bank payload/host", (SERVER_SELF, ("payload", "peer", "Builder")))
    scenario("guest sees its own native credit", "bank pickup/client hud", "bank hud/client",
             (SERVER_PEER, ("vm", "self", "")))
    scenario("guest gets conflicting payloads", "hud bank pickup/host",
             "payload/host hud payload/client bank", (SERVER_SELF, ("source-conflict", "-", "")))
    scenario("do not infer opposite peer from exactly two players", "bank hud", "bank hud/host",
             (UNKNOWN, ("vm", "peer", "Builder")))
