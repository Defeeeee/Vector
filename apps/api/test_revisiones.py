"""
Que el instructor revise la navegación (migración 062): qué se acepta, qué sale por el link y que nadie toque lo ajeno.

    python test_revisiones.py
"""
import asyncio
import sys
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from uuid import UUID, uuid4

from litestar.exceptions import ClientException, NotFoundException
from pydantic import ValidationError

import src.controllers.revisiones as modulo
from src.controllers.revisiones import RevisionesController, RevisionesPublicasController
from src.services.revisiones import (
    TOPE_COMENTARIOS,
    TOPE_REVISIONES,
    ComentarioIn,
    ComentarioPublicoIn,
    DatosNavegacion,
    ResueltoIn,
    RevisionIn,
    VistoIn,
    armar_aviso,
    token_con_forma,
)

resultados = []
AHORA = datetime.now(timezone.utc)
DEFECTO = {
    "revisiones_navegacion": {"version": 1, "visto_at": None, "visto_por": None, "created_at": AHORA.isoformat(), "updated_at": AHORA.isoformat()},
    "revision_comentarios": {"resuelto_at": None, "created_at": AHORA.isoformat()},
}


def check(label, condition):
    print(f"{'✅' if condition else '❌'} {label}")
    resultados.append(bool(condition))


def falla(fn, *errores):
    try:
        fn()
    except (errores or (ValidationError,)):
        return True
    return False


class Consulta:
    def __init__(self, filas, fijos=None):
        self.filas, self.fijos = filas, fijos or {}
        self.modo, self.valores, self.filtros = "select", None, []

    def select(self, *_a, **_k):
        return self

    def update(self, valores):
        self.modo, self.valores = "update", valores
        return self

    def insert(self, valores):
        self.modo, self.valores = "insert", valores
        return self

    def delete(self):
        self.modo = "delete"
        return self

    def eq(self, col, v):
        self.filtros.append(lambda f: str(f.get(col)) == str(v))
        return self

    def in_(self, col, vs):
        vs = {str(x) for x in vs}
        self.filtros.append(lambda f: str(f.get(col)) in vs)
        return self

    def gt(self, col, v):
        self.filtros.append(lambda f: str(f.get(col)) > str(v))
        return self

    def limit(self, *_a):
        return self

    def order(self, *_a, **_k):
        return self

    def execute(self):
        if self.modo == "insert":
            fila = {"id": str(uuid4()), **self.fijos, **self.valores}
            self.filas.append(fila)
            return SimpleNamespace(data=[dict(fila)], count=1)
        hallados = [f for f in self.filas if all(fl(f) for fl in self.filtros)]
        if self.modo == "delete":
            for f in hallados:
                self.filas.remove(f)
        if self.modo == "update":
            for f in hallados:
                f.update(self.valores)
        return SimpleNamespace(data=[dict(f) for f in hallados], count=len(hallados))


class BaseFalsa:
    def __init__(self, **tablas):
        self.tablas = tablas

    def table(self, nombre):
        return Consulta(self.tablas[nombre], DEFECTO.get(nombre))


def pedido(user):
    return SimpleNamespace(state=SimpleNamespace(user=SimpleNamespace(id=user)))


def correr(metodo, *a, **k):
    return asyncio.run(metodo.fn(*a, **k))


DATOS = {
    "puntos": [{"codigo": "SADF", "nombre": "San Fernando", "lat": -34.45, "lon": -58.59}, {"codigo": "SAAK", "nombre": "", "lat": -34.18, "lon": -58.25}],
    "tramos": [{"nm": 23.5, "rumbo": 57, "magnetico": True, "gs": None, "minutos": None, "litros": None}],
    "altitud_ft": 1500, "salida": "2026-12-27T13:00:00Z", "avion_tipo": "P92", "tas_kt": 95,
}


def sin(d, **cambios):
    return {**d, **cambios}


check("una navegación pasa", DatosNavegacion(**DATOS).puntos[1].codigo == "SAAK")
check("con la matrícula no pasa: no hay dónde ponerla", falla(lambda: DatosNavegacion(**sin(DATOS, matricula="LV-ABC"))))
check("un solo punto no pasa", falla(lambda: DatosNavegacion(**sin(DATOS, puntos=DATOS["puntos"][:1], tramos=[]))))
check("faltando un tramo no pasa", falla(lambda: DatosNavegacion(**sin(DATOS, tramos=[]))))
check("NaN no pasa", falla(lambda: DatosNavegacion(**sin(DATOS, altitud_ft=float("nan")))))
check("una salida sin zona no pasa", falla(lambda: DatosNavegacion(**sin(DATOS, salida="2026-12-27T13:00:00"))))
check("un comentario vacío no pasa", falla(lambda: ComentarioIn(texto="   ")))
check("un comentario de 601 no pasa", falla(lambda: ComentarioIn(texto="x" * 601)))
check("media coordenada no pasa", falla(lambda: ComentarioIn(texto="a", lat=-34.0)))
check("sin nombre no se comenta", falla(lambda: ComentarioPublicoIn(texto="a", nombre=" ")))
check("un token con otra forma no se busca", not token_con_forma("abc") and not token_con_forma("á" * 32) and token_con_forma("a" * 32))
aviso = armar_aviso("t" * 32, "Juan", True)
check("el aviso dice quién y qué, sin la ruta", aviso["titulo"] == "Juan comentó tu navegación" and "SADF" not in str(aviso))

