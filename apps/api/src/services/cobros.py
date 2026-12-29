"""
Cuánto se le cobra al piloto por un vuelo, en modo saldo.

Una sola cuenta para los dos lugares que cobran: al guardar el vuelo (`flights.py`) y al
reconstruir los cobros viejos (`transactions.py`). La pantalla la repite en
`cobroDelVuelo` (`apps/web/src/lib/costos.ts`) para mostrar el total antes de guardar.
"""
from typing import Any, Mapping


def _numero(valor: Any) -> float:
    return float(valor or 0.0)


def cobro_del_vuelo(vuelo: Mapping[str, Any], costo_del_avion: Any) -> float:
    """
    Horas por tarifa, menos el descuento, más las tasas (migración 063).

    La tarifa del vuelo le gana a la del avión, y **0 no es lo mismo que null**: 0 es una hora
    que no se cobra. El descuento es sobre las horas: las tasas se pagan enteras.
    """
    tarifa = vuelo.get("tarifa_hora")
    bruto = _numero(vuelo.get("duration")) * _numero(costo_del_avion if tarifa is None else tarifa)

    monto = _numero(vuelo.get("discount_amount"))
    if vuelo.get("discount_type") == "value":
        descuento = monto
    elif vuelo.get("discount_type") == "percent":
        descuento = bruto * (monto / 100.0)
    else:
        descuento = 0.0

    return max(0.0, bruto - descuento) + _numero(vuelo.get("tasas"))
