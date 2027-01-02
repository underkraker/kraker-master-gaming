"""Unit tests; root shell and system commands are mocked."""
import json
import socket
import threading
import types

import broker as b

def rejected(payload):
    try:
        b.dispatch(payload)
    except b.Rejected:
        return
    raise AssertionError(payload)

def main():
    calls=[]
    state={}
    b.records=lambda:list(state.values())
    def getpwnam(name):
        if name not in state: raise KeyError(name)
        return types.SimpleNamespace(pw_uid=int(state[name]["uid"]))
    b.pwd.getpwnam=getpwnam
    def run(args,data="",timeout=300):
        calls.append((args,data))
        if args[:2]==["/usr/bin/id","-nG"]:
            return True,args[2],""
        return True,"simulado"
    # Production run returns exactly two elements.
    def real_shape(args,data="",timeout=300):
        result=run(args,data,timeout)
        return result[:2]
    b.run=real_shape
    def module(name,*args,data=""):
        calls.append(((name,*args),data))
        if name=="users" and data.startswith("1\n"):
            username=data.splitlines()[1]
            state[username]={"name":username,"uid":"1001","expires":"2027-12-31","tty":"2"}
        if name=="users" and data.startswith("2\n"):
            del state[data.splitlines()[1]]
        return True,"simulado"
    b.module=module
    rejected({"action":"users.create","name":"gamer","days":30,"tty":2})
    rejected({"action":"users.create","confirm":"APLICAR","name":"gamer\n0","days":30,"tty":2})
    rejected({"action":"users.create","confirm":"APLICAR","name":"gamer","days":30,"tty":2,"password":"123456789012\n0"})
    rejected({"action":"service.restart","confirm":"APLICAR","unit":"ssh"})
    rejected({"action":"service.restart","confirm":"APLICAR","unit":"dropbear;id"})
    rejected({"action":"ports.allow","confirm":"APLICAR","port":8787,"protocol":"tcp","source":"198.51.100.20"})
    rejected({"action":"ports.allow","confirm":"APLICAR","port":7100,"protocol":"tcp","source":"198.51.100.20"})
    rejected({"action":"ports.allow","confirm":"APLICAR","port":8080,"protocol":"tcp","source":"0.0.0.0/0"})
    rejected({"action":"exec","confirm":"APLICAR","command":"id"})
    assert not calls
    new=b.dispatch({"action":"users.create","confirm":"APLICAR","name":"gamer","days":30,"tty":2})
    assert new["ok"] and len(new["password"])>=12
    assert b.dispatch({"action":"users.list"})["users"][0]["managed"]
    rejected({"action":"users.create","confirm":"APLICAR","name":"gamer","days":30,"tty":2})
    assert b.dispatch({"action":"users.delete","confirm":"APLICAR","name":"gamer"})["ok"]
    assert not state
    assert b.dispatch({"action":"ports.allow","confirm":"APLICAR","port":8080,"protocol":"tcp","source":"198.51.100.20"})["ok"]
    assert calls[-1][0]==["/usr/sbin/ufw","allow","from","198.51.100.20/32","to","any","port","8080","proto","tcp"]
    assert b.dispatch({"action":"service.restart","confirm":"APLICAR","unit":"dropbear"})["ok"]
    assert calls[-1][0]==["/usr/bin/systemctl","restart","dropbear"]
    assert b.dispatch({"action":"bbr.apply","confirm":"APLICAR"})["ok"]
    assert calls[-1][0]==("net_tune",)
    # Exercise local socket framing and concurrency without starting a daemon.
    for request,expected in [({"action":"users.list"},True),({"action":"exec","confirm":"APLICAR"},False)]:
        client,server=socket.socketpair()
        lock=threading.Lock(); slots=threading.BoundedSemaphore(1);slots.acquire()
        thread=threading.Thread(target=b.handle,args=(server,lock,slots))
        thread.start()
        client.sendall(json.dumps(request).encode()+b"\n")
        with client.makefile("rb") as f:
            assert json.loads(f.readline())["ok"] is expected
        client.close();thread.join(2);assert not thread.is_alive()
    print("OK: confirmation, validation, reserved ports, user create/list/delete, service and BBR allowlists, socket protocol.")

if __name__=="__main__":main()