base = BaseFalsa(revisiones_navegacion=[], revision_comentarios=[], profiles=[{"id": "u1", "first_name": "Lucía Inés"}])
modulo.SupabaseManager = SimpleNamespace(get_service_client=lambda: base)
avisos = []
modulo.enviar_aviso = lambda quien, a: avisos.append((quien, a["titulo"]))
c, p = RevisionesController(owner=None), RevisionesPublicasController(owner=None)
entrada = RevisionIn(datos=DatosNavegacion(**DATOS), nota="¿Está bien el viento?")

r = correr(RevisionesController.crear, c, pedido("u1"), base, entrada)
rid, token = UUID(r["id"]), r["token"]
check("sale con el nombre de pila y un token largo", r["nombre"] == "Lucía" and len(token) >= 32)

v = correr(RevisionesPublicasController.ver, p, token).content
check("lo público es una lista fija de campos", set(v) == {"nombre", "datos", "nota", "version", "visto_at", "visto_por", "updated_at", "vence_at", "comentarios"})
check("ni el dueño ni el id salen por el link", "u1" not in str(v) and str(rid) not in str(v))

v = correr(RevisionesPublicasController.comentar, p, token, ComentarioPublicoIn(nombre="Juan", texto="Ojo con el corredor", ancla="SADF → SAAK", lat=-34.3, lon=-58.4)).content
check("el comentario queda como del revisor", [(x["autor"], x["nombre"], x["version"]) for x in v["comentarios"]] == [("revisor", "Juan", 1)])
check("un comentario tampoco dice de qué revisión es", set(v["comentarios"][0]) == {"id", "autor", "nombre", "texto", "ancla", "lat", "lon", "version", "resuelto_at", "created_at"})
check("al alumno le llega el aviso", avisos == [("u1", "Juan comentó tu navegación")])

v = correr(RevisionesPublicasController.visto, p, token, VistoIn(nombre="Juan", version=1)).content
check("queda vista", v["visto_por"] == "Juan" and v["visto_at"])
n = len(avisos)
correr(RevisionesPublicasController.visto, p, token, VistoIn(nombre="Juan", version=1))
check("marcarla de nuevo no avisa otra vez", len(avisos) == n)

r2 = correr(RevisionesController.otra_version, c, pedido("u1"), base, rid, entrada)
check("otra versión es el mismo link, sin el visto y con los comentarios", (r2["token"], r2["version"], r2["visto_at"], len(r2["comentarios"])) == (token, 2, None, 1))
check("marcar como vista la anterior da 409", falla(lambda: correr(RevisionesPublicasController.visto, p, token, VistoIn(nombre="Juan", version=1)), ClientException))
check("y no la deja marcada", base.tablas["revisiones_navegacion"][0]["visto_at"] is None)

cid = UUID(r2["comentarios"][0]["id"])
check("el alumno lo marca como resuelto", correr(RevisionesController.resolver, c, pedido("u1"), base, rid, cid, ResueltoIn(resuelto=True))["comentarios"][0]["resuelto_at"])
check("y contesta con su nombre", correr(RevisionesController.contestar, c, pedido("u1"), base, rid, ComentarioIn(texto="Corregido"))["comentarios"][-1]["autor"] == "alumno")

ajeno = pedido("u2")
for nombre, f in {
    "leer": lambda: correr(RevisionesController.leer, c, ajeno, base, rid),
    "cambiar": lambda: correr(RevisionesController.otra_version, c, ajeno, base, rid, entrada),
    "contestar": lambda: correr(RevisionesController.contestar, c, ajeno, base, rid, ComentarioIn(texto="a")),
    "resolver": lambda: correr(RevisionesController.resolver, c, ajeno, base, rid, cid, ResueltoIn(resuelto=False)),
    "borrar": lambda: correr(RevisionesController.borrar, c, ajeno, base, rid),
}.items():
    check(f"otro piloto no puede {nombre}", falla(f, NotFoundException))
check("y no ve las ajenas en su lista", correr(RevisionesController.listar, c, ajeno, base) == [] and len(correr(RevisionesController.listar, c, pedido("u1"), base)) == 1)

base.tablas["revision_comentarios"].extend({"id": str(uuid4()), "revision_id": str(rid), "created_at": ""} for _ in range(TOPE_COMENTARIOS))
check("hay un tope de comentarios", falla(lambda: correr(RevisionesPublicasController.comentar, p, token, ComentarioPublicoIn(nombre="J", texto="a")), ClientException))

fila = base.tablas["revisiones_navegacion"][0]
fila["vence_at"] = (AHORA - timedelta(minutes=1)).isoformat()
check("vencida, el link y el alumno ven un 404", falla(lambda: correr(RevisionesPublicasController.ver, p, token), NotFoundException) and falla(lambda: correr(RevisionesController.leer, c, pedido("u1"), base, rid), NotFoundException))
fila["vence_at"] = (AHORA + timedelta(days=1)).isoformat()
base.tablas["revisiones_navegacion"].extend({**fila, "id": str(uuid4()), "token": "x"} for _ in range(TOPE_REVISIONES))
check("hay un tope de revisiones", falla(lambda: correr(RevisionesController.crear, c, pedido("u1"), base, entrada), ClientException))
correr(RevisionesController.borrar, c, pedido("u1"), base, rid)
check("borrada, el link muere", falla(lambda: correr(RevisionesPublicasController.ver, p, token), NotFoundException))

print(f"\n{sum(resultados)}/{len(resultados)}")
sys.exit(0 if all(resultados) else 1)
