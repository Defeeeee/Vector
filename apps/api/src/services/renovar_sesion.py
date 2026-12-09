"""
El canje del refresh token, sin cerrarle la sesión a nadie por un tropiezo.

Dos cosas se cuidan acá, las dos medidas en la app de iOS (2026-12-08):

1. **"No pude preguntar" no es "tu token no vale".** Hasta hoy cualquier excepción del canje
   volvía como 401, y la app (y el proxy de la web) entiende el 401 como "andá a login". Un corte
   entre el VPS y Supabase cerraba sesiones sanas. Ahora sólo es 401 lo que Supabase rechaza con
   un 4xx (vencido, usado, revocado); lo demás es 503 y quien llama reintenta con el mismo token.

2. **Una respuesta perdida no mata la sesión.** Los refresh token son de un solo uso, y GoTrue
   tolera reusar uno sólo ~10 s: pasado eso lo toma como robado y **revoca la sesión entera**. Si
   el canje se hizo pero la respuesta no llegó (el teléfono en vuelo, sin señal; la app
   suspendida), el teléfono se queda con el token viejo y su próximo intento la mataba. Por eso se
   recuerda cada canje una hora: el mismo token viejo recibe el mismo par nuevo, sin volver a
   Supabase. Se guarda el hash del token viejo, en memoria (el backend corre en un solo proceso;
   un reinicio lo olvida, y queda el caso de antes).
"""

from __future__ import annotations

import hashlib
import threading
import time
from dataclasses import dataclass
from typing import Callable

from supabase_auth.errors import AuthApiError

RECORDAR_S = 3600


@dataclass(frozen=True)
class ParNuevo:
    access_token: str
    refresh_token: str
    user_id: str


class RefreshInvalido(Exception):
    """Supabase rechazó el token: la sesión terminó de verdad."""


class RefreshNoDisponible(Exception):
    """No se pudo canjear ahora: reintentar con el mismo token."""


_canjes: dict[str, tuple[float, ParNuevo]] = {}
_candado = threading.Lock()


def _clave(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def olvidar_todo() -> None:
    with _candado:
        _canjes.clear()


def renovar(canjear: Callable[[str], ParNuevo], refresh_token: str, ahora: Callable[[], float] = time.monotonic) -> ParNuevo:
    """`canjear` le pide el par a Supabase; acá se decide qué error es cuál y se recuerda el canje."""
    clave = _clave(refresh_token)
    t = ahora()
    with _candado:
        for k in [k for k, (cuando, _) in _canjes.items() if t - cuando > RECORDAR_S]:
            del _canjes[k]
        previo = _canjes.get(clave)
    if previo:
        return previo[1]

    try:
        par = canjear(refresh_token)
    except AuthApiError as e:
        if 400 <= (e.status or 0) < 500:
            raise RefreshInvalido(e.message) from e
        raise RefreshNoDisponible(e.message) from e
    except Exception as e:  # red, 5xx, lo que sea que no sea un "no" de Supabase
        raise RefreshNoDisponible(getattr(e, "message", str(e))) from e

    with _candado:
        # El token que se acaba de canjear era el par nuevo de un canje anterior: ése ya llegó.
        for k in [k for k, (_, p) in _canjes.items() if p.refresh_token == refresh_token]:
            del _canjes[k]
        _canjes[clave] = (t, par)
    return par
