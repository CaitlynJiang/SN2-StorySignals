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

    for owner, early in [("host",True),("host",False),("client",True),("client",False)]:
        host,h=endpoint("host")
        client,c=endpoint("client")
        assert "attempted=1" in h("cmd","ss_ping")
        ping=h("pop")
        assert ping=="SS23|P|1" and h("pop") is None
        c("wire",ping)
        assert "ping=1" in c("cmd","ss_net")
        assert "Host only" in c("cmd","ss_ping")
        c("meters","128")
        assert "128 m" in c("cmd","ss_players")
        h("bank");h("pickup",owner);h("hud");h("settle")
        msg=h("pop")
        assert msg.startswith("SS23|D|") and h("pop") is None
        for bad in ["ordinary chat",msg+"!","SS23|D|0000000000000000|401"]:
            c("wire",bad)
        assert "received=1 " in c("cmd","ss_net")
        if early:c("wire",msg)
        c("bank");c("hud");c("settle")
        if not early:
            assert c("result")==UNKNOWN
            c("wire",msg)
        c("wire",msg);c("settle")
        assert "received=2 " in c("cmd","ss_net")
        result=c("result")
        expected=("relay","peer","Builder "+chr(183)+" 128 m") if owner=="host" else ("relay","self","")
        assert result==expected,(result,expected)
        print("PASS relay", owner, "early" if early else "late")

    host,h=endpoint("host")
    client,c=endpoint("client")
    h("third","350");c("third","42")
    h("bank");h("pickup","third");h("hud");h("settle")
    packet=h("pop")
    assert packet and h("pop")==packet and h("pop") is None
    c("hud");c("bank");c("wire",packet);c("settle")
    assert h("result")[2].endswith("350 m")
    assert c("result")==("relay","peer","Fin "+chr(183)+" 42 m")
    print("PASS two guest controllers, third diver distance differs per viewer")
