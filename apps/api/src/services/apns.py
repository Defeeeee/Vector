"""
Los avisos push nativos de la app de iOS (APNs, migración 061): lo mismo que el push web, al iPhone.

- **Mismo aviso, otro canal.** No decide qué avisar ni qué dice: recibe el diccionario que arman
  `armar_aviso`, `armar_aviso_respuesta_plan`, `armar_aviso_tracker`… (`titulo`, `cuerpo`, `url`,
  `etiqueta`) y lo pasa al formato de Apple (`armar_payload`). La `url` es la de la web; la app la
  traduce a su pantalla (`Atajos.pedido(paraAviso:)` en `apps/ios`). Nunca datos de la bitácora
  (invariante 14): no hay nada acá que no esté ya en el push web.
- **HTTP/2 contra `api.push.apple.com`** (o `api.sandbox.push.apple.com` para la app instalada desde
  Xcode), con un JWT ES256 firmado con la clave .p8 (`APNS_KEY_PATH` o `APNS_KEY`, `APNS_KEY_ID`,
  `APNS_TEAM_ID`). El JWT se reusa 50 minutos: Apple lo acepta hasta una hora y rechaza renovarlo más
  de una vez cada 20. La conexión también se reusa: Apple pide no abrir una por aviso.
- **Sin la clave o su id no se manda nada** y no se lee la base: todo lo demás anda igual, como sin
  VAPID (`configurado`).
- **Un token muerto se borra**: 410, `BadDeviceToken`, `Unregistered` o `DeviceTokenNotForTopic`
  (`es_token_muerto`). La app lo vuelve a registrar en el próximo arranque si sigue viva.
- **Nunca se loguea el token entero ni la clave**: los primeros 8 caracteres alcanzan para
  reconocerlo, y de una excepción sólo el tipo (la de httpx trae la URL, que lleva el token).

Lo puro (`armar_payload`, `encabezados`, `firmar_jwt`, `es_token_muerto`, `normalizar_token`) y
`mandar_a` con un `enviar` falso se prueban sin red en `test_apns.py`.
"""

from __future__ import annotations

import base64
import json
import logging
import re
import threading
import time
from typing import Any, Callable, Dict, Iterable, List, Optional, Set, Tuple


log = logging.getLogger(__name__)

HOSTS = {
    "produccion": "https://api.push.apple.com",
    "sandbox": "https://api.sandbox.push.apple.com",
}
ENTORNOS = tuple(HOSTS)

#: Lo mismo que el push web (`avisos.TTL_SEGUNDOS`): un "te aplaudieron" de hace una semana no le
#: sirve a nadie. Repetido acá para no importar `avisos`, que importa este módulo.
TTL_SEGUNDOS = 24 * 60 * 60

#: Cuánto se reusa el JWT del proveedor. Apple lo da por vencido a la hora y devuelve
#: `TooManyProviderTokenUpdates` si se renueva más de una vez cada 20 minutos.
VIGENCIA_JWT_S = 50 * 60

#: El device token en hexadecimal. Hoy son 64 caracteres, pero Apple avisa que puede crecer.
FORMA_TOKEN = re.compile(r"^[0-9a-f]{64,200}$")

#: Lo que APNs contesta cuando el token ya no sirve y no va a volver a servir.
RAZONES_MUERTAS = frozenset({"BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic", "ExpiredToken"})

#: `apns-collapse-id` acepta hasta 64 bytes.
LARGO_COLAPSO = 64

Enviar = Callable[[str, Dict[str, str], bytes], Tuple[int, Optional[str]]]


def _settings():
    """La configuración, recién cuando hace falta (como en `avisos.py`: el CI no tiene `.env`)."""
    from src.config import settings

    return settings


def configurado() -> bool:
    s = _settings()
    return bool((s.apns_key or s.apns_key_path) and s.apns_key_id and s.apns_team_id and s.apns_topic)


# --- lo puro -----------------------------------------------------------------------------------------

def normalizar_token(token: Optional[str]) -> Optional[str]:
    """El token tal como lo guarda la base (hex en minúsculas), o `None` si no tiene la forma."""
    limpio = re.sub(r"[\s<>]", "", token or "").lower()
    return limpio if FORMA_TOKEN.match(limpio) else None


def es_token_muerto(estado: Optional[int], razon: Optional[str]) -> bool:
    """410 (el token dejó de valer) o una razón que dice que nunca va a servir: se borra."""
    return estado == 410 or (razon or "") in RAZONES_MUERTAS


