"""
Avisos a quien mira el vuelo (migración 046): "Federico despegó de SADM", "Federico aterrizó en SRDL".

Quien abre `/seguir/<token>` (sin cuenta) puede pedir un push web en su navegador. Esto es lo
que hay detrás, y está partido a propósito:

- **Lo puro** (testeado en `test_avisos_seguimiento.py`): qué endpoints de push se aceptan
  (`endpoint_de_push_valido`), el texto de cada aviso (`armar_aviso_seguimiento`) y qué pasó
  desde la última vez que se miró este vuelo (`decidir`).
- **La plomería**: `barrer` (lo corre el grabador ADS-B cada ~30 s), `avisar_fin_manual` (lo llama
  el controlador cuando el piloto termina el vuelo a mano) y las lecturas de la base.

**Dónde corre la detección: en `grabador_adsb.py`**, no al leer el link. La familia puede no tener
la página abierta —de eso se trata un aviso—, así que no puede depender de que alguien consulte. El
grabador ya corre cada 10 s, ya habla con la base y ya lee ADS-B.

**Cada aviso sale una sola vez**, aunque el barrido corra seguido o dos procesos coincidan: antes de
mandar se "reserva" la columna (`aviso_despegue_at`, `aviso_aterrizaje_at`) con un update
condicional, y sólo manda quien la ganó. Es "como mucho una vez": si el proceso cae justo después de
reservar, ese aviso no sale; es preferible a mandarlo dos veces.

**A quienes siguen en Vector Tracker** (migración 056, `services/seguidores.py`) les llega lo mismo,
por cuenta y con un link a `/vuelo/<token>` del tracker, **sólo si el piloto les asignó ese vuelo**: el
barrido mira también los vuelos asignados a alguien que prendió los avisos, aunque nadie haya pedido
avisos del link.

Un aviso viejo no se manda (salvo el de "aterrizó sin ver dónde", que por definición se sabe tarde): si el despegue se detecta recién 20 minutos después (el link se abrió con
el avión ya en el aire, o el barrido estuvo parado), se anota sin avisar. Quien mira no necesita
enterarse tarde de algo que ya pasó.

**Nada de la bitácora ni la matrícula**: el nombre de pila (el mismo de lo público), el aeródromo de
la ruta y, sólo si el piloto prendió "Mostrar la matrícula", la matrícula en el cuerpo. Una
suscripción es una credencial para mandarle notificaciones a un navegador: se guarda sólo con
service role y no sale por ninguna API.
"""

from __future__ import annotations

import logging
import time
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
from urllib.parse import urlsplit

from pydantic import BaseModel, field_validator

from src.services import apns
from src.services.avisos import avisos_configurados, mandar_a
from src.services.seguidores import armar_aviso_tracker, enviar_a_asignados, ids_de_seguimientos_con_seguidores
from src.services.seguimientos import (
    ADSB_PRIMERAS,
    ADSB_ULTIMAS,
    CADENA_MAXIMA_ATRAS,
    _en_aire,
    _fecha,
    _muestras_del_seguimiento,
    candidatos_a_tramo_anterior,
    estado_de,
    evaluar_vuelo,
    fin_del_tramo,
    hubo_vuelo,
    matricula_para_adsb,
    unir_filas_adsb,
    ventana_adsb,
)

log = logging.getLogger(__name__)

#: Cuántos navegadores pueden pedir avisos de un mismo vuelo. Una familia, no un grupo de WhatsApp
#: de media ciudad: acota lo que cualquiera con el link puede escribir en la base.
TOPE_SUSCRIPCIONES = 30
#: Un aviso de algo que pasó hace más que esto no se manda (se anota, sin avisar).
AVISO_VIGENTE = timedelta(minutes=20)
#: Cada cuánto el grabador mira los vuelos con avisos pedidos.
BARRIDO_CADA_S = 30

