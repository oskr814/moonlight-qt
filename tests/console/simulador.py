#!/usr/bin/env python3
"""Abre Moonlight Consola contra un PC con Sunshine y un Home Assistant simulados.

Usa ajustes temporales y no contacta con el PC ni con el Home Assistant reales.
Para el televisor envía paquetes de encendido a una dirección que no existe.
No hay video: al llegar a ese punto, el PC simulado devuelve un error.
"""
import datetime, http.server, json, os, ssl, subprocess, sys, tempfile, threading, time
from urllib.parse import parse_qs, urlparse

HTTP, HTTPS, HA = 48989, 48984, 48123
APPS = [("Desktop", 1), ("Steam Big Picture", 2), ("Apagar PC", 3), ("Test Network", 4)]
DEFAULT_APP = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                           "../../../moonlight-consola-build/dist/Moonlight Consola.app")
state = {"on": False, "cutoff": None, "iperf": None, "open": 0}


def log(text):
    print(time.strftime("%H:%M:%S"), text, flush=True)


def later(seconds, on, text):
    def run():
        state["on"] = on
        log(text)
    timer = threading.Timer(seconds, run)
    timer.daemon = True
    timer.start()


def measuring():
    return state["iperf"] is not None and state["iperf"].poll() is None


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, body, content_type="application/xml", code=200):
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.end_headers()
        self.wfile.write(body.encode())


class Sunshine(Handler):
    def do_GET(self):
        if not state["on"]:
            return  # Closes the connection, like a host that is off
        url = urlparse(self.path)
        ok = '<?xml version="1.0"?><root status_code="200">%s</root>'
        if url.path == "/serverinfo":
            current = 4 if measuring() else state["open"]
            self.reply(ok % (
                "<hostname>PC simulado</hostname><appversion>7.1.431.-1</appversion><GfeVersion>3.23.0.74</GfeVersion>"
                "<uniqueid>PC-SIMULADO</uniqueid><HttpsPort>%d</HttpsPort><ExternalPort>%d</ExternalPort>"
                "<mac>00:00:00:00:00:00</mac><LocalIP>127.0.0.1</LocalIP><ServerCodecModeSupport>3</ServerCodecModeSupport>"
                "<PairStatus>1</PairStatus><currentgame>%d</currentgame><state>SUNSHINE_SERVER_%s</state>" % (HTTPS, HTTP, current, "BUSY" if current else "FREE")))
        elif url.path == "/applist":
            self.reply(ok % "".join("<App><IsHdrSupported>0</IsHdrSupported><AppTitle>%s</AppTitle><ID>%d</ID></App>" % app for app in APPS))
        elif url.path == "/launch" and parse_qs(url.query)["appid"][0] == "3":
            log("PC: orden de apagado recibida")
            later(8, False, "PC: apagado")
            self.reply(ok % "<sessionUrl0>rtsp://127.0.0.1:1</sessionUrl0><gamesession>1</gamesession>")
        elif url.path == "/launch" and parse_qs(url.query)["appid"][0] == "4":
            log("PC: iperf3 abierto para una medición")
            state["iperf"] = subprocess.Popen(["/usr/bin/iperf3-darwin", "-s", "-1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.reply(ok % "<sessionUrl0>rtsp://127.0.0.1:1</sessionUrl0><gamesession>1</gamesession>")
        elif url.path == "/launch":
            log("PC: petición para abrir Steam Big Picture (aquí empezaría el video)")
            self.reply('<?xml version="1.0"?><root status_code="503" status_message="Simulador: aquí empezaría el video"/>')
        elif url.path == "/cancel":
            if state["open"]:
                log("PC: aplicación cerrada")
                state["open"] = 0
            if measuring():
                log("PC: medición cerrada")
                state["iperf"].kill()
                state["iperf"].wait()
            self.reply(ok % "<cancel>1</cancel>")
        else:
            self.reply("", code=404)


class HomeAssistant(Handler):
    def do_GET(self):
        body = {"state": "off", "attributes": {}}
        if self.path.startswith("/api/states/timer."):
            active = state["cutoff"] and state["cutoff"] > datetime.datetime.now(datetime.timezone.utc)
            body = {"state": "active" if active else "idle",
                    "attributes": {"finishes_at": state["cutoff"].isoformat(timespec="seconds")} if active else {}}
        self.reply(json.dumps(body), "application/json")

    def do_POST(self):
        call = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        variables = call.get("variables", {})
        if call.get("entity_id") == "script.tv_encender":
            log("Home Assistant: televisor a HDMI")
        elif "minutos" in variables:
            state["cutoff"] = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=variables["minutos"])
            log("Home Assistant: corte programado en %d min" % variables["minutos"])
        else:
            state["cutoff"] = None
            if variables.get("reiniciar") and not state["on"]:
                log("Home Assistant: enchufe encendido; el PC arranca en 10 s")
                later(10, True, "PC: Sunshine listo")
            else:
                log("Home Assistant: corte pendiente cancelado")
        self.reply("[]", "application/json")


def serve(port, handler, context=None):
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
    if context:
        server.socket = context.wrap_socket(server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=server.serve_forever, daemon=True).start()


def main():
    app = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else DEFAULT_APP)
    with tempfile.TemporaryDirectory(prefix="moonlight-consola-") as folder:
        cert, key = os.path.join(folder, "cert.pem"), os.path.join(folder, "key.pem")
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert,
                        "-days", "30", "-subj", "/CN=Simulador"], check=True, stderr=subprocess.DEVNULL)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        try:
            serve(HTTP, Sunshine)
            serve(HTTPS, Sunshine, context)
            serve(HA, HomeAssistant)
        except OSError:
            sys.exit("Ya hay un simulador abierto, quizá en otra cuenta de este Mac. Ciérralo primero.")

        # Moonlight's portable mode keeps its settings in the current folder
        open(os.path.join(folder, "portable.dat"), "w").close()
        settings = os.path.join(folder, "consola.moonlight.local")
        os.mkdir(settings)
        with open(cert) as file:
            pem = file.read().replace("\n", "\\n")
        with open(os.path.join(settings, "Moonlight Consola.ini"), "w") as file:
            file.write("[General]\nuidisplaymode=0\nmdns=false\ndefaultver=2\n\n"
                       "[console]\nhaurl=http://127.0.0.1:%d\nsettleseconds=5\n"
                       "tvenabled=true\ntvmac=02:00:00:00:00:01\n\n"
                       "[hosts]\nsize=1\n1\\hostname=PC simulado\n1\\uuid=PC-SIMULADO\n"
                       "1\\manualaddress=127.0.0.1\n1\\manualport=%d\n1\\srvcert=\"%s\"\n" % (HA, HTTP, pem))

        log("Simulador listo. Cierra la app o pulsa Ctrl+C para terminar.")
        process = subprocess.Popen([os.path.join(app, "Contents/MacOS/Moonlight Consola")], cwd=folder,
                                   env=dict(os.environ, CONSOLA_HA_TOKEN="simulado"),
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            code = process.wait()
            log("La app se cerró (código %d)." % code)
        except KeyboardInterrupt:
            process.terminate()
            process.wait()


if __name__ == "__main__":
    main()