def armar_payload(aviso: Dict[str, str]) -> Dict[str, Any]:
    """
    El aviso en el formato de Apple: el mismo título y cuerpo que el push web, la etiqueta como
    `thread-id` (el centro de notificaciones agrupa los "te aplaudieron") y la `url` de la web aparte,
    para que la app abra la pantalla que corresponde.
    """
    alerta = {"title": aviso.get("titulo") or "Vector"}
    if aviso.get("cuerpo"):
        alerta["body"] = aviso["cuerpo"]
    aps: Dict[str, Any] = {"alert": alerta, "sound": "default"}
    if aviso.get("etiqueta"):
        aps["thread-id"] = aviso["etiqueta"]
    payload: Dict[str, Any] = {"aps": aps}
    if aviso.get("url"):
        payload["url"] = aviso["url"]
    return payload


def _colapso(etiqueta: str) -> str:
    return etiqueta.encode("utf-8")[:LARGO_COLAPSO].decode("utf-8", "ignore")


def encabezados(aviso: Dict[str, str], jwt: str, topic: str, ahora: Optional[float] = None) -> Dict[str, str]:
    """
    Los encabezados de un aviso. `apns-collapse-id` hace lo que el `tag` del push web: el aviso nuevo
    de la misma etiqueta reemplaza al anterior en vez de apilarse.
    """
    ahora = time.time() if ahora is None else ahora
    h = {
        "authorization": f"bearer {jwt}",
        "apns-topic": topic,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-expiration": str(int(ahora) + TTL_SEGUNDOS),
    }
    if aviso.get("etiqueta"):
        h["apns-collapse-id"] = _colapso(aviso["etiqueta"])
    return h


def _b64(datos: bytes) -> str:
    return base64.urlsafe_b64encode(datos).rstrip(b"=").decode("ascii")


def firmar_jwt(clave_pem: bytes, key_id: str, team_id: str, iat: int) -> str:
    """
    El token del proveedor: un JWT ES256 con `kid` (el id de la clave) e `iss` (el equipo). Firmado con
    `cryptography`, que ya está en requirements: no hace falta PyJWT para tres campos. ECDSA devuelve
    la firma en DER y JWS la pide como `r || s` de 32 bytes cada uno.
    """
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    clave = serialization.load_pem_private_key(clave_pem, password=None)
    if not isinstance(clave, ec.EllipticCurvePrivateKey):
        raise ValueError("La clave de APNs no es de curva elíptica (P-256)")
    cabecera = _b64(json.dumps({"alg": "ES256", "kid": key_id}, separators=(",", ":")).encode())
    cuerpo = _b64(json.dumps({"iss": team_id, "iat": int(iat)}, separators=(",", ":")).encode())
    firmado = f"{cabecera}.{cuerpo}"
    r, s = decode_dss_signature(clave.sign(firmado.encode("ascii"), ec.ECDSA(hashes.SHA256())))
    return f"{firmado}.{_b64(r.to_bytes(32, 'big') + s.to_bytes(32, 'big'))}"


# --- el JWT y la conexión, compartidos entre hilos ----------------------------------------------------

_candado_jwt = threading.Lock()
_jwt: Dict[str, Any] = {"valor": None, "iat": 0.0}

_candado_http = threading.Lock()
_cliente_http: Any = None


def _clave_pem() -> bytes:
    s = _settings()
    if s.apns_key:
        # En el .env la clave va en una línea, con los saltos como `\n`.
        return s.apns_key.replace("\\n", "\n").strip().encode("utf-8")
    with open(s.apns_key_path, "rb") as f:
        return f.read()


def token_proveedor(ahora: Optional[float] = None) -> str:
    """El JWT vigente, o uno nuevo si el que hay tiene más de 50 minutos."""
    ahora = time.time() if ahora is None else ahora
    with _candado_jwt:
        if _jwt["valor"] and ahora - _jwt["iat"] < VIGENCIA_JWT_S:
            return _jwt["valor"]
        s = _settings()
        _jwt["valor"] = firmar_jwt(_clave_pem(), s.apns_key_id, s.apns_team_id, int(ahora))
        _jwt["iat"] = ahora
        return _jwt["valor"]


def olvidar_jwt() -> None:
    """Apple dijo que el JWT no sirve (vencido o inválido): el próximo aviso firma uno nuevo."""
    with _candado_jwt:
        _jwt["valor"] = None
        _jwt["iat"] = 0.0