#: Los servicios de push de los navegadores. El `endpoint` lo escribe quien llama a un endpoint
#: público, y el backend le hace un POST: sin esta lista serviría para pegarle a cualquier URL.
#: Se compara el host entero (o su sufijo, con el punto) y se exige https y el puerto 443.
HOSTS_DE_PUSH_EXACTOS = frozenset(
    {
        "fcm.googleapis.com",  # Chrome, Edge, Brave, Opera, Samsung Internet
        "updates.push.services.mozilla.com",  # Firefox
        "web.push.apple.com",  # Safari / Vector instalada en iOS
    }
)
HOSTS_DE_PUSH_SUFIJOS = (
    ".push.apple.com",
    ".notify.windows.com",  # WNS (Edge viejo)
    ".push.services.mozilla.com",
)


def endpoint_de_push_valido(endpoint: Any) -> bool:
    """¿Es la URL de un servicio de push conocido? https, sin usuario, puerto 443, host de la lista."""
    if not isinstance(endpoint, str) or len(endpoint) > 1000 or endpoint != endpoint.strip():
        return False
    try:
        partes = urlsplit(endpoint)
        puerto = partes.port
    except ValueError:
        return False
    host = (partes.hostname or "").lower()
    if partes.scheme != "https" or partes.username or partes.password or puerto not in (None, 443):
        return False
    if not host or not partes.path.strip("/"):
        return False
    return host in HOSTS_DE_PUSH_EXACTOS or any(host.endswith(s) for s in HOSTS_DE_PUSH_SUFIJOS)


class ClavesAviso(BaseModel):
    p256dh: str
    auth: str

    @field_validator("p256dh", "auth")
    @classmethod
    def _clave(cls, valor: str) -> str:
        limpio = (valor or "").strip()
        # base64url: lo que devuelve `PushSubscription.toJSON()`.
        if not (1 <= len(limpio) <= 200) or not all(c.isalnum() or c in "-_=" for c in limpio):
            raise ValueError("Suscripción inválida.")
        return limpio


class SuscripcionAvisoIn(BaseModel):
    """Lo que devuelve `PushManager.subscribe()` en el navegador, tal cual."""

    endpoint: str
    keys: ClavesAviso

    @field_validator("endpoint")
    @classmethod
    def _endpoint(cls, valor: str) -> str:
        if not endpoint_de_push_valido(valor):
            raise ValueError("Suscripción inválida.")
        return valor


class BajaAvisoIn(BaseModel):
    endpoint: str

    @field_validator("endpoint")
    @classmethod
    def _endpoint(cls, valor: str) -> str:
        if not endpoint_de_push_valido(valor):
            raise ValueError("Suscripción inválida.")
        return valor


# --- el texto ------------------------------------------------------------------------------

def _codigo_de(punto: Any) -> str:
    """El código (o el nombre) de un punto `[lat, lon, codigo, nombre]`, o `""`."""
    if not isinstance(punto, (list, tuple)):
        return ""
    for i in (2, 3):
        if len(punto) > i and isinstance(punto[i], str) and punto[i].strip():
            return " ".join(punto[i].split())[:40]
    return ""


