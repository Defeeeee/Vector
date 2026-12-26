#!/usr/bin/env python3
"""
Instala la app en un iPhone o iPad que está en otra red, por Tailscale. Sin programa pago de Apple.

    scripts/instalar-remoto.py anotar                     # con el equipo en el mismo Wi-Fi: qué se ve
    scripts/instalar-remoto.py anotar ipad 100.x.y.z      # lo guarda con ese apodo y su IP de Tailscale
    scripts/instalar-remoto.py instalar ipad [Vector.app] # desde cualquier lado; sin .app, compila

El equipo tiene que estar emparejado con Xcode, desbloqueado, con Tailscale prendido y en
algún Wi-Fi: con datos móviles iOS no abre los puertos.

Cómo funciona. `devicectl` encuentra los equipos por mDNS (`_remotepairing._tcp`), que no cruza Tailscale.
Esto anuncia en la Mac un sustituto con la misma identidad y reenvía el TCP a la IP de Tailscale. No alcanza
con reenviar ese puerto: en cada conexión el equipo abre otro para el túnel, y la Mac lo busca en el mismo
lugar. iOS los reparte en orden, así que el primer intento sirve para ver por cuál va (sale en el registro de
`remotepairingd`) y se abre de antemano una ventana con los que siguen.

La identidad anunciada es la que el equipo publicó la última vez que se corrió `anotar`. Va cambiando sola; si
Apple deja de aceptar la vieja, se corre `anotar` de nuevo en el mismo Wi-Fi. Lo anotado queda fuera del repo.
Los puertos aceptan conexiones sólo de esta Mac.
"""
import asyncio, json, pathlib, re, subprocess, sys, time

GUARDADOS = pathlib.Path.home() / "Library/Application Support/Vector iOS/equipos.json"
RAIZ = pathlib.Path(__file__).resolve().parent.parent
PUERTO_LOCAL = 45152


def salida(*c, seg=20):
    return subprocess.run(c, capture_output=True, text=True, timeout=seg).stdout


def dns_sd(seg, *c):
    p = subprocess.Popen(["dns-sd", *c], stdout=subprocess.PIPE, text=True)
    try:
        time.sleep(seg)
    finally:
        p.terminate()
    return p.communicate()[0]


def equipos():
    a = pathlib.Path("/tmp") / f"vector-equipos-{time.time_ns()}.json"
    try:
        subprocess.run(["xcrun", "devicectl", "list", "devices", "-j", str(a)], capture_output=True, timeout=40)
        d = json.loads(a.read_text())["result"]["devices"]
    finally:
        a.unlink(missing_ok=True)
    return {x["hardwareProperties"]["udid"]: (x["deviceProperties"].get("name", "?"), x["identifier"], x["hardwareProperties"].get("marketingName", "")) for x in d if x["hardwareProperties"].get("reality") == "physical"}


def anotar(args):
    vistos = []
    for nombre in sorted(set(re.findall(r"_remotepairing\._tcp\.\s+(\S+)", dns_sd(3, "-B", "_remotepairing._tcp", "local")))):
        t = dns_sd(2, "-L", nombre, "_remotepairing._tcp", "local")
        m = re.search(r"reached at (\S+?)\.?:(\d+)", t)
        txt = re.search(r"^\s*(identifier=.*)$", t, re.M)
        if m and txt:
            vistos.append({"host": m[1], "puerto": int(m[2]), "txt": txt[1].split()})
    if not vistos:
        sys.exit("No veo ningún equipo en esta red. Desbloquealo y dejalo en el mismo Wi-Fi que la Mac.")
    # De quién es cada anuncio lo dice `remotepairingd`, que lo comprueba con la clave del emparejamiento. El
    # nombre no alcanza: en una casa puede haber dos equipos que se llamen igual.
    registro = salida("/usr/bin/log", "show", "--last", "5m", "--style", "compact", "--predicate",
                      'process == "remotepairingd" AND eventMessage CONTAINS "associated with udid"', seg=60)
    duenos = dict(re.findall(r"advert (\S+) to identity associated with udid (\S+)", registro))
    lista = equipos()
    for v in vistos:
        v["nombre"], v["udid"], modelo = lista.get(duenos.get(v["txt"][0].split("=", 1)[1]), (v["host"], None, "sin emparejar con esta Mac"))
        print(f"{v['nombre']}  ({modelo}, puerto {v['puerto']})")
    if len(args) < 2:
        return print("\nPara guardarlo: instalar-remoto.py anotar <apodo> <IP de Tailscale>")
    apodo, ip = args[0], args[1]
    candidatos = [v for v in vistos if v["udid"] and apodo.lower() in v["nombre"].lower()]
    if len(candidatos) != 1:
        sys.exit(f"{'Hay más de uno' if candidatos else 'Ninguno emparejado'} con «{apodo}» en el nombre: no guardo nada.")
    v = candidatos[0]
    g = json.loads(GUARDADOS.read_text()) if GUARDADOS.exists() else {}
    g[apodo] = {"ip": ip, "udid": v["udid"], "puerto": v["puerto"], "txt": v["txt"]}
    GUARDADOS.parent.mkdir(parents=True, exist_ok=True)
    GUARDADOS.write_text(json.dumps(g, indent=1))
    GUARDADOS.chmod(0o600)
    print(f"Guardado: {apodo} → {ip}")