def _enviar_http2(url: str, headers: Dict[str, str], cuerpo: bytes) -> Tuple[int, Optional[str]]:
    """
    Un POST a APNs por HTTP/2 (APNs no habla HTTP/1.1), con la conexión reusada. De a uno: los avisos
    son pocos y así no hay dos hilos peleando por la misma conexión.
    """
    global _cliente_http
    import httpx

    with _candado_http:
        if _cliente_http is None:
            _cliente_http = httpx.Client(http2=True, timeout=10.0)
        r = _cliente_http.post(url, headers=headers, content=cuerpo)
    if r.status_code == 200:
        return 200, None
    try:
        razon = (r.json() or {}).get("reason")
    except ValueError:
        razon = None
    return r.status_code, razon


# --- mandar -----------------------------------------------------------------------------------------

def mandar_a(
    dispositivos: List[Dict[str, Any]],
    aviso: Dict[str, str],
    borrar: Callable[[str], None],
    *,
    enviar: Optional[Enviar] = None,
    ahora: Optional[float] = None,
) -> int:
    """
    Manda `aviso` a cada dispositivo (`id`, `token`, `entorno`, `bundle`), en este hilo, y devuelve
    cuántos salieron. Los que APNs dice que ya no existen se borran con `borrar(id)`. `enviar` es para
    los tests: sin él, va por HTTP/2 y sólo si las variables están.
    """
    if not dispositivos:
        return 0
    if enviar is None:
        if not configurado():
            return 0
        enviar = _enviar_http2
    topic = _settings().apns_topic
    try:
        jwt = token_proveedor(ahora)
    except Exception as exc:  # noqa: BLE001 — una clave mal pegada no tira abajo el push web
        log.warning("[apns] no pude firmar el token del proveedor: %s", type(exc).__name__)
        return 0
    cuerpo = json.dumps(armar_payload(aviso), ensure_ascii=False).encode("utf-8")
    cabeceras = encabezados(aviso, jwt, topic, ahora)
    enviados = 0
    for d in dispositivos:
        token = str(d.get("token") or "")
        host = HOSTS.get(str(d.get("entorno") or ""))
        if not host or not token or (d.get("bundle") and d["bundle"] != topic):
            continue
        try:
            estado, razon = enviar(f"{host}/3/device/{token}", cabeceras, cuerpo)
        except Exception as exc:  # noqa: BLE001 — un iPhone que no contesta no frena a los otros
            log.warning("[apns] no se pudo mandar a %s…: %s", token[:8], type(exc).__name__)
            continue
        if estado == 200:
            enviados += 1
        elif es_token_muerto(estado, razon):
            try:
                borrar(str(d["id"]))
            except Exception as exc:  # noqa: BLE001
                log.warning("[apns] no pude borrar el token muerto %s…: %s", token[:8], type(exc).__name__)
        else:
            if razon in ("ExpiredProviderToken", "InvalidProviderToken"):
                olvidar_jwt()
            log.warning("[apns] APNs contestó %s %s para %s…", estado, razon, token[:8])
    return enviados


def _servicio() -> Any:
    from src.supabase_client import SupabaseManager

    return SupabaseManager.get_service_client()


def dispositivos_de(cliente: Any, user_ids: Iterable[str]) -> List[Dict[str, Any]]:
    ids = sorted({str(u) for u in user_ids if u})
    if not ids:
        return []
    return cliente.table("dispositivos_apns").select("id,token,entorno,bundle").in_("user_id", ids).execute().data or []


def enviar_a_usuarios(user_ids: Iterable[str], aviso: Dict[str, str], cliente: Any = None) -> int:
    """
    Manda `aviso` a los iPhone de esas cuentas, en este hilo. Sin las variables de APNs ni siquiera
    lee la base. Devuelve cuántos salieron.
    """
    if not configurado():
        return 0
    ids = [u for u in user_ids if u]
    if not ids:
        return 0
    cliente = cliente or _servicio()
    return mandar_a(
        dispositivos_de(cliente, ids),
        aviso,
        lambda i: cliente.table("dispositivos_apns").delete().eq("id", i).execute(),
    )


def usuarios_con_dispositivo(cliente: Any) -> Set[str]:
    """Las cuentas con al menos un iPhone registrado (el barrido del tracker las mira). Vacío sin APNs."""
    if not configurado():
        return set()
    return {f["user_id"] for f in (cliente.table("dispositivos_apns").select("user_id").execute().data or []) if f.get("user_id")}