def armar_aviso_seguimiento(evento: str, fila: Dict[str, Any]) -> Dict[str, str]:
    """
    El aviso para mostrar (`titulo`, `cuerpo`, `url`, `etiqueta`). `evento` es `despegue`,
    `aterrizaje` o `fin` (el piloto terminó el vuelo a mano). Sale de la fila del seguimiento y
    **nunca lleva la matrícula** salvo que el piloto haya prendido `mostrar_matricula`.
    """
    nombre = " ".join(str(fila.get("nombre") or "").split())[:40] or "Un piloto"
    puntos = fila.get("puntos") if isinstance(fila.get("puntos"), list) else []
    origen = _codigo_de(puntos[0]) if puntos else ""
    if evento == "despegue":
        titulo = f"{nombre} despegó de {origen}" if origen else f"{nombre} despegó"
        cuerpo = "Seguí el vuelo en vivo."
    elif evento == "aterrizaje":
        # Migración 057: el aviso dice dónde aterrizó de verdad (cualquier aeródromo), no el destino cargado.
        # Si no se vio dónde (el avión reapareció en el aire después de un corte), lo dice sin inventar.
        lugar = fila.get("aterrizo_en") if isinstance(fila.get("aterrizo_en"), dict) else {}
        donde = " ".join(str(lugar.get("nombre") or lugar.get("codigo") or "").split())[:40]
        titulo = f"{nombre} aterrizó en {donde}" if donde else f"{nombre} aterrizó"
        cuerpo = "No se vio dónde: estaba fuera de la cobertura." if fila.get("aterrizo_sin_ver") and not donde else "El seguimiento terminó."
    elif evento == "fin":
        titulo = f"{nombre} terminó el vuelo"
        cuerpo = "El seguimiento terminó."
    else:
        raise ValueError(f"Evento de aviso desconocido: {evento}")
    matricula = " ".join(str(fila.get("avion_matricula") or "").split())[:12]
    if fila.get("mostrar_matricula") and matricula:
        cuerpo = f"{matricula} · {cuerpo}"
    token = str(fila.get("token") or "")
    return {
        "titulo": titulo,
        "cuerpo": cuerpo,
        "url": f"/seguir/{token}",
        # Una etiqueta por evento: el de aterrizaje no tapa al de despegue que quizás no se vio.
        "etiqueta": f"vector-vuelo-{token[:12]}-{'despegue' if evento == 'despegue' else 'fin'}",
    }


# --- qué pasó ------------------------------------------------------------------------------

def decidir(fila: Dict[str, Any], adsb: Any, ahora: datetime) -> Dict[str, Any]:
    """
    Qué hay que hacer con un vuelo que tiene avisos pedidos. Puro: no toca la base.

    Devuelve:
    - `despego_at`: el despegue que se vio recién (la hora de la primera muestra en el aire) o `None`;
    - `reservar_despegue` / `enviar_despegue`: hay que reservar `aviso_despegue_at`; y mandarlo
      (si es reciente) o sólo anotarlo;
    - `aterrizo_at`, `aterrizo_en`, `aterrizo_sin_ver`: el aterrizaje que se detectó recién (hay que
      guardarlo, con el lugar, y terminar el vuelo);
    - `reservar_aterrizaje` / `enviar_aterrizaje`: lo mismo con `aviso_aterrizaje_at`.

    Cubre los tres casos: el vuelo sigue en curso (se evalúa con ADS-B y GPS); terminó por
    aterrizaje y nadie avisó todavía (lo terminó la lectura pública del link, que no manda
    avisos); y terminó a mano o venció (no se avisa: de lo manual se encarga el controlador).
    """
    nada: Dict[str, Any] = {
        "despego_at": None,
        "reservar_despegue": False,
        "enviar_despegue": False,
        "aterrizo_at": None,
        "aterrizo_en": None,
        "aterrizo_sin_ver": False,
        "reservar_aterrizaje": False,
        "enviar_aterrizaje": False,
    }
    if fila.get("aviso_aterrizaje_at"):
        return nada
    estado = estado_de(fila, ahora)
    aterrizo = _fecha(fila.get("aterrizo_at"))
    if estado == "vencido" or (estado == "terminado" and aterrizo is None):
        return nada

    salida = dict(nada)
    despego = _fecha(fila.get("despego_at"))
    muestras = _muestras_del_seguimiento(fila, adsb, ahora)
    if despego is None and hubo_vuelo(muestras):
        primera = next(m for m in muestras if _en_aire(m))
        despego = datetime.fromtimestamp(primera["t"], tz=timezone.utc)
        salida["despego_at"] = despego
    if estado == "en_vuelo" and aterrizo is None:
        ev = evaluar_vuelo(fila, adsb, ahora, muestras)
        aterrizo = ev["aterrizo_at"]
        salida["aterrizo_at"], salida["aterrizo_en"], salida["aterrizo_sin_ver"] = aterrizo, ev["aterrizo_en"], ev["aterrizo_sin_ver"]

    if despego is not None and not fila.get("aviso_despegue_at"):
        salida["reservar_despegue"] = True
        salida["enviar_despegue"] = ahora - despego <= AVISO_VIGENTE
    if aterrizo is not None:
        salida["reservar_aterrizaje"] = True
        # "Aterrizó sin ver dónde" se descubre tarde por definición (cuando el avión vuelve a aparecer en el aire,
        # más de 20 min después): la familia que esperaba la noticia la recibe igual.
        sin_ver = bool(salida["aterrizo_sin_ver"] or fila.get("aterrizo_sin_ver"))
        salida["enviar_aterrizaje"] = sin_ver or ahora - aterrizo <= AVISO_VIGENTE
    return salida


