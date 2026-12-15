"""renovar_sesion: un tropiezo no cierra la sesión y una respuesta perdida no la mata."""
import os

os.environ.setdefault("SUPABASE_URL", "https://dummy.supabase.co")
os.environ.setdefault("SUPABASE_PUBLISHABLE_KEY", "dummy-key")
from supabase_auth.errors import AuthApiError, AuthRetryableError

from src.services import renovar_sesion as rs
from src.services.renovar_sesion import ParNuevo, RefreshInvalido, RefreshNoDisponible, renovar


class Supabase:
    """Rota como GoTrue: cada token sirve una vez y devuelve el siguiente."""

    def __init__(self):
        self.vivos = {"r1"}
        self.canjes = 0
        self.falla = None

    def __call__(self, token):
        if self.falla:
            raise self.falla
        if token not in self.vivos:
            raise AuthApiError("Invalid Refresh Token: Already Used", 400, "refresh_token_already_used")
        self.canjes += 1
        self.vivos.discard(token)
        nuevo = f"r{self.canjes + 1}"
        self.vivos.add(nuevo)
        return ParNuevo(f"a{self.canjes + 1}", nuevo, "u")


def test_respuesta_perdida_devuelve_el_mismo_par():
    rs.olvidar_todo()
    sb, t = Supabase(), [0.0]
    primero = renovar(sb, "r1", lambda: t[0])
    t[0] = 1800  # media hora después, el teléfono reintenta con el viejo
    assert renovar(sb, "r1", lambda: t[0]) == primero
    assert sb.canjes == 1


def test_pasada_la_hora_se_pregunta_de_nuevo():
    rs.olvidar_todo()
    sb, t = Supabase(), [0.0]
    renovar(sb, "r1", lambda: t[0])
    t[0] = rs.RECORDAR_S + 1
    try:
        renovar(sb, "r1", lambda: t[0])
        raise AssertionError("tenía que rechazarse")
    except RefreshInvalido:
        pass


def test_canjear_el_nuevo_olvida_el_viejo():
    rs.olvidar_todo()
    sb = Supabase()
    p1 = renovar(sb, "r1")
    renovar(sb, p1.refresh_token)
    # El viejo ya no tiene par recordado: un tercero con él no recibe la sesión actual.
    try:
        renovar(sb, "r1")
        raise AssertionError("tenía que rechazarse")
    except RefreshInvalido:
        pass


def test_solo_un_no_de_supabase_es_invalido():
    rs.olvidar_todo()
    sb = Supabase()
    for falla in (AuthRetryableError("timeout", 0), AuthApiError("boom", 500, None), ConnectionError("red")):
        sb.falla = falla
        try:
            renovar(sb, "r1")
            raise AssertionError("tenía que fallar")
        except RefreshNoDisponible:
            pass
    sb.falla = None
    assert renovar(sb, "r1").refresh_token == "r2"  # el token sigue sirviendo


def test_refresh_contesta_200():
    # Litestar pone 201 a los POST; la app de iOS instalada pide exactamente 200 (2026-12-15).
    from src.controllers.auth import AuthController
    assert AuthController.refresh.status_code == 200


if __name__ == "__main__":
    test_refresh_contesta_200()
    test_respuesta_perdida_devuelve_el_mismo_par()
    test_pasada_la_hora_se_pregunta_de_nuevo()
    test_canjear_el_nuevo_olvida_el_viejo()
    test_solo_un_no_de_supabase_es_invalido()
    print("ok")
