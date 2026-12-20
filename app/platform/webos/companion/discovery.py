"""SSDP announcements follow the active companion listener."""
import socket
import time

DISCOVERY_TYPE = "urn:tvos-suite:device:Launcher:1"
DISCOVERY_GROUP = ("239.255.255.250", 1900)


class Discovery:
    def __init__(self, bridge):
        self.bridge = bridge
        self.closed = bridge.closed

    def discovery_loop(self):
        while not self.closed.is_set():
            self.discover()
            self.closed.wait(5)

    def discover(self):
        """Answer directed and multicast SSDP search for the launcher."""
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP) as listener:
                listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                listener.bind(("", DISCOVERY_GROUP[1]))
                listener.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                                    socket.inet_aton(DISCOVERY_GROUP[0]) + socket.inet_aton("0.0.0.0"))
                listener.settimeout(0.4)
                next_announce = 0
                advertised = 0
                while not self.closed.is_set():
                    with self.bridge.lock:
                        active_port = self.bridge.port if self.bridge.enabled and self.bridge.discovery and self.bridge.network else 0
                    if advertised != active_port or active_port and time.monotonic() >= next_announce:
                        if advertised and advertised != active_port:
                            self.announce(listener, advertised, "ssdp:byebye")
                        if active_port:
                            self.announce(listener, active_port, "ssdp:alive")
                        advertised = active_port
                        next_announce = time.monotonic() + 60
                    try:
                        packet, address = listener.recvfrom(4096)
                    except socket.timeout:
                        continue
                    if not active_port or not packet.startswith(b"M-SEARCH "):
                        continue
                    headers = dict((key.strip().lower(), value.strip()) for line in
                                   packet.decode("ascii", "ignore").splitlines()[1:] if ":" in line
                                   for key, value in [line.split(":", 1)])
                    if headers.get("st") not in (DISCOVERY_TYPE, "ssdp:all", "upnp:rootdevice"):
                        continue
                    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
                        route.connect(address)
                        host = route.getsockname()[0]
                    response = "\r\n".join((
                        "HTTP/1.1 200 OK", "CACHE-CONTROL: max-age=120", "EXT:",
                        f"LOCATION: http://{host}:{active_port}/upnp.xml",
                        "SERVER: tvOS-Suite/1 UPnP/1.1", f"ST: {DISCOVERY_TYPE}",
                        f"USN: uuid:{self.bridge.state['id']}::{DISCOVERY_TYPE}", "", "",
                    ))
                    listener.sendto(response.encode("ascii"), address)
                if advertised:
                    self.announce(listener, advertised, "ssdp:byebye")
        except OSError as error:
            if not self.closed.is_set():
                print(f"tvOS Suite SSDP unavailable: {error}", flush=True)

    def announce(self, listener, port, state):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
            route.connect(DISCOVERY_GROUP)
            host = route.getsockname()[0]
        message = "\r\n".join((
            "NOTIFY * HTTP/1.1", "HOST: 239.255.255.250:1900", "CACHE-CONTROL: max-age=180",
            f"LOCATION: http://{host}:{port}/upnp.xml", "SERVER: tvOS-Suite/1 UPnP/1.1",
            f"NT: {DISCOVERY_TYPE}", f"NTS: {state}",
            f"USN: uuid:{self.bridge.state['id']}::{DISCOVERY_TYPE}", "", "",
        ))
        listener.sendto(message.encode("ascii"), DISCOVERY_GROUP)