# --- la base --------------------------------------------------------------------------------

def leer_adsb(cliente: Any, fila: Dict[str, Any], ahora: datetime) -> List[Dict[str, Any]]:
    """
    Las posiciones ADS-B del avión en la ventana del seguimiento (`ventana_adsb`): las primeras y las
    últimas, para que un vuelo largo no pierda ni el principio ni lo más nuevo (PostgREST corta en
    1.000 filas). Es un respaldo: si la lectura falla, se sigue con lo del teléfono. La usan la
    lectura pública del link y el barrido de avisos.
    """
    ventana = ventana_adsb(fila, ahora)
    if ventana is None:
        return []
    matricula = matricula_para_adsb(fila.get("matricula_adsb"))
    columnas = "visto_at,lat,lon,altitud,velocidad,en_tierra"

    def _base():
        return (
            cliente.table("adsb_posiciones")
            .select(columnas)
            .eq("matricula", matricula)
            .gte("visto_at", ventana[0].isoformat())
            .lte("visto_at", ventana[1].isoformat())
        )

    try:
        primeras = _base().order("visto_at").limit(ADSB_PRIMERAS).execute().data or []
        ultimas = _base().order("visto_at", desc=True).limit(ADSB_ULTIMAS).execute().data or []
    except Exception:  # noqa: BLE001
        return []
    return unir_filas_adsb(primeras, ultimas)


#: Los que no tienen tramo anterior se vuelven a mirar cada tanto, no en cada lectura del link (la página
#: pregunta cada ~15 s): `{id del seguimiento: monotonic de la última vez}`.
_SIN_TRAMO_ANTERIOR: Dict[str, float] = {}
REVISAR_TRAMO_CADA_S = 60
_COLUMNAS_TRAMO = (
    "id,user_id,matricula_adsb,salida_prevista,created_at,terminado_at,vence_at,aterrizo_at,aterrizo_en,aterrizo_sin_ver,"
    "desde_tramo_at,puntos,ultima_lat,ultima_lon,ultima_alt_ft,ultima_gs_kt,ultima_track,ultima_at,recorrido"
)


