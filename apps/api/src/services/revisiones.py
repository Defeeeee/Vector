"""
Lo puro de «Que la revise mi instructor» (migración 062): qué se acepta, qué se muestra y qué dice el aviso.

**`vista_publica` es una lista fija de campos**: es lo que ve cualquiera que tenga el link. Si se agrega algo,
va en la política de privacidad (sección #revision) y en el test de las claves exactas.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Annotated, Any, Dict, List, Optional

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, field_validator, model_validator

DURA = timedelta(days=30)
#: Un alumno tiene un puñado. Los topes sólo evitan que un link que se reenvió sea un depósito.
TOPE_REVISIONES = 20
TOPE_COMENTARIOS = 100

NO_EXISTE = "Esa revisión no existe o ya venció."

Codigo = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=20)]
Nombre = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=40)]
Finito = Annotated[float, Field(allow_inf_nan=False)]


class _Estricto(BaseModel):
    model_config = ConfigDict(extra="forbid")


class PuntoNav(_Estricto):
    codigo: Codigo
    nombre: Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)] = ""
    lat: Annotated[Finito, Field(ge=-90, le=90)]
    lon: Annotated[Finito, Field(ge=-180, le=180)]


class TramoNav(_Estricto):
    """Del punto `i` al `i + 1`, como lo calculó la app. Lo que no se sabía va en null."""

    nm: Annotated[Finito, Field(ge=0, le=5000)]
    rumbo: Annotated[Finito, Field(ge=0, le=360)]
    magnetico: bool
    viento_de: Optional[Annotated[Finito, Field(ge=0, le=360)]] = None
    viento_kt: Optional[Annotated[Finito, Field(ge=0, le=300)]] = None
    gs: Optional[Annotated[Finito, Field(ge=0, le=1000)]] = None
    minutos: Optional[Annotated[Finito, Field(ge=0, le=6000)]] = None
    litros: Optional[Annotated[Finito, Field(ge=0, le=20000)]] = None


class DatosNavegacion(_Estricto):
    puntos: Annotated[List[PuntoNav], Field(min_length=2, max_length=60)]
    tramos: Annotated[List[TramoNav], Field(max_length=59)]
    altitud_ft: Annotated[Finito, Field(ge=0, le=45000)]
    salida: Optional[datetime] = None
    #: El tipo, nunca la matrícula.
    avion_tipo: Optional[Annotated[str, StringConstraints(strip_whitespace=True, max_length=60)]] = None
    tas_kt: Optional[Annotated[Finito, Field(ge=0, le=600)]] = None
    consumo_lph: Optional[Annotated[Finito, Field(ge=0, le=2000)]] = None
    alternativa: Optional[Codigo] = None

    @field_validator("salida")
    @classmethod
    def _con_zona(cls, v: Optional[datetime]) -> Optional[datetime]:
        if v is not None and v.tzinfo is None:
            raise ValueError("La salida va con su zona horaria.")
        return v

    @model_validator(mode="after")
    def _un_tramo_entre_puntos(self) -> "DatosNavegacion":
        if len(self.tramos) != len(self.puntos) - 1:
            raise ValueError("Tiene que haber un tramo entre cada par de puntos.")
        return self


class RevisionIn(_Estricto):
    datos: DatosNavegacion
    nota: Annotated[str, StringConstraints(strip_whitespace=True, max_length=500)] = ""


class ComentarioIn(_Estricto):
    texto: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=600)]
    ancla: Optional[Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=60)]] = None
    lat: Optional[Annotated[Finito, Field(ge=-90, le=90)]] = None
    lon: Optional[Annotated[Finito, Field(ge=-180, le=180)]] = None

    @model_validator(mode="after")
    def _las_dos_o_ninguna(self) -> "ComentarioIn":
        if (self.lat is None) != (self.lon is None):
            raise ValueError("El lugar va con latitud y longitud.")
        return self


class ComentarioPublicoIn(ComentarioIn):
    nombre: Nombre


class VistoIn(_Estricto):
    nombre: Nombre
    #: La que tenía en pantalla: si el alumno mandó otra en el medio, no se marca.
    version: int


class ResueltoIn(_Estricto):
    resuelto: bool


def fecha(v: Any) -> Optional[datetime]:
    if not isinstance(v, str):
        return v if isinstance(v, datetime) else None
    try:
        d = datetime.fromisoformat(v.replace("Z", "+00:00"))
    except ValueError:
        return None
    return d if d.tzinfo else d.replace(tzinfo=timezone.utc)


def vigente(fila: Dict[str, Any], ahora: datetime) -> bool:
    vence = fecha(fila.get("vence_at"))
    return vence is not None and vence > ahora


def token_con_forma(token: str) -> bool:
    return 32 <= len(token) <= 64 and all((c.isascii() and c.isalnum()) or c in "-_" for c in token)


def comentario_visible(c: Dict[str, Any]) -> Dict[str, Any]:
    return {k: c.get(k) for k in ("id", "autor", "nombre", "texto", "ancla", "lat", "lon", "version", "resuelto_at", "created_at")}


def vista_publica(fila: Dict[str, Any], comentarios: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Lo que ve quien tiene el link. Sin id, sin `user_id` y sin el token."""
    return {
        **{k: fila.get(k) for k in ("nombre", "datos", "nota", "version", "visto_at", "visto_por", "updated_at", "vence_at")},
        "comentarios": [comentario_visible(c) for c in comentarios],
    }


def vista_propia(fila: Dict[str, Any], comentarios: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Lo mismo para el alumno, con el id y el token (para volver a mandar el link)."""
    return {"id": fila.get("id"), "token": fila.get("token"), **vista_publica(fila, comentarios)}


def armar_aviso(token: str, nombre: str, comento: bool) -> Dict[str, str]:
    """Quién y qué, sin la ruta ni el texto (invariante 14)."""
    return {
        "titulo": f"{nombre} {'comentó' if comento else 'vio'} tu navegación",
        "cuerpo": "Tocá para ver qué dice." if comento else "La marcó como vista.",
        "url": f"/revisar/{token}",
        "etiqueta": f"vector-revision-{token[:12]}",
    }
