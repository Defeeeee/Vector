"""
Avisos push nativos de la app de iOS (APNs, migración 061): el formato de Apple, el JWT, qué token se
borra, que el mismo aviso vaya al navegador y al iPhone, el tracker y el alta y baja del dispositivo.

Offline, con APNs falso y una base en memoria: nada sale a la red. `python test_apns.py`; sale con
código 1 si algo falla.
"""

import asyncio
import base64
import json
import logging
import os
import sys
from types import SimpleNamespace
from uuid import uuid4

os.environ.setdefault("SUPABASE_URL", "https://dummy.supabase.co")
os.environ.setdefault("SUPABASE_PUBLISHABLE_KEY", "dummy-key")
for v in ("APNS_KEY", "APNS_KEY_PATH", "APNS_KEY_ID"):
    os.environ.pop(v, None)

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature
from pydantic import ValidationError

import src.controllers.cuidado as cuidado
import src.services.apns as apns
import src.services.avisos as avisos
import src.services.seguidores as sg
from src.config import settings
from src.controllers.cuidado import PushController
from src.models.social import BajaApnsIn, DispositivoApnsIn
from src.services.avisos import armar_aviso, armar_aviso_respuesta_plan
from src.supabase_client import SupabaseManager

resultados = []


def check(label, condition):
    print(f"{'✅' if condition else '❌'} {label}")
    resultados.append(bool(condition))


def falla(fn, *tipos):
    try:
        fn()
    except tipos or (Exception,):
        return True
    return False