def resolver_tramo_anterior(cliente: Any, fila: Dict[str, Any], ahora: datetime) -> Dict[str, Any]:
    """
    Tramos encadenados (migración 057): si el **mismo piloto** compartió antes **el mismo avión** (hasta 12 h
    antes de la salida de éste) y ese seguimiento ya terminó, la ventana de ADS-B de éste empieza donde terminó
    aquél (`desde_tramo_at`, que se guarda una sola vez) y no 30 min antes de su salida: así el vuelo que salió
    antes de lo previsto, o desde otro aeródromo, no se descarta. Sin tramo anterior la fila queda igual. Es un
    mejor esfuerzo: si algo falla, se sigue con la ventana de siempre. Devuelve la fila, con `desde_tramo_at`
    si lo encontró.
    """
    if fila.get("desde_tramo_at") or not fila.get("salida_prevista") or not matricula_para_adsb(fila.get("matricula_adsb")):
        return fila
    sid, uid = fila.get("id"), fila.get("user_id")
    if not sid or not uid or estado_de(fila, ahora) != "en_vuelo":
        return fila
    ultima = _SIN_TRAMO_ANTERIOR.get(str(sid))
    if ultima is not None and time.monotonic() - ultima < REVISAR_TRAMO_CADA_S:
        return fila
    try:
        salida = _fecha(fila["salida_prevista"])
        candidatos = (
            cliente.table("seguimientos_en_vivo")
            .select(_COLUMNAS_TRAMO)
            .eq("user_id", uid)
            .eq("matricula_adsb", fila["matricula_adsb"])
            .gte("salida_prevista", (salida - CADENA_MAXIMA_ATRAS).isoformat())
            .lte("salida_prevista", salida.isoformat())
            .order("salida_prevista", desc=True)
            .limit(5)
            .execute()
            .data
            or []
        )
        for previo in candidatos_a_tramo_anterior(fila, candidatos)[:3]:
            fin = fin_del_tramo(previo, leer_adsb(cliente, previo, ahora), ahora)
            if fin is None:
                continue
            marca = fin.isoformat()
            cliente.table("seguimientos_en_vivo").update({"desde_tramo_at": marca}).eq("id", sid).is_("desde_tramo_at", "null").execute()
            _SIN_TRAMO_ANTERIOR.pop(str(sid), None)
            return {**fila, "desde_tramo_at": marca}
    except Exception as exc:  # noqa: BLE001 — sin tramo anterior se sigue como siempre
        log.warning("[avisos-vuelo] no pude buscar el tramo anterior de %s: %r", str(sid)[:8], exc)
    if len(_SIN_TRAMO_ANTERIOR) > 500:
        _SIN_TRAMO_ANTERIOR.clear()
    _SIN_TRAMO_ANTERIOR[str(sid)] = time.monotonic()
    return fila


_COLUMNAS = (
    "id,user_id,desde_tramo_at,aterrizo_en,aterrizo_sin_ver,ruta,token,nombre,puntos,created_at,vence_at,terminado_at,ultima_lat,ultima_lon,ultima_alt_ft,ultima_gs_kt,ultima_track,ultima_at,recorrido,"
    "matricula_adsb,salida_prevista,aterrizo_at,despego_at,aviso_despegue_at,aviso_aterrizaje_at,"
    "mostrar_matricula,avion_matricula"
)


def _enviar(cliente: Any, seguimiento_id: str, aviso: Dict[str, str]) -> int:
    subs = (
        cliente.table("seguimientos_avisos").select("id,endpoint,p256dh,auth").eq("seguimiento_id", seguimiento_id).execute().data
        or []
    )
    return mandar_a(subs, aviso, lambda i: cliente.table("seguimientos_avisos").delete().eq("id", i).execute())


def _enviar_a_seguidores(cliente: Any, fila: Dict[str, Any], evento: str) -> None:
    """
    Lo mismo, a quienes ven este vuelo en el tracker (migración 056, los que el piloto asignó): un
    push por cuenta, con el mismo texto y un link al tracker. Una falla acá nunca tira abajo el
    aviso del link.
    """
    try:
        enviar_a_asignados(cliente, str(fila["id"]), armar_aviso_tracker(evento, fila))
    except Exception as exc:  # noqa: BLE001
        log.warning("[avisos-vuelo] falló el aviso a seguidores de %s: %r", str(fila.get("id"))[:8], exc)


def _reservar(cliente: Any, seguimiento_id: str, cambios: Dict[str, Any], columna: str) -> bool:
    """Reserva un aviso: sólo el que escribe `columna` estando vacía lo manda."""
    r = cliente.table("seguimientos_en_vivo").update(cambios).eq("id", seguimiento_id).is_(columna, "null").execute()
    return bool(r.data)