class Puente:
    def __init__(self, e):
        self.e = e
        interfaz = re.search(r"interface: (\S+)", salida("route", "-n", "get", "default"))
        self.lan = salida("ipconfig", "getifaddr", interfaz[1] if interfaz else "en0").strip()
        if not self.lan:
            sys.exit("La Mac no tiene una red local con IP: hace falta estar en un Wi-Fi o por cable.")
        self.abiertos, self.puerto, self.procesos, self.bytes = {}, None, [], 0

    async def _tubo(self, r, w):
        try:
            while d := await r.read(1 << 16):
                self.bytes += len(d)
                w.write(d)
                await w.drain()
        except OSError:
            pass
        finally:
            w.close()

    def _manejar(self, destino):
        async def h(r, w):
            if w.get_extra_info("peername")[0] != self.lan:
                return w.close()
            try:
                r2, w2 = await asyncio.wait_for(asyncio.open_connection(self.e["ip"], destino), 10)
            except (OSError, asyncio.TimeoutError):
                return w.close()
            await asyncio.gather(self._tubo(r, w2), self._tubo(r2, w))
        return h

    async def _abrir(self, local, destino):
        if local not in self.abiertos:
            try:
                self.abiertos[local] = await asyncio.start_server(self._manejar(destino), host=self.lan, port=local)
            except OSError:
                pass  # lo usa otro programa

    async def _mirar(self):
        p = await asyncio.create_subprocess_exec(
            "/usr/bin/log", "stream", "--style", "compact", "--predicate",
            'process == "remotepairingd" AND eventMessage CONTAINS "Got tunnel endpoint"', stdout=asyncio.subprocess.PIPE)
        self.procesos.append(p)
        async for l in p.stdout:
            if m := re.search(re.escape(self.lan) + r"(?:%\w+)?:(\d+)", l.decode(errors="ignore")):
                self.puerto = int(m[1])
                for k in range(max(49152, self.puerto - 10), min(65535, self.puerto + 120)):
                    await self._abrir(k, k)

    async def __aenter__(self):
        try:
            _, w = await asyncio.wait_for(asyncio.open_connection(self.e["ip"], self.e["puerto"]), 8)
            w.close()
        except (OSError, asyncio.TimeoutError):
            sys.exit(f"{self.e['ip']} no contesta en el puerto {self.e['puerto']}. Desbloqueá el equipo y fijate que Tailscale esté "
                     "conectado y que esté en un Wi-Fi (cualquiera): con datos móviles iOS no escucha. Si lo reiniciaste, el puerto puede "
                     "haber cambiado: corré `anotar` en el mismo Wi-Fi que la Mac.")
        await self._abrir(PUERTO_LOCAL, self.e["puerto"])
        if PUERTO_LOCAL not in self.abiertos:
            sys.exit(f"El puerto {PUERTO_LOCAL} está ocupado: ¿hay otra instalación en curso?")
        self.tarea = asyncio.create_task(self._mirar())
        ident = self.e["txt"][0].split("=", 1)[1]
        self.procesos.append(await asyncio.create_subprocess_exec(
            "dns-sd", "-P", ident, "_remotepairing._tcp", "local", str(PUERTO_LOCAL), "vector-puente.local", self.lan, *self.e["txt"],
            stdout=asyncio.subprocess.DEVNULL))
        await asyncio.sleep(6)
        return self

    async def __aexit__(self, *_):
        self.tarea.cancel()
        for p in self.procesos:
            if p.returncode is None:
                p.terminate()
        for s in self.abiertos.values():
            s.close()


async def devicectl(*c):
    p = await asyncio.create_subprocess_exec("xcrun", "devicectl", "device", *c, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.STDOUT)
    t = (await p.communicate())[0].decode(errors="ignore")
    return p.returncode, t


async def instalar(e, app):
    async with Puente(e) as p:
        for i in range(4):
            cod, t = await devicectl("info", "details", "--device", e["udid"], "--timeout", "25")
            if cod == 0 and "Error" not in t:
                break
            print(f"Buscando el puerto del equipo… ({p.puerto or 'sin respuesta'})", flush=True)
            await asyncio.sleep(1)
        else:
            sys.exit("No se pudo abrir el túnel. Desbloqueá el equipo y probá de nuevo; si sigue, corré `anotar` en el mismo Wi-Fi.\n" + t[-600:])
        print("Conectado. Instalando…", flush=True)
        antes = time.time()
        cod, t = await devicectl("install", "app", "--device", e["udid"], str(app))
        if cod or "App installed" not in t:
            sys.exit("Falló la instalación:\n" + t[-1200:])
        print(f"Instalada en {time.time() - antes:.0f} s ({p.bytes / 1e6:.0f} MB por Tailscale). Firmada por 7 días.")


def compilar():
    d = RAIZ / "build/equipo"
    subprocess.run(["xcodegen", "generate", "-q"], cwd=RAIZ, check=True)
    print("Compilando…", flush=True)
    r = subprocess.run(["xcodebuild", "-project", "Vector.xcodeproj", "-scheme", "Vector", "-configuration", "Debug", "-destination", "generic/platform=iOS",
                        "-derivedDataPath", str(d), "-allowProvisioningUpdates", "build"], cwd=RAIZ, capture_output=True, text=True)
    if r.returncode:
        sys.exit("\n".join(l for l in r.stdout.splitlines() if "error:" in l) or r.stdout[-1500:])
    return d / "Build/Products/Debug-iphoneos/Vector.app"


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["anotar"]:
        anotar(a[1:])
    elif a[:1] == ["instalar"] and len(a) >= 2:
        g = json.loads(GUARDADOS.read_text()) if GUARDADOS.exists() else {}
        if a[1] not in g:
            sys.exit(f"«{a[1]}» no está anotado. Con el equipo en el mismo Wi-Fi: instalar-remoto.py anotar {a[1]} <IP de Tailscale>")
        asyncio.run(instalar(g[a[1]], pathlib.Path(a[2]).resolve() if len(a) > 2 else compilar()))
    else:
        print(__doc__)
