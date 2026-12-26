"""
El grabador ADS-B (migración 034, `services/adsb.py`): graba en vivo las posiciones de los
aviones que están en algún Hangar.

    venv/bin/python grabador_adsb.py

Corre en el VPS como su propio proceso de PM2 (`grabador-adsb`), al lado del backend; el
deploy lo reinicia (`.github/workflows/api-deploy.yml`).

- Cada 10 s pide a adsb.fi (y si falla, a adsb.lol) el tráfico alrededor de cada punto de `ADSB_PUNTOS` (por defecto,
  Buenos Aires con 250 millas), para descubrir aviones del Hangar; y los ya conocidos, por su
  código, en un solo pedido: así una navegación lejos de Buenos Aires se sigue grabando
  mientras alguna antena la escuche.
- Cada 10 min relee las matrículas de los Hangares y los códigos ya aprendidos.
- Cada ~30 s mira los vuelos compartidos que tienen avisos pedidos ("Avisarme cuando despegue y cuando
  aterrice", migración 046, `services/avisos_seguimiento.py`) y manda el push de despegue y de aterrizaje.
  Va en un hilo aparte y con su propio try/except: una falla o una demora de ahí no frena la grabación.
- Una vez por hora borra lo que tiene más de 30 días (también los seguimientos en vivo, migración 041).
- En cada vuelta deja la foto de todo el tráfico en `ADSB_TRAFICO` (3.58.0): el «tráfico cercano» de
  la pantalla de vuelo de la web la lee de ahí.

Los datos son de adsb.fi (uso no comercial, con cita) o de adsb.lol (ODbL). Si no contestan, espera y sigue: no hay nada que
recuperar, lo que no se vio no se vio.
"""

from __future__ import annotations

import json
import logging
import os
import threading
import time
from datetime import datetime, timezone
from typing import Dict, List, Optional, Tuple

import httpx

from src.services.adsb import limite_de_retencion, matriculas_del_hangar, nuestros, posicion, vale_guardar
from src.services.avisos_seguimiento import BARRIDO_CADA_S, barrer as barrer_avisos
from src.services.seguimientos import limite_de_retencion as limite_seguimientos
from src.supabase_client import SupabaseManager

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("grabador-adsb")

#: Las fuentes, en orden: si la primera falla, la siguiente. adsb.fi (2026-10-23): adsb.lol
#: le contestaba 429 a la IP del VPS casi siempre, aun a un pedido cada 20 s. adsb.fi es
#: "para uso personal y no comercial", con cita y link: si Vector cobra, hay que escribirles
#: o tener un receptor propio. Las dos responden con el formato de la v2 de ADSBexchange.
#: Los aviones ya conocidos, por su código, sin importar dónde estén (adsb.fi).
POR_HEX = "https://opendata.adsb.fi/api/v2/hex/{lista}"
FUENTES = [
    ("adsb.fi", "https://opendata.adsb.fi/api/v3/lat/{lat}/lon/{lon}/dist/{radio}"),
    ("adsb.lol", "https://api.adsb.lol/v2/point/{lat}/{lon}/{radio}"),
]
CADA = 10
RELEER_CADA = 600
LIMPIAR_CADA = 3600
#: El latido: cuándo fue la última vuelta y cómo salió. Lo muestra `GET /health`, para saber
#: que el grabador sigue vivo sin entrar al VPS (`latido_del_grabador` en `services/adsb.py`).
LATIDO = os.getenv("ADSB_LATIDO", "/tmp/grabador-adsb.json")
#: La última foto del tráfico (3.58.0): todos los aviones de la vuelta, para el «tráfico cercano»
#: de la pantalla de vuelo. La lee la web del mismo VPS (`/api/trafico`), así nadie le pide más a
#: adsb.fi. Se pisa en cada vuelta y no se guarda en la base.
TRAFICO = os.getenv("ADSB_TRAFICO", os.path.expanduser("~/Vector/datos/trafico-adsb.json"))
UA = "Vector (vector.fdiaznem.com.ar; bitacora de vuelo; contacto fdiaznemeth@gmail.com)"