def b64d(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


TOK_A = "a1" * 32  # 64 hex
TOK_B = "b2" * 32
TOK_C = "c3" * 40  # más largo: Apple avisa que pueden crecer

# --- lo puro ----------------------------------------------------------------------------------------
check("un token hex de 64 se acepta tal cual", apns.normalizar_token(TOK_A) == TOK_A)
check("en mayúsculas, con espacios o con <>, se normaliza", apns.normalizar_token(f"<{TOK_A.upper()[:32]} {TOK_A.upper()[32:]}>") == TOK_A)
check("más largo que 64 también (hasta 200)", apns.normalizar_token(TOK_C) == TOK_C and apns.normalizar_token("a" * 202) is None)
check("corto, vacío o no hex, no", apns.normalizar_token("abc") is None and apns.normalizar_token("") is None and apns.normalizar_token(None) is None and apns.normalizar_token("z" * 64) is None)

check("410 es un token muerto", apns.es_token_muerto(410, "Unregistered") and apns.es_token_muerto(410, None))
check("BadDeviceToken y DeviceTokenNotForTopic también", apns.es_token_muerto(400, "BadDeviceToken") and apns.es_token_muerto(400, "DeviceTokenNotForTopic"))
check("un 400 por otra cosa, un 429 o un 500, no", not apns.es_token_muerto(400, "PayloadTooLarge") and not apns.es_token_muerto(429, "TooManyRequests") and not apns.es_token_muerto(500, None))
check("ni un problema del JWT (es nuestro, no del token)", not apns.es_token_muerto(403, "ExpiredProviderToken"))

aviso = armar_aviso("comentario", "Ana María", texto="¡Qué lindo vuelo!")
p = apns.armar_payload(aviso)
check("el mismo título y cuerpo que el push web", p["aps"]["alert"] == {"title": aviso["titulo"], "body": aviso["cuerpo"]})
check("la url de la web aparte, para que la app abra la pantalla", p["url"] == "/dashboard/pilotos/actividad")
check("la etiqueta agrupa (thread-id) y suena", p["aps"]["thread-id"] == "vector-comentario" and p["aps"]["sound"] == "default")
check("y no lleva nada más que el aviso (invariante 14)", set(p) == {"aps", "url"} and set(p["aps"]) == {"alert", "sound", "thread-id"})
plan = armar_aviso_respuesta_plan("p-1", matricula="LV-ABC", salida="SADF", destino="SADM", clasificacion="aceptado", oficina="ARO Ezeiza", resumen="ok")
check("la respuesta de un plan lleva la url del plan", apns.armar_payload(plan)["url"] == "/dashboard/plan-de-vuelo/p-1")
check("un aviso sin cuerpo no manda un cuerpo vacío", "body" not in apns.armar_payload({"titulo": "Hola", "cuerpo": ""})["aps"]["alert"])

h = apns.encabezados(aviso, "JWT", "ar.vectoraero.ios", ahora=1_000_000)
check("los encabezados: bearer, topic, alerta, prioridad 10 y vence en un día",
      h["authorization"] == "bearer JWT" and h["apns-topic"] == "ar.vectoraero.ios" and h["apns-push-type"] == "alert" and h["apns-priority"] == "10" and h["apns-expiration"] == str(1_000_000 + 86400))
check("apns-collapse-id es la etiqueta: el aviso nuevo reemplaza al viejo", h["apns-collapse-id"] == "vector-comentario")
largo = apns.encabezados({"titulo": "x", "etiqueta": "ñ" * 50}, "J", "t")["apns-collapse-id"]
check("recortada a 64 bytes sin cortar una letra", len(largo.encode()) <= 64 and largo == "ñ" * 32)
check("sin etiqueta no hay collapse-id", "apns-collapse-id" not in apns.encabezados({"titulo": "x"}, "J", "t"))

# --- el JWT -----------------------------------------------------------------------------------------
clave = ec.generate_private_key(ec.SECP256R1())
pem = clave.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
jwt = apns.firmar_jwt(pem, "KEY1234567", "73D7XMRQAB", 1_700_000_000)
cab, cuerpo, firma = jwt.split(".")
check("cabecera ES256 con el id de la clave", json.loads(b64d(cab)) == {"alg": "ES256", "kid": "KEY1234567"})
check("cuerpo con el equipo y la hora", json.loads(b64d(cuerpo)) == {"iss": "73D7XMRQAB", "iat": 1_700_000_000})
crudo = b64d(firma)
try:
    clave.public_key().verify(encode_dss_signature(int.from_bytes(crudo[:32], "big"), int.from_bytes(crudo[32:], "big")), f"{cab}.{cuerpo}".encode(), ec.ECDSA(hashes.SHA256()))
    verifica = True
except Exception:
    verifica = False
check("la firma es r||s de 64 bytes y verifica con la clave pública", len(crudo) == 64 and verifica)
rsa_pem = b"-----BEGIN PRIVATE KEY-----\nMIIB\n-----END PRIVATE KEY-----\n"
check("una clave que no es P-256 no firma", falla(lambda: apns.firmar_jwt(rsa_pem, "K", "T", 1)))

# --- sin variables: nada ------------------------------------------------------------------------------
check("sin APNS_KEY ni APNS_KEY_ID no está configurado", not apns.configurado())


class Explota:
    def table(self, _n):
        raise AssertionError("no debería leer la base")


check("sin configurar no lee la base ni manda", apns.enviar_a_usuarios(["u1"], aviso, Explota()) == 0 and apns.usuarios_con_dispositivo(Explota()) == set())
check("ni con dispositivos en la mano", apns.mandar_a([{"id": "d", "token": TOK_A, "entorno": "sandbox"}], aviso, lambda i: None) == 0)

# Con la clave en la variable, en una línea con \n, como va en el .env.
settings.apns_key = pem.decode().replace("\n", "\\n")
settings.apns_key_id = "KEY1234567"
apns.olvidar_jwt()
check("con la clave y su id, configurado (equipo y bundle por defecto)", apns.configurado() and settings.apns_team_id == "73D7XMRQAB" and settings.apns_topic == "ar.vectoraero.ios")
j1 = apns.token_proveedor(ahora=2_000_000)
check("el JWT se firma con la clave del .env", json.loads(b64d(j1.split(".")[1]))["iat"] == 2_000_000)
check("y se reusa 50 minutos", apns.token_proveedor(ahora=2_000_000 + 49 * 60) == j1)
check("después se firma otro", apns.token_proveedor(ahora=2_000_000 + 51 * 60) != j1)
apns.olvidar_jwt()

# --- mandar, con APNs falso ----------------------------------------------------------------------------
pedidos = []
respuestas = {}


def apns_falso(url, headers, cuerpo):
    pedidos.append((url, headers, json.loads(cuerpo)))
    r = respuestas.get(url.rsplit("/", 1)[-1], (200, None))
    if isinstance(r, Exception):
        raise r
    return r


registro = []


class Atrapa(logging.Handler):
    def emit(self, record):
        registro.append(record.getMessage())


logging.getLogger("src.services.apns").addHandler(Atrapa())
logging.getLogger("src.services.apns").setLevel(logging.DEBUG)

TOK_D, TOK_E, TOK_F = "d4" * 32, "e5" * 32, "f6" * 32
disp = [
    {"id": "1", "token": TOK_A, "entorno": "sandbox", "bundle": "ar.vectoraero.ios"},
    {"id": "2", "token": TOK_B, "entorno": "produccion", "bundle": "ar.vectoraero.ios"},
    {"id": "3", "token": TOK_C, "entorno": "produccion", "bundle": "otra.app"},
    {"id": "4", "token": TOK_D, "entorno": "produccion"},
    {"id": "5", "token": TOK_E, "entorno": "sandbox"},
    {"id": "6", "token": TOK_F, "entorno": "produccion"},
]
respuestas.update({TOK_D: (410, "Unregistered"), TOK_E: (400, "BadDeviceToken"), TOK_F: RuntimeError(f"se cortó https://api.push.apple.com/3/device/{TOK_F}")})
borrados = []
n = apns.mandar_a(disp, aviso, borrados.append, enviar=apns_falso, ahora=3_000_000)
check("salen los que APNs aceptó (A y B)", n == 2)
check("sandbox al host de desarrollo, producción al de verdad", pedidos[0][0] == f"https://api.sandbox.push.apple.com/3/device/{TOK_A}" and pedidos[1][0] == f"https://api.push.apple.com/3/device/{TOK_B}")
check("el de otra app no se toca", not [p for p in pedidos if TOK_C in p[0]])
check("los muertos (410 y BadDeviceToken) se borran; el que no contestó, no", sorted(borrados) == ["4", "5"])
check("a todos les llega el mismo cuerpo", all(p[2] == apns.armar_payload(aviso) for p in pedidos))
check("nunca se loguea un token entero", registro and not [m for m in registro for t in (TOK_A, TOK_B, TOK_D, TOK_E, TOK_F) if t in m])
check("ni el mensaje de la excepción (trae la URL con el token)", not [m for m in registro if "se cortó" in m])

pedidos.clear()
borrados.clear()
respuestas.clear()
respuestas[TOK_A] = (403, "ExpiredProviderToken")
apns.token_proveedor(ahora=3_000_000)
check("un JWT vencido no borra el token…", apns.mandar_a(disp[:1], aviso, borrados.append, enviar=apns_falso, ahora=3_000_000) == 0 and borrados == [])
check("…y el próximo aviso firma uno nuevo", apns._jwt["valor"] is None)
respuestas.clear()

settings.apns_key = "no es una clave"
apns.olvidar_jwt()
check("una clave mal pegada no rompe: no manda nada", apns.mandar_a(disp[:1], aviso, borrados.append, enviar=apns_falso) == 0)
settings.apns_key = pem.decode().replace("\n", "\\n")
apns.olvidar_jwt()


# --- una base en memoria ---------------------------------------------------------------------------------
class Resp:
    def __init__(self, data):
        self.data = data


class Consulta:
    def __init__(self, base, nombre):
        self.base, self.nombre, self.accion, self.fila, self.filtros = base, nombre, "select", None, []

    def select(self, *_a, **_k):
        return self

    def eq(self, c, v):
        self.filtros.append(lambda r: r.get(c) == v)
        return self

    def neq(self, c, v):
        self.filtros.append(lambda r: r.get(c) != v)
        return self

    def in_(self, c, vs):
        self.filtros.append(lambda r: r.get(c) in vs)
        return self

    def delete(self):
        self.accion = "delete"
        return self

    def upsert(self, fila, on_conflict):
        self.accion, self.fila, self.conflicto = "upsert", fila, on_conflict
        return self

    def execute(self):
        filas = self.base.t.setdefault(self.nombre, [])
        if self.accion == "upsert":
            hay = [r for r in filas if r[self.conflicto] == self.fila[self.conflicto]]
            if hay:
                hay[0].update(self.fila)
                return Resp([dict(hay[0])])
            filas.append({"id": str(uuid4()), **self.fila})
            return Resp([dict(filas[-1])])
        hay = [r for r in filas if all(f(r) for f in self.filtros)]
        if self.accion == "delete":
            self.base.t[self.nombre] = [r for r in filas if r not in hay]
        return Resp([dict(r) for r in hay])


class Base:
    def __init__(self):
        self.t = {"dispositivos_apns": [], "suscripciones_push": [], "tracker_suscripciones": [], "seguidores": [], "seguimiento_seguidores": [], "seguimientos_en_vivo": []}

    def table(self, nombre):
        return Consulta(self, nombre)


base = Base()
SupabaseManager.get_service_client = staticmethod(lambda: base)
cuidado._fabrica = lambda token: (lambda: base)
apns._enviar_http2 = apns_falso  # el envío "de verdad" de los módulos, sin red

FEDE, ANA = str(uuid4()), str(uuid4())


def pedido(uid):
    return SimpleNamespace(headers={"Authorization": "Bearer x"}, state=SimpleNamespace(user=SimpleNamespace(id=uid)))


def correr(fn, *a):
    return asyncio.run(fn(None, *a))


# --- el alta y la baja ------------------------------------------------------------------------------------
check("el modelo normaliza el token y exige el entorno", DispositivoApnsIn(token=TOK_A.upper(), entorno="sandbox").token == TOK_A
      and falla(lambda: DispositivoApnsIn(token=TOK_A, entorno="desarrollo"), ValidationError)
      and falla(lambda: DispositivoApnsIn(token="xyz", entorno="sandbox"), ValidationError)
      and falla(lambda: DispositivoApnsIn(token=TOK_A, entorno="sandbox", bundle="a/b"), ValidationError))
r = correr(PushController.registrar_dispositivo.fn, pedido(FEDE), DispositivoApnsIn(token=TOK_A, entorno="sandbox"))
check("registrar guarda el dispositivo a nombre de quien pide y dice si APNs está activo", r == {"ok": True, "activos": True}
      and [(d["user_id"], d["token"], d["entorno"], d["bundle"]) for d in base.t["dispositivos_apns"]] == [(FEDE, TOK_A, "sandbox", "ar.vectoraero.ios")])
visto = base.t["dispositivos_apns"][0]["last_seen_at"]
correr(PushController.registrar_dispositivo.fn, pedido(FEDE), DispositivoApnsIn(token=TOK_A, entorno="sandbox"))
check("registrarlo de nuevo no lo duplica", len(base.t["dispositivos_apns"]) == 1 and base.t["dispositivos_apns"][0]["last_seen_at"] >= visto)
correr(PushController.registrar_dispositivo.fn, pedido(ANA), DispositivoApnsIn(token=TOK_A, entorno="sandbox"))
check("si en ese iPhone entra otra cuenta, el token pasa a ésa", [(d["user_id"], d["token"]) for d in base.t["dispositivos_apns"]] == [(ANA, TOK_A)])
correr(PushController.registrar_dispositivo.fn, pedido(FEDE), DispositivoApnsIn(token=TOK_B, entorno="produccion"))
correr(PushController.dar_de_baja_dispositivo.fn, pedido(FEDE), BajaApnsIn(token=TOK_A))
check("la baja de otro no borra el token ajeno", sorted(d["token"] for d in base.t["dispositivos_apns"]) == sorted([TOK_A, TOK_B]))
correr(PushController.dar_de_baja_dispositivo.fn, pedido(ANA), BajaApnsIn(token=TOK_A))
check("la propia, sí", [d["token"] for d in base.t["dispositivos_apns"]] == [TOK_B])

# --- el mismo aviso por los dos canales ---------------------------------------------------------------------
web = []
avisos.avisos_configurados = lambda: True
avisos.mandar_a = lambda subs, av, borrar: web.append((len(subs), av["titulo"])) or len(subs)
base.t["suscripciones_push"].append({"id": "w1", "user_id": FEDE, "endpoint": "https://push.example/1", "p256dh": "k", "auth": "a"})
pedidos.clear()
avisos.enviar_ahora(FEDE, aviso)
check("enviar_ahora manda al navegador y al iPhone, con el mismo título", web == [(1, aviso["titulo"])] and len(pedidos) == 1 and pedidos[0][2]["aps"]["alert"]["title"] == aviso["titulo"] and TOK_B in pedidos[0][0])
web.clear()
pedidos.clear()
avisos.mandar_a = lambda *a: (_ for _ in ()).throw(RuntimeError("el push web se cayó"))
avisos.enviar_ahora(FEDE, aviso)
check("si el push web falla, el iPhone recibe igual", len(pedidos) == 1)
pedidos.clear()
avisos.avisos_configurados = lambda: False
check("sin VAPID pero con APNs, en_segundo_plano corre igual", avisos.algun_canal_configurado())
avisos.enviar_ahora(FEDE, aviso)
check("y el aviso sale sólo por APNs", len(pedidos) == 1 and web == [])
pedidos.clear()
respuestas[TOK_B] = (410, "Unregistered")
avisos.enviar_ahora(FEDE, aviso)
check("un iPhone que APNs da por muerto se borra de la base", base.t["dispositivos_apns"] == [])
respuestas.clear()

# --- el tracker: a quien sigue, también en el iPhone --------------------------------------------------------
pedidos.clear()
base.t["dispositivos_apns"].append({"id": "dA", "user_id": ANA, "token": TOK_A, "entorno": "produccion", "bundle": "ar.vectoraero.ios"})
compartido = sg.armar_aviso_compartido({"nombre": "Federico", "token": "t" * 40, "puntos": [], "salida_prevista": None})
check("compartió un vuelo: le llega a su iPhone aunque no tenga el tracker prendido en el navegador", sg._mandar(base, [ANA], compartido) == 1 and pedidos[-1][2]["url"] == f"/vuelo/{'t' * 40}")
base.t["seguidores"].append({"id": "fila-ana", "seguidor_id": ANA})
base.t["seguimiento_seguidores"].append({"seguimiento_id": "v1", "seguidor_fila_id": "fila-ana"})
base.t["seguimientos_en_vivo"].append({"id": "v1", "terminado_at": None, "aviso_aterrizaje_at": None})


class ConNull(Consulta):
    def is_(self, c, v):
        self.filtros.append(lambda r: r.get(c) is None)
        return self


base.table = lambda nombre: ConNull(base, nombre)
check("el barrido del tracker mira los vuelos asignados a quien tiene la app", sg.ids_de_seguimientos_con_seguidores(base) == ["v1"])
settings.apns_key = None
check("sin APNs, no (y no lee los dispositivos)", sg.ids_de_seguimientos_con_seguidores(base) == [])

ok = all(resultados)
print(f"\n{sum(resultados)}/{len(resultados)} checks pasaron")
sys.exit(0 if ok else 1)