def atender(cliente: Any, fila: Dict[str, Any], ahora: datetime) -> List[str]:
    """Mira un vuelo con avisos pedidos, guarda lo que pasó y manda lo que corresponda. Devuelve los eventos enviados."""
    fila = resolver_tramo_anterior(cliente, fila, ahora)
    adsb = leer_adsb(cliente, fila, ahora)
    d = decidir(fila, adsb, ahora)
    enviados: List[str] = []
    sid = fila["id"]
    ahora_iso = ahora.isoformat()
    if d["reservar_despegue"]:
        cambios = {"aviso_despegue_at": ahora_iso}
        if d["despego_at"] is not None:
            cambios["despego_at"] = d["despego_at"].isoformat()
        if _reservar(cliente, sid, cambios, "aviso_despegue_at") and d["enviar_despegue"]:
            _enviar(cliente, sid, armar_aviso_seguimiento("despegue", fila))
            _enviar_a_seguidores(cliente, fila, "despegue")
            enviados.append("despegue")
    elif d["despego_at"] is not None:
        cliente.table("seguimientos_en_vivo").update({"despego_at": d["despego_at"].isoformat()}).eq("id", sid).execute()
    if d["aterrizo_at"] is not None:
        marca = d["aterrizo_at"].isoformat()
        # Si la lectura pública del link ya lo terminó, no se pisa: el aviso sale igual abajo.
        cliente.table("seguimientos_en_vivo").update(
            {"terminado_at": marca, "aterrizo_at": marca, "aterrizo_en": d["aterrizo_en"], "aterrizo_sin_ver": d["aterrizo_sin_ver"]}
        ).eq("id", sid).is_(
            "terminado_at", "null"
        ).execute()
    if d["reservar_aterrizaje"] and _reservar(cliente, sid, {"aviso_aterrizaje_at": ahora_iso}, "aviso_aterrizaje_at") and d["enviar_aterrizaje"]:
        # El lugar: el que se detectó recién o el que ya guardó la lectura pública del link.
        con_lugar = (
            {**fila, "aterrizo_en": d["aterrizo_en"], "aterrizo_sin_ver": d["aterrizo_sin_ver"]} if d["aterrizo_at"] is not None else fila
        )
        _enviar(cliente, sid, armar_aviso_seguimiento("aterrizaje", con_lugar))
        _enviar_a_seguidores(cliente, con_lugar, "aterrizaje")
        enviados.append("aterrizaje")
    return enviados


def barrer(cliente: Any, ahora: Optional[datetime] = None) -> int:
    """
    Una vuelta de avisos: los vuelos que tienen suscripciones y todavía no avisaron el aterrizaje.
    Una falla en un vuelo no frena a los demás. Devuelve cuántos avisos salieron.
    """
    # Con VAPID o con APNs (los seguidores del tracker con la app de iOS, migración 061).
    if not (avisos_configurados() or apns.configurado()):
        return 0
    ahora = ahora or datetime.now(timezone.utc)
    ids = {s["seguimiento_id"] for s in (cliente.table("seguimientos_avisos").select("seguimiento_id").execute().data or [])}
    # Y los de pilotos con seguidores del tracker que prendieron los avisos (migración 056).
    ids = sorted(ids | set(ids_de_seguimientos_con_seguidores(cliente)))
    if not ids:
        return 0
    filas = cliente.table("seguimientos_en_vivo").select(_COLUMNAS).in_("id", ids).is_("aviso_aterrizaje_at", "null").execute().data or []
    total = 0
    for fila in filas:
        try:
            total += len(atender(cliente, fila, ahora))
        except Exception as exc:  # noqa: BLE001 — un vuelo con problemas no frena a los otros
            log.warning("[avisos-vuelo] falló %s: %r", str(fila.get("id"))[:8], exc)
    return total


def avisar_fin_manual(cliente: Any, fila: Dict[str, Any]) -> None:
    """
    El piloto terminó el vuelo desde el Mapa: "Federico terminó el vuelo". `fila` es el seguimiento
    ya terminado. Reserva `aviso_aterrizaje_at` para que el barrido no mande además un aterrizaje.
    """
    if fila.get("aviso_aterrizaje_at") or fila.get("aterrizo_at"):
        return
    ahora = datetime.now(timezone.utc)
    if _reservar(cliente, fila["id"], {"aviso_aterrizaje_at": ahora.isoformat()}, "aviso_aterrizaje_at"):
        _enviar(cliente, fila["id"], armar_aviso_seguimiento("fin", fila))
        _enviar_a_seguidores(cliente, fila, "fin")