def guardar_trafico(trafico: Dict[str, dict], ahora: datetime) -> None:
    """La foto del tráfico, escrita de una vez (archivo temporal y `replace`): quien lee nunca ve una a medias."""
    aviones = []
    for h, a in trafico.items():
        lat, lon = a.get("lat"), a.get("lon")
        if not isinstance(lat, (int, float)) or not isinstance(lon, (int, float)):
            continue
        aviones.append({
            "hex": h,
            "r": a.get("r"),
            "vuelo": (a.get("flight") or "").strip() or None,
            "tipo": a.get("t"),
            "lat": lat,
            "lon": lon,
            "alt": a.get("alt_baro"),
            "gs": a.get("gs"),
            "track": a.get("track"),
        })
    try:
        os.makedirs(os.path.dirname(TRAFICO), exist_ok=True)
        temporal = f"{TRAFICO}.tmp"
        with open(temporal, "w") as f:
            json.dump({"t": ahora.isoformat(timespec="seconds"), "ac": aviones}, f)
        os.replace(temporal, TRAFICO)
    except OSError as exc:
        log.warning("no pude guardar la foto del tráfico: %s", exc)


def puntos() -> List[Tuple[float, float, int]]:
    crudo = os.getenv("ADSB_PUNTOS", "-34.6,-58.6,250")
    salida = []
    for p in crudo.split(";"):
        lat, lon, radio = p.split(",")
        salida.append((float(lat), float(lon), min(int(radio), 250)))
    return salida


def releer(cliente) -> Tuple[set, Dict[str, str]]:
    aviones = cliente.table("aircraft").select("registration,is_simulator").execute().data or []
    conocidos = cliente.table("adsb_aviones").select("matricula,hex").execute().data or []
    return matriculas_del_hangar(aviones), {c["hex"]: c["matricula"] for c in conocidos}


def barrido_de_avisos(cliente) -> None:
    """Una vuelta de avisos de vuelo. Nunca levanta: se corre en un hilo aparte y sólo deja log."""
    try:
        enviados = barrer_avisos(cliente)
        if enviados:
            log.info("avisos de vuelo enviados: %d", enviados)
    except Exception as exc:  # noqa: BLE001 — los avisos nunca frenan la grabación
        log.warning("barrido de avisos fallido: %r", exc)


