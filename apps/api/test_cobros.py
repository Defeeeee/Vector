"""
Lo que se cobra por un vuelo: la tarifa y las tasas propias (migración 063). Offline.

    SUPABASE_URL=https://dummy.supabase.co SUPABASE_PUBLISHABLE_KEY=dummy-key python test_cobros.py
"""
import asyncio
import sys
from types import SimpleNamespace

from pydantic import ValidationError

from src.controllers.flights import FlightsController
from src.controllers.transactions import TransactionsController
from src.models.flight import FlightUpdate
from src.services.cobros import cobro_del_vuelo

resultados = []


def check(label, condition):
    print(f"{'✅' if condition else '❌'} {label}")
    resultados.append(bool(condition))


v = lambda **k: {"duration": 1.5, **k}
check("sin tarifa propia, la del avión", cobro_del_vuelo(v(), 100000) == 150000)
check("con tarifa propia, la del vuelo", cobro_del_vuelo(v(tarifa_hora=80000), 100000) == 120000)
check("tarifa 0 no es 'sin tarifa'", cobro_del_vuelo(v(tarifa_hora=0), 100000) == 0)
check("las tasas se suman", cobro_del_vuelo(v(tasas=12000), 100000) == 162000)
check("un avión sin precio cobra sólo las tasas", cobro_del_vuelo(v(tasas=12000), None) == 12000)
check("el descuento es sobre las horas, no las tasas",
      cobro_del_vuelo(v(tasas=12000, discount_type="percent", discount_amount=100), 100000) == 12000)
check("un descuento más grande que las horas no se come las tasas",
      cobro_del_vuelo(v(tasas=12000, discount_type="value", discount_amount=999999), 100000) == 12000)
check("descuento fijo, tarifa y tasas juntos",
      cobro_del_vuelo(v(tarifa_hora=80000, tasas=5000, discount_type="value", discount_amount=20000), 100000) == 105000)


class Base:
    """Lo justo para el cobro: un perfil, un avión, vuelos y sus transacciones."""

    def __init__(self, modo="balance", vuelos=()):
        self.tx = []
        self.datos = {
            "profiles": [{"tracking_mode": modo}],
            "aircraft": [{"id": "a", "cost_per_hour": 100000}],
            "flights": list(vuelos),
        }

    def table(self, nombre):
        return Consulta(self, nombre)


class Consulta:
    def __init__(self, base, nombre):
        self.base, self.nombre, self.modo, self.valores = base, nombre, "select", None

    def select(self, *_a, **_k):
        return self

    def eq(self, *_a):
        return self

    def insert(self, valores):
        self.modo, self.valores = "insert", valores
        return self

    def update(self, valores):
        self.modo, self.valores = "update", valores
        return self

    def delete(self):
        self.modo = "delete"
        return self

    def execute(self):
        filas = self.base.tx if self.nombre == "transactions" else self.base.datos[self.nombre]
        if self.modo == "insert":
            filas.append({"id": "t", **self.valores})
        elif self.modo == "update":
            filas[0].update(self.valores)
        elif self.modo == "delete":
            filas.clear()
        return SimpleNamespace(data=list(filas))


ctl = FlightsController(owner=None)


def cobrar(base, **k):
    asyncio.run(ctl._sync_flight_transaction(
        user_id="u", flight_id="f", duration=1.0, aircraft_id="a", route="SADF SADF",
        discount_type=None, discount_amount=None, supabase_client=base, **k))


base = Base()
cobrar(base, tarifa_hora=80000, tasas=5000)
check("guardar el vuelo cobra su tarifa y sus tasas", len(base.tx) == 1 and base.tx[0]["amount"] == -85000)
cobrar(base)
check("sacarle las dos vuelve a la del avión, en el mismo cobro", len(base.tx) == 1 and base.tx[0]["amount"] == -100000)
base = Base(modo="packs")
cobrar(base, tarifa_hora=80000, tasas=5000)
check("en modo packs no hay cobro", base.tx == [])

filas, total = TransactionsController._pendientes(Base(vuelos=[
    {"id": "f1", "duration": 1.0, "route": "X", "aircraft_id": "a", "tarifa_hora": 80000, "tasas": 5000},
    {"id": "f2", "duration": 1.0, "route": "X", "aircraft_id": "otro"},
]), "u")
check("reconstruir los cobros viejos usa la misma cuenta", total == 85000 and [f["flight_id"] for f in filas] == ["f1"])

check("un PATCH sin tarifa ni tasas no las toca", FlightUpdate(landings=2).model_dump(exclude_unset=True) == {"landings": 2})
check("un PATCH con null las borra", FlightUpdate(tarifa_hora=None).model_dump(exclude_unset=True) == {"tarifa_hora": None})
for campo in ("tarifa_hora", "tasas"):
    for malo in (-1, float("nan"), float("inf")):
        try:
            FlightUpdate(**{campo: malo})
            check(f"{campo}={malo} se rechaza", False)
        except ValidationError:
            check(f"{campo}={malo} se rechaza", True)

if not all(resultados):
    print(f"\n{resultados.count(False)} fallaron")
    sys.exit(1)
print(f"\n{len(resultados)} ok")