def main() -> None:
    cliente = SupabaseManager.get_service_client()
    http = httpx.Client(timeout=8, headers={"User-Agent": UA})
    matriculas, hex_conocidos = releer(cliente)
    log.info("arranco: %d matrículas, %d códigos conocidos, puntos %s", len(matriculas), len(hex_conocidos), puntos())
    ultimas: Dict[str, dict] = {}
    releido = limpiado = barrido = 0.0
    hilo_avisos: Optional[threading.Thread] = None
    # Para medir desde `/health` cuántas vueltas salen y por qué fallan las otras.
    cuenta = {"vueltas_ok": 0, "vueltas_fallidas": 0}
    ultimo_error: Dict[str, object] = {}

    while True:
        inicio = time.monotonic()
        latido: Dict[str, object] = {"vuelta": datetime.now(timezone.utc).isoformat(timespec="seconds"), "ok": False}
        espera = 0.0
        try:
            if inicio - releido > RELEER_CADA:
                matriculas, hex_conocidos = releer(cliente)
                releido = inicio
            if inicio - limpiado > LIMPIAR_CADA:
                cliente.table("adsb_posiciones").delete().lt("visto_at", limite_de_retencion(datetime.now(timezone.utc))).execute()
                try:
                    cliente.table("seguimientos_en_vivo").delete().lt("created_at", limite_seguimientos(datetime.now(timezone.utc))).execute()
                except Exception as exc:  # noqa: BLE001 — la tabla puede no existir todavía; no frena el ADS-B
                    log.warning("no pude limpiar los seguimientos en vivo: %s", exc)
                try:
                    cliente.table("revisiones_navegacion").delete().lt("vence_at", datetime.now(timezone.utc).isoformat()).execute()
                except Exception as exc:  # noqa: BLE001 — ídem (migración 062)
                    log.warning("no pude limpiar las revisiones vencidas: %s", exc)
                limpiado = inicio

            # Los avisos del vuelo compartido, en su hilo: mandar un push puede tardar y la
            # grabación no espera. Si el barrido anterior no terminó, se saltea esta vuelta.
            if inicio - barrido > BARRIDO_CADA_S and (hilo_avisos is None or not hilo_avisos.is_alive()):
                barrido = inicio
                hilo_avisos = threading.Thread(target=barrido_de_avisos, args=(cliente,), name="avisos-vuelo", daemon=True)
                hilo_avisos.start()

            trafico: Dict[str, dict] = {}
            for lat, lon, radio in puntos():
                for i, (fuente, url) in enumerate(FUENTES):
                    r = http.get(url.format(lat=lat, lon=lon, radio=radio))
                    if r.status_code != 200 and i < len(FUENTES) - 1:
                        log.info("%s contestó %s: pruebo la siguiente", fuente, r.status_code)
                        continue
                    r.raise_for_status()
                    latido["fuente"] = fuente
                    break
                for a in r.json().get("ac") or []:
                    trafico[str(a.get("hex"))] = a
            # Y los ya conocidos, por su código, estén donde estén: el radio de arriba no llega
            # a una navegación a Córdoba. Un pedido para todos (adsb.fi acepta la lista).
            if hex_conocidos:
                r = http.get(POR_HEX.format(lista=",".join(sorted(hex_conocidos))[:3000]))
                if r.status_code == 200:
                    for a in r.json().get("ac") or []:
                        trafico[str(a.get("hex"))] = a
            ahora = datetime.now(timezone.utc)
            guardar_trafico(trafico, ahora)

            filas = []
            for matricula, h, a in nuestros(trafico.values(), matriculas, hex_conocidos):
                if hex_conocidos.get(h) != matricula:
                    cliente.table("adsb_aviones").upsert({"matricula": matricula, "hex": h, "visto_at": ahora.isoformat()}).execute()
                    hex_conocidos[h] = matricula
                    log.info("aprendí %s = %s", matricula, h)
                p = posicion(a, ahora)
                if p and vale_guardar(p, ultimas.get(h)):
                    filas.append({"matricula": matricula, "hex": h, **p})
                    ultimas[h] = p
            if filas:
                cliente.table("adsb_posiciones").insert(filas).execute()
            latido.update(ok=True, trafico=len(trafico), nuestros_en_el_aire=len(filas), matriculas=len(matriculas))
            cuenta["vueltas_ok"] += 1
        except httpx.HTTPStatusError as e:
            # adsb.lol limita los pedidos: si dice cuánto esperar, se espera eso.
            cuenta["vueltas_fallidas"] += 1
            r = e.response
            ultimo_error = {"cuando": latido["vuelta"], "http": r.status_code, "retry_after": r.headers.get("retry-after"), "cuerpo": r.text[:160]}
            log.warning("adsb.lol contestó %s: %s", r.status_code, r.text[:160])
            try:
                espera = float(r.headers.get("retry-after") or 0)
            except ValueError:
                espera = 0.0
            espera = min(max(espera, 20.0), 300.0)
        except Exception as e:  # una vuelta fallida no tira abajo el grabador
            cuenta["vueltas_fallidas"] += 1
            ultimo_error = {"cuando": latido["vuelta"], "tipo": type(e).__name__, "detalle": str(e)[:160]}
            log.warning("vuelta fallida: %r", e)
            espera = 20.0
        latido.update(cuenta)
        if ultimo_error:
            latido["ultimo_error"] = ultimo_error
        try:
            with open(LATIDO, "w") as f:
                json.dump(latido, f)
        except OSError:
            pass
        time.sleep(espera or max(0.0, CADA - (time.monotonic() - inicio)))


if __name__ == "__main__":
    main()
